import 'dart:convert';

import '../memory/ox_memory_record.dart';

typedef OxJavaMemoryDocument = ({String agent, String file, String text});
typedef OxJavaCoreSection = ({String agent, String name, String text});

/// Java 的 memory.md 持有条目，core.md 的 PROMOTED_L3 仅是其中一部分的镜像。
class OxJavaMemoryImport {
  const OxJavaMemoryImport(
    this.records,
    this.agents,
    this.sections,
    this.excluded,
    this.staleMirrors,
  );
  final List<OxMemoryRecord> records;
  final List<String> agents;
  final List<OxJavaCoreSection> sections;
  final int excluded, staleMirrors;

  static const sentinel = '⟦oxmem⟧';
  static OxJavaMemoryImport parse(List<OxJavaMemoryDocument> documents) {
    final grouped = <String, Map<String, String>>{};
    for (final doc in documents) {
      if (doc.agent.trim().isEmpty ||
          !{'memory.md', 'core.md'}.contains(doc.file)) {
        throw const FormatException('无法识别旧版记忆文件的归属。');
      }
      final files = grouped.putIfAbsent(doc.agent, () => {});
      if (files.containsKey(doc.file)) {
        throw FormatException('目录 ${doc.agent} 内重复出现 ${doc.file}。');
      }
      files[doc.file] = doc.text
          .replaceFirst(RegExp(r'^\uFEFF'), '')
          .replaceAll('\r\n', '\n');
    }
    final notes = <OxMemoryRecord>[], pinned = <OxJavaCoreSection>[];
    var excluded = 0, stale = 0;
    for (final group in grouped.entries) {
      final source = group.value['memory.md'];
      final active = <String, OxMemoryRecord>{};
      if (source != null) {
        final all = <String>{};
        Map<String, dynamic>? meta;
        final body = <String>[];
        void finish() {
          final fields = meta;
          if (fields == null) return;
          final id = fields['id'];
          if (id is! String || id.trim().isEmpty) {
            throw const FormatException('旧版记忆缺少原始标识。');
          }
          if (!all.add(id)) {
            throw FormatException('目录 ${group.key} 的 memory.md 有重复标识 $id。');
          }
          final status = fields['status'] ?? 'active',
              type = fields['type'] ?? 'note';
          if (status != 'active' ||
              {'summary', 'turn', 'tool'}.contains(type)) {
            excluded++;
            return;
          }
          final text = body.join('\n').trim();
          if (text.isEmpty) throw FormatException('旧版记忆 $id 缺少正文。');
          final copy = Map<String, dynamic>.from(fields);
          final history = <OxMemoryVersion>[];
          final raw = copy['history'];
          if (raw != null) {
            if (raw is! List) throw FormatException('$id 的历史版本格式不完整。');
            final origin = <Map<String, dynamic>>[];
            for (final item in raw) {
              if (item is! Map<String, dynamic> ||
                  item['version'] is! int ||
                  item['text'] is! String ||
                  (item['text'] as String).trim().isEmpty) {
                throw FormatException('$id 有无法读取的历史版本。');
              }
              final num = item['version'] as int;
              if (num < 1 || history.isNotEmpty && num <= history.last.number) {
                throw FormatException('$id 的历史版本号重复或无序。');
              }
              history.add((
                number: num,
                content: item['text'] as String,
                sourceSession: '',
                sourceTurnId: '',
                sourceMessageDigest: '',
                updatedAt: _time(item['saved_at']),
                dreaming: null,
              ));
              origin.add(Map.of(item)..remove('text'));
            }
            copy['history'] = origin;
          }
          final version = fields['version'];
          if (version != null &&
              (version is! int ||
                  version < 1 ||
                  history.isNotEmpty && version <= history.last.number)) {
            throw FormatException('$id 的当前版本号与历史不符。');
          }
          if (fields['promoted'] != null && fields['promoted'] is! bool ||
              fields['source_turn'] != null &&
                  fields['source_turn'] is! String) {
            throw FormatException('$id 的层级或来源格式不符。');
          }
          final origin = OxJavaMemorySource.decode({
            'agent': group.key,
            'file': 'memory.md',
            'metadata': _sortMap(copy),
          })!;
          active[id] = OxMemoryRecord(
            id: id,
            agentId: group.key,
            layer: fields['promoted'] == true
                ? OxMemoryLayer.l3
                : OxMemoryLayer.l2,
            content: text,
            sourceTurnId: fields['source_turn'] as String? ?? '',
            // Java 在正文变更时更新 created，并将旧值存入历史快照。
            updatedAt: _time(fields['created']),
            javaSource: origin,
            history: List.unmodifiable(history),
          );
        }

        for (final line in source.split('\n')) {
          if (line.startsWith(sentinel)) {
            finish();
            body.clear();
            final value = jsonDecode(line.substring(sentinel.length));
            if (value is! Map<String, dynamic>) {
              throw const FormatException('memory.md 的记录标记格式不完整。');
            }
            meta = value;
          } else if (meta != null) {
            body.add(line);
          } else if (line.trim().isNotEmpty) {
            throw const FormatException('memory.md 缺少旧版记忆标记。');
          }
        }
        finish();
      }
      final core = group.value['core.md'];
      if (core != null) {
        final sections = <String, List<String>>{};
        String? section;
        for (final line in core.split('\n')) {
          if (line.startsWith('## ')) {
            section = line.substring(3).trim();
            if (sections.containsKey(section)) {
              throw FormatException('core.md 有重复章节 $section。');
            }
            sections[section] = [];
          } else if (section != null) {
            sections[section]!.add(line);
          }
        }
        if (core.trim().isNotEmpty && sections.isEmpty) {
          throw const FormatException('core.md 缺少章节标题。');
        }
        for (final entry in sections.entries) {
          if (entry.key != 'PROMOTED_L3') {
            final text = entry.value.join('\n').trim();
            if (text.isNotEmpty) {
              pinned.add((agent: group.key, name: entry.key, text: text));
            }
            continue;
          }
          final lines = <String>[];
          String? id;
          final mirrorIds = <String>{};
          void mirror() {
            final key = id;
            if (key == null) return;
            final text = lines.join('\n').trim();
            if (text.isEmpty || !mirrorIds.add(key)) {
              throw FormatException('core.md 的 L3 标识 $key 缺少正文或重复。');
            }
            if (source != null) {
              final note = active[key];
              if (note == null ||
                  note.layer != OxMemoryLayer.l3 ||
                  note.content != text ||
                  note.javaSource!.sourceDeleted) {
                stale++;
              }
              return;
            }
            active[key] = OxMemoryRecord(
              id: key,
              agentId: group.key,
              layer: OxMemoryLayer.l3,
              content: text,
              javaSource: OxJavaMemorySource(group.key, 'core.md', {'id': key}),
            );
          }

          for (final line in entry.value) {
            final header = RegExp(r'^- \[([^\]]+)\] (.*)$').firstMatch(line);
            if (header != null) {
              mirror();
              id = header[1]!;
              lines
                ..clear()
                ..add(header[2]!);
            } else if (id != null) {
              lines.add(line);
            } else if (line.trim().isNotEmpty &&
                !line.trim().startsWith('（暂无常驻核心记忆')) {
              throw const FormatException('PROMOTED_L3 缺少条目标识。');
            }
          }
          mirror();
        }
      }
      notes.addAll(active.values);
    }
    return OxJavaMemoryImport(
      List.unmodifiable(notes),
      List.unmodifiable(grouped.keys),
      List.unmodifiable(pinned),
      excluded,
      stale,
    );
  }

