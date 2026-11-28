import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'ox_core_memory.dart';
import 'ox_memory_record.dart';

class OxCoreMemorySource {
  const OxCoreMemorySource(
    this.id,
    this.version,
    this.digest, {
    this.layer = OxMemoryLayer.l3,
    this.excerpt = false,
    this.semantic = false,
  });
  final String id;
  final int version;
  final String digest;
  final OxMemoryLayer layer;
  final bool excerpt;
  final bool semantic;

  static String fingerprint(String content) =>
      sha256.convert(utf8.encode(content)).toString();

  bool matches(OxMemoryRecord record) =>
      record.id == id &&
      record.layer == layer &&
      record.version == version &&
      fingerprint(record.content) == digest;

  Map<String, Object> toJson() => {
    'id': id,
    'layer': layer.key,
    'version': version,
    'sha256': digest,
    if (excerpt) 'excerpt': true,
    if (semantic) 'semantic': true,
  };
}

class OxCoreMemoryReceipt {
  const OxCoreMemoryReceipt(this.owner, this.sources, {this.uncertain = false});
  final String owner;
  final List<OxCoreMemorySource> sources;
  final bool uncertain;

  Map<String, Object> toJson() => {
    'owner': owner,
    'records': [for (final row in sources) row.toJson()],
    if (uncertain) 'uncertain': true,
  };

  static OxCoreMemoryReceipt? read(Object? raw, {bool recall = false}) {
    if (raw case {'owner': String owner, 'records': List records}) {
      if (owner.isEmpty ||
          records.length > (recall ? 3 : OxCoreMemory.maxEntries)) {
        return null;
      }
      final refs = <OxCoreMemorySource>[];
      final seen = <(OxMemoryLayer, String)>{};
      for (final row in records) {
        if (row
            case {
              'id': String id,
              'layer': String key,
              'version': int v,
              'sha256': String digest,
            }
            when id.isNotEmpty &&
                v > 0 &&
                RegExp(r'^[a-f0-9]{64}$').hasMatch(digest)) {
          final layer = switch ((recall, key)) {
            (true, 'L1') => OxMemoryLayer.l1,
            (true, 'L2') => OxMemoryLayer.l2,
            (false, 'L3') => OxMemoryLayer.l3,
            _ => null,
          };
          if (layer == null ||
              !seen.add((layer, id)) ||
              (recall &&
                  row.containsKey('excerpt') &&
                  row['excerpt'] is! bool)) {
            return null;
          }
          refs.add(
            OxCoreMemorySource(
              id,
              v,
              digest,
              layer: layer,
              excerpt: recall && row['excerpt'] == true,
            ),
          );
        } else {
          return null;
        }
      }
      return OxCoreMemoryReceipt(
        owner,
        List.unmodifiable(refs),
        uncertain: raw['uncertain'] == true,
      );
    }
    return null;
  }
}

/// 按排版时的消息和段落跟踪完整条目；此对象只活到本轮请求写出。
class OxCoreMemoryPlacement {
  OxCoreMemoryPlacement(this.selection, Map<String, dynamic> message) {
    _origins[message] = selection.records;
  }
  final OxCoreMemory selection;
  final _origins = Map<Map<String, dynamic>, List<OxMemoryRecord>>.identity();

  static bool _hasLine(String text, String line, {bool unique = false}) {
    int found = 0, start = 0;
    while (start < text.length) {
      final index = text.indexOf(line, start);
      if (index < 0) break;
      final end = index + line.length;
      if ((index == 0 || text.codeUnitAt(index - 1) == 10) &&
          (end == text.length || text.codeUnitAt(end) == 10)) {
        found++;
        if (!unique || found > 1) break;
      }
      start = index + 1;
    }
    return found == 1;
  }

  /// 预处理在原消息内修改正文，或将多个系统消息合为一条。
  void textReplaced(
    List<Map<String, dynamic>> origins,
    Map<String, dynamic> updated,
    String before,
  ) {
    final known = origins.expand(
      (m) => _origins[m] ?? const <OxMemoryRecord>[],
    );
    if (known.isEmpty) return;
    final after = updated['content'];
    if (after is! String) return;
    _origins[updated] = [
      for (final row in known)
        if (_hasLine(before, '- ${row.content.trim()}', unique: true) &&
            _hasLine(after, '- ${row.content.trim()}', unique: true))
          row,
    ];
  }

  OxCoreMemoryReceipt receipt(
    String owner,
    List<Map<String, dynamic>> original,
    List<Map<String, dynamic>> sent,
  ) {
    final confirmed = {for (final m in sent) ...?_origins[m]};
    final previous = Set<Map<String, dynamic>>.identity()..addAll(original);
    final rewritten = sent.where((m) => !previous.contains(m));
    final uncertain = selection.records.any(
      (row) =>
          !confirmed.contains(row) &&
          rewritten.any(
            (m) =>
                m['content'] is String &&
                _hasLine(m['content'] as String, '- ${row.content.trim()}'),
          ),
    );
    return OxCoreMemoryReceipt(owner, [
      for (final row in selection.records)
        if (confirmed.contains(row))
          OxCoreMemorySource(
            row.id,
            row.version,
            OxCoreMemorySource.fingerprint(row.content),
          ),
    ], uncertain: uncertain);
  }
}
