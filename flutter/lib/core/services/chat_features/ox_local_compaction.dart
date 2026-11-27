import 'package:orionekox/core/services/credentials/ox_credential_vault.dart';

/// 本地会话摘要所收拢的消息。归属同时取自会话和 Agent。
class OxLocalCompaction {
  const OxLocalCompaction._(
    this.sessionId,
    this.agentId,
    this.messages,
    this.replaced,
  );
  static const key = 'localCompaction';
  final String sessionId, agentId;
  final List<Map<String, dynamic>> messages;
  final Set<String> replaced;

  factory OxLocalCompaction.capture({
    required String sessionId,
    required String agentId,
    required List<Map<String, dynamic>> messages,
    required Set<String> replaced,
  }) => OxLocalCompaction._(
    sessionId,
    agentId,
    List.unmodifiable(messages.map(OxStateSecretCodec.deepCopyMap)),
    Set.unmodifiable(replaced),
  );

  OxLocalCompaction forAgent(String agent) =>
      OxLocalCompaction._(sessionId, agent, messages, replaced);

  Map<String, dynamic> toJson() => {
    'session': sessionId,
    'agent': agentId,
    'messages': messages,
    if (replaced.isNotEmpty) 'replaced': replaced.toList(),
  };

  static OxLocalCompaction? read(
    Map summary, {
    required String session,
    required String agent,
  }) {
    final data = summary[key];
    if (session.isEmpty ||
        agent.isEmpty ||
        summary['id'] is! String ||
        !(summary['id'] as String).startsWith('compact_') ||
        data is! Map ||
        data['session'] != session ||
        data['agent'] != agent ||
        summary['isUser'] != false ||
        summary['fromTranscript'] == true ||
        data['messages'] is! List) {
      return null;
    }
    final ids = <String>{};
    final rows = <Map<String, dynamic>>[];
    for (final row in data['messages'] as List) {
      if (row is! Map<String, dynamic> ||
          row[key] != null ||
          row['id'] is! String ||
          (row['id'] as String).isEmpty ||
          row['id'] == summary['id'] ||
          !ids.add(row['id'] as String) ||
          row['text'] is! String ||
          row['isUser'] is! bool) {
        return null;
      }
      rows.add(row);
    }
    final replaced = data['replaced'] ?? const [];
    if (rows.isEmpty ||
        replaced is! List ||
        replaced.any(
          (id) =>
              id is! String ||
              id.isEmpty ||
              id == summary['id'] ||
              ids.contains(id),
        )) {
      return null;
    }
    return OxLocalCompaction._(
      session,
      agent,
      List.unmodifiable(rows),
      Set.unmodifiable(replaced.cast<String>()),
    );
  }

  static bool archivedRows(List rows) =>
      rows.whereType<Map>().any((row) => row.containsKey(key));

  static bool containsArchives(Map state) {
    final messages = state['chatMessages'];
    return messages is Map &&
        messages.values.whereType<List>().any(archivedRows);
  }

  static void validateBackup(Map data, Map<String, String> owners) {
    final messages = data['chatMessages'];
    if (messages is! Map) return;
    for (final entry in messages.entries) {
      if (entry.value is! List) continue;
      final represented = <String>{};
      final rows = (entry.value as List).whereType<Map>().toList();
      if (!rows.any((row) => row.containsKey(key))) continue;
      for (final row in rows) {
        if (row['id'] is String && !represented.add(row['id'] as String)) {
          throw const FormatException('会话中有重复的压缩原文或消息。');
        }
        if (!row.containsKey(key)) continue;
        final agent = owners[entry.key];
        final archive = agent == null || entry.key is! String
            ? null
            : read(row, session: entry.key as String, agent: agent);
        if (archive == null) throw const FormatException('压缩原文的格式或会话归属有误。');
        for (final original in archive.messages) {
          if (!represented.add(original['id'] as String)) {
            throw const FormatException('会话中有重复的压缩原文或消息。');
          }
        }
        for (final id in archive.replaced) {
          if (!represented.add(id)) {
            throw const FormatException('会话中有重复的压缩摘要。');
          }
        }
      }
    }
  }

