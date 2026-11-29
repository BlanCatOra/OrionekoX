import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'ox_core_memory.dart';
import 'ox_memory_record.dart';

/// UTF-16 区间指向修剪了首尾空白的原文。回执保存区间和校验值。
class OxMemoryExcerptRange {
  const OxMemoryExcerptRange._(
    this.start,
    this.end,
    this.digest,
    this.leadingEllipsis,
    this.trailingEllipsis,
  );

  OxMemoryExcerptRange.capture(
    this.start,
    this.end,
    String text, {
    this.leadingEllipsis = false,
    this.trailingEllipsis = false,
  }) : digest = OxCoreMemorySource.fingerprint(text);

  final int start, end;
  final String digest;
  final bool leadingEllipsis, trailingEllipsis;

  String? restore(String body) {
    if (start < 0 || end <= start || end > body.length) return null;
    bool splitsSurrogate(int index) =>
        index > 0 &&
        index < body.length &&
        (body.codeUnitAt(index - 1) & 0xfc00) == 0xd800 &&
        (body.codeUnitAt(index) & 0xfc00) == 0xdc00;
    if (splitsSurrogate(start) || splitsSurrogate(end)) return null;
    final excerpt =
        '${leadingEllipsis ? '…' : ''}'
        '${body.substring(start, end)}${trailingEllipsis ? '…' : ''}';
    return OxCoreMemorySource.fingerprint(excerpt) == digest ? excerpt : null;
  }

  Map<String, Object> toJson() => {
    'start': start,
    'end': end,
    'sha256': digest,
    if (leadingEllipsis) 'leadingEllipsis': true,
    if (trailingEllipsis) 'trailingEllipsis': true,
  };

  static OxMemoryExcerptRange? read(Object? raw) {
    if (raw case {'start': int start, 'end': int end, 'sha256': String digest}
        when start >= 0 &&
            end > start &&
            OxCoreMemorySource.isFingerprint(digest) &&
            (raw['leadingEllipsis'] ?? false) is bool &&
            (raw['trailingEllipsis'] ?? false) is bool) {
      return OxMemoryExcerptRange._(
        start,
        end,
        digest,
        raw['leadingEllipsis'] == true,
        raw['trailingEllipsis'] == true,
      );
    }
    return null;
  }
}

class OxCoreMemorySource {
  const OxCoreMemorySource(
    this.id,
    this.version,
    this.digest, {
    this.layer = OxMemoryLayer.l3,
    this.excerpt = false,
    this.semantic = false,
    this.range,
    this.sourceDigest,
  });

  factory OxCoreMemorySource.capture(
    OxMemoryRecord record, {
    OxMemoryExcerptRange? range,
    bool semantic = false,
  }) => OxCoreMemorySource.captureVersion(
    record.id,
    record.layer,
    record.currentVersion,
    range: range,
    semantic: semantic,
  );

  factory OxCoreMemorySource.captureVersion(
    String id,
    OxMemoryLayer layer,
    OxMemoryVersion version, {
    OxMemoryExcerptRange? range,
    bool semantic = false,
  }) => OxCoreMemorySource(
    id,
    version.number,
    fingerprint(version.content),
    layer: layer,
    excerpt: range != null,
    semantic: semantic,
    range: range,
    sourceDigest: fingerprintSource(version),
  );

  final String id;
  final int version;
  final String digest;
  final OxMemoryLayer layer;
  final bool excerpt;
  final bool semantic;
  final OxMemoryExcerptRange? range;
  final String? sourceDigest;

  static final _sha256 = RegExp(r'^[a-f0-9]{64}$');
  static bool isFingerprint(Object? value) =>
      value is String && value.length == 64 && _sha256.hasMatch(value);

  static String fingerprint(String content) =>
      sha256.convert(utf8.encode(content)).toString();

  static String fingerprintSource(OxMemoryVersion version) =>
      version.sourceFingerprint;

  bool matches(OxMemoryRecord record) =>
      record.id == id &&
      record.layer == layer &&
      record.version == version &&
      fingerprint(record.content) == digest;

  OxMemoryVersion? versionIn(OxMemoryRecord record) =>
      record.layer == layer ? _bodyVersionIn(record) : null;

  OxMemoryVersion? _bodyVersionIn(OxMemoryRecord record) {
    if (record.id != id) return null;
    final candidate = record.version == version
        ? record.currentVersion
        : record.history.where((row) => row.number == version).singleOrNull;
    if (candidate == null || fingerprint(candidate.content) != digest) {
      return null;
    }
    return candidate;
  }

  OxMemoryVersion? versionWithSourceIn(OxMemoryRecord record) {
    final version = versionIn(record);
    return version != null && sourceDigest == fingerprintSource(version)
        ? version
        : null;
  }

  /// 手动回读回执。旧层级必须有实际迁移记录，多个匹配时须重新核对。
  ({OxMemoryRecord record, OxMemoryVersion version})? locateHistorical(
    String owner,
    Iterable<OxMemoryRecord> records,
  ) {
    if (owner.isEmpty || sourceDigest == null) return null;
    ({OxMemoryRecord record, OxMemoryVersion version})? match;
    for (final record in records) {
      if (record.agentId != owner) continue;
      final candidate = _bodyVersionIn(record);
      if (candidate == null ||
          sourceDigest != candidate.sourceFingerprint ||
          !record.heldVersion(layer, candidate)) {
        continue;
      }
      if (match != null) return null;
      match = (record: record, version: candidate);
    }
    return match;
  }

  String? sentText(OxMemoryVersion verified) {
    final body = verified.content.trim();
    if (body.isEmpty) return null;
    return excerpt ? range?.restore(body) : body;
  }

  Map<String, Object> toJson() => {
    'id': id,
    'layer': layer.key,
    'version': version,
    'sha256': digest,
    if (excerpt) 'excerpt': true,
    if (semantic) 'semantic': true,
    'excerptRange': ?range?.toJson(),
    'sourceSha256': ?sourceDigest,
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
                OxCoreMemorySource.isFingerprint(digest)) {
          final layer = switch ((recall, key)) {
            (true, 'L1') => OxMemoryLayer.l1,
            (true, 'L2') => OxMemoryLayer.l2,
            (false, 'L3') => OxMemoryLayer.l3,
            _ => null,
          };
          if (layer == null ||
              !seen.add((layer, id)) ||
              (row.containsKey('sourceSha256') &&
                  !OxCoreMemorySource.isFingerprint(row['sourceSha256'])) ||
              (recall &&
                  row.containsKey('excerpt') &&
                  row['excerpt'] is! bool)) {
            return null;
          }
          final excerpt = recall && row['excerpt'] == true;
          refs.add(
            OxCoreMemorySource(
              id,
              v,
              digest,
              layer: layer,
              excerpt: excerpt,
              range: excerpt
                  ? OxMemoryExcerptRange.read(row['excerptRange'])
                  : null,
              sourceDigest: row['sourceSha256'] as String?,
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
    final confirmed = {
      for (final m in sent)
        if (m['content'] case final String text)
          for (final row in _origins[m] ?? const <OxMemoryRecord>[])
            if (_hasLine(text, '- ${row.content.trim()}')) row,
    };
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
        if (confirmed.contains(row)) OxCoreMemorySource.capture(row),
    ], uncertain: uncertain);
  }
}