  static String _time(Object? raw) {
    if (raw == null || raw == 0) return '';
    if (raw is! int || raw < 0 || raw > 8640000000000000) {
      throw const FormatException('旧版记忆时间格式不完整。');
    }
    return DateTime.fromMillisecondsSinceEpoch(
      raw,
      isUtc: true,
    ).toIso8601String();
  }

  static Map<String, dynamic> _sortMap(Map<String, dynamic> fields) => {
    for (final key in fields.keys.toList()..sort())
      key: switch (fields[key]) {
        Map<String, dynamic> value => _sortMap(value),
        List value => [
          for (final part in value)
            if (part is Map<String, dynamic>) _sortMap(part) else part,
        ],
        final value => value,
      },
  };

  OxJavaMemoryPlan plan(
    Map<String, String> targets,
    Iterable<OxMemoryRecord> local, {
    bool keepCopies = false,
  }) {
    final ids = <(String, OxMemoryLayer, String), OxMemoryRecord>{};
    final origins = <(String, String, String), List<OxMemoryRecord>>{};
    final taken = <(String, String)>{};
    void index(OxMemoryRecord note) {
      taken.add((note.agentId, note.id));
      if (!note.isLongTerm) return;
      ids[(note.agentId, note.layer, note.id)] = note;
      final original = note.javaSource;
      if (original != null) {
        (origins[(note.agentId, original.agent, original.publicId)] ??= []).add(
          note,
        );
      }
    }

    local.forEach(index);
    final decisions = <OxJavaMemoryDecision>[];
    for (final incoming in records) {
      final target = targets[incoming.agentId];
      if (target == null || target.isEmpty) continue;
      var candidate = incoming.copyWith(agentId: target);
      final previous =
          origins[(target, incoming.javaSource!.agent, incoming.id)] ??
          const <OxMemoryRecord>[];
      final same = previous.any((record) => _sameRecord(record, candidate));
      final sameKey = ids[(target, incoming.layer, incoming.id)];
      final conflict = List<OxMemoryRecord>.unmodifiable({
        ?sameKey,
        ...previous,
      });
      OxJavaMemoryAction action;
      if (same) {
        action = OxJavaMemoryAction.duplicate;
      } else if (conflict.isEmpty) {
        action = OxJavaMemoryAction.add;
        index(candidate);
      } else if (!keepCopies) {
        action = OxJavaMemoryAction.keepLocal;
      } else {
        var copyId = '${incoming.id}~java';
        for (var n = 2; taken.contains((target, copyId)); n++) {
          copyId = '${incoming.id}~java-$n';
        }
        candidate = candidate.copyWith(id: copyId);
        action = OxJavaMemoryAction.copy;
        index(candidate);
      }
      decisions.add(OxJavaMemoryDecision(action, candidate, conflict));
    }
    return OxJavaMemoryPlan(
      this,
      Map.unmodifiable(targets),
      keepCopies,
      List.unmodifiable(decisions),
    );
  }

  static bool _sameRecord(OxMemoryRecord saved, OxMemoryRecord candidate) =>
      jsonEncode(saved.copyWith(id: candidate.id).toJson()) ==
      jsonEncode(candidate.toJson());
}

enum OxJavaMemoryAction { add, duplicate, keepLocal, copy }

class OxJavaMemoryDecision {
  const OxJavaMemoryDecision(this.action, this.record, this.local);
  final OxJavaMemoryAction action;
  final OxMemoryRecord record;
  final List<OxMemoryRecord> local;
  bool get writes =>
      action == OxJavaMemoryAction.add || action == OxJavaMemoryAction.copy;
}

class OxJavaMemoryPlan {
  const OxJavaMemoryPlan(
    this.source,
    this.targets,
    this.keepCopies,
    this.entries,
  );
  final OxJavaMemoryImport source;
  final Map<String, String> targets;
  final bool keepCopies;
  final List<OxJavaMemoryDecision> entries;
  String get signature => jsonEncode([
    for (final entry in entries)
      [
        entry.action.name,
        entry.record.agentId,
        entry.record.id,
        [for (final n in entry.local) n.toJson()],
      ],
  ]);
}