  /// 合并两次备份时保持本机已恢复或已收拢的消息状态。新出现的压缩原文仍随摘要保存。
  static List mergeSession(
    List local,
    List incoming,
    String session,
    String agent,
  ) {
    final localOriginals = <String, Map<String, dynamic>>{};
    final hidden = <String>{};
    final summaries = <String, OxLocalCompaction>{};
    for (final row in local.whereType<Map<String, dynamic>>()) {
      if (row['id'] is! String) continue;
      final id = row['id'] as String;
      final archive = read(row, session: session, agent: agent);
      if (archive == null) {
        localOriginals[id] = row;
      } else {
        summaries[id] = archive;
        for (final original in archive.messages) {
          final originalId = original['id'] as String;
          localOriginals[originalId] = original;
          hidden.add(originalId);
        }
        hidden.addAll(archive.replaced);
      }
    }
    final additions = <dynamic>[], moved = <String>{};
    for (final row in incoming) {
      if (row is! Map || !row.containsKey(key)) {
        if (row is! Map ||
            (!hidden.contains(row['id']) &&
                !summaries.containsKey(row['id']))) {
          additions.add(row);
        }
        continue;
      }
      final archive = read(row, session: session, agent: agent)!;
      final id = row['id'] as String;
      final sourceIds = archive.messages.map((m) => m['id'] as String).toSet();
      // 同一批本机原文在源备份中又被压缩过。保留本机修订，按源会话中的顺序合成更完整的一份。
      final sources = {id, ...archive.replaced};
      final related = summaries.entries
          .where(
            (s) =>
                sources.contains(s.key) &&
                s.value.messages.every((m) => sourceIds.contains(m['id'])),
          )
          .map((e) => e.key)
          .toSet();
      final prior = related.firstOrNull;
      if (prior != null) {
        final keptElsewhere = {
          for (final s in summaries.entries)
            if (!related.contains(s.key))
              for (final original in s.value.messages) original['id'],
        };
        final originals = [
          for (final m in archive.messages)
            if (!keptElsewhere.contains(m['id'])) localOriginals[m['id']] ?? m,
        ];
        final replaced = {
          for (final old in related) ...summaries[old]!.replaced,
          ...sources,
          ...related,
        }..remove(prior);
        final expanded = OxLocalCompaction.capture(
          sessionId: session,
          agentId: agent,
          messages: originals,
          replaced: replaced,
        );
        additions.add({
          ...Map<String, dynamic>.from(row),
          'id': prior,
          key: expanded.toJson(),
        });
        moved.addAll([
          ...originals.map((m) => m['id'] as String),
          ...related.where((old) => old != prior),
        ]);
        continue;
      }
      final missing = archive.messages
          .where((m) => !localOriginals.containsKey(m['id']))
          .toList();
      if (missing.isEmpty) continue;
      if (summaries[id] case final localArchive?) {
        // 同一摘要在两份备份中各保留了部分原文，位置由源消息的相邻标识确定。
        final additionsAfter = <String?, List<Map<String, dynamic>>>{};
        final ownIds = localArchive.messages.map((m) => m['id']).toSet();
        String? previous;
        for (final m in archive.messages) {
          if (ownIds.contains(m['id'])) {
            previous = m['id'] as String;
          } else if (!localOriginals.containsKey(m['id'])) {
            (additionsAfter[previous] ??= []).add(m);
          }
        }
        final originals = [
          ...?additionsAfter[null],
          for (final m in localArchive.messages) ...[
            m,
            ...?additionsAfter[m['id']],
          ],
        ];
        additions.add({
          ...Map<String, dynamic>.from(row),
          key: OxLocalCompaction.capture(
            sessionId: session,
            agentId: agent,
            messages: originals,
            replaced: localArchive.replaced,
          ).toJson(),
        });
        continue;
      }
      if (hidden.contains(id)) {
        throw const FormatException('备份中有两份来源不一致的压缩摘要。');
      }
      if (missing.length == archive.messages.length) {
        additions.add(row);
        continue;
      }
      // 独立压缩或本机已经恢复时，已有正文保留其当前状态，只有缺少的历史随导入摘要保存。
      final partial = OxLocalCompaction.capture(
        sessionId: session,
        agentId: agent,
        messages: missing,
        replaced: archive.replaced.difference({
          ...localOriginals.keys,
          ...summaries.keys,
          ...hidden,
        }),
      );
      additions.add({...Map<String, dynamic>.from(row), key: partial.toJson()});
    }
    // 将导入的新消息放回相邻原文的位置，同时保留仅在本机存在的消息顺序。
    final existing = <Object, dynamic>{};
    Object keyOf(dynamic row) =>
        row is Map && row['id'] is String && (row['id'] as String).isNotEmpty
        ? row['id'] as String
        : Object();
    for (final row in local) {
      final id = keyOf(row);
      if (!moved.contains(id)) existing[id] = row;
    }
    final before = <Object, List<dynamic>>{};
    final pending = <dynamic>[];
    Object? lastAnchor;
    for (final row in additions) {
      final id = keyOf(row);
      if (moved.contains(id)) continue;
      if (existing.containsKey(id)) {
        if (pending.isNotEmpty) {
          before[id] = List.of(pending);
          pending.clear();
        }
        existing[id] = row;
        lastAnchor = id;
      } else {
        pending.add(row);
      }
    }
    return [
      for (final entry in existing.entries) ...[
        ...?before[entry.key],
        entry.value,
        if (entry.key == lastAnchor) ...pending,
      ],
      if (lastAnchor == null) ...pending,
    ];
  }
}
