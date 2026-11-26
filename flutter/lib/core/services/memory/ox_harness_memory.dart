import 'dart:convert';
import 'dart:math' as math;

import 'package:orionekox/core/services/harness/harness_digest.dart';

import 'ox_memory_record.dart';

/// 向当前会话的 Harness 提供本地记忆的范围。
enum OxHarnessMemoryScope {
  off('关闭'),
  session('仅本会话'),
  agent('当前 Agent');

  const OxHarnessMemoryScope(this.label);

  final String label;

  static OxHarnessMemoryScope fromKey(Object? key) => switch (key) {
    'session' => session,
    'agent' => agent,
    _ => off,
  };
}

/// 发送给 Harness 的一条相关记忆。
class OxHarnessMemoryExcerpt {
  const OxHarnessMemoryExcerpt({
    required this.key,
    required this.id,
    required this.layer,
    required this.content,
  });

  /// 只在客户端游标中使用的记录标识，不发送给 Harness。
  final String key;
  final String id;
  final String layer;
  final String content;

  /// 同一原文的不同摘录分别确认，正文仍由原文版本控制。
  String get receiptKey => OxHarnessDigest.sha256Hex('$key\u0000$content');

  Map<String, String> toJson() => {
    'id': id,
    'layer': layer,
    'content': content,
  };
}

/// 当前获准的记录版本与本轮候选。游标仅保存局部标识及版本摘要。
class OxHarnessMemorySnapshot {
  const OxHarnessMemorySnapshot({
    required this.agentId,
    this.scope = OxHarnessMemoryScope.off,
    this.versions = const {},
    this.excerpts = const [],
    this.notice,
  });

  final String agentId;
  final OxHarnessMemoryScope scope;
  final Map<String, String> versions;
  final List<OxHarnessMemoryExcerpt> excerpts;
  final String? notice;

  bool get enabled => scope != OxHarnessMemoryScope.off;

  OxHarnessMemorySnapshot withoutSharing() =>
      OxHarnessMemorySnapshot(agentId: agentId);

  bool matches(OxHarnessMemorySnapshot other) =>
      agentId == other.agentId &&
      scope == other.scope &&
      versions.length == other.versions.length &&
      versions.entries.every(
        (entry) => other.versions[entry.key] == entry.value,
      );
}

/// 只选择有匹配依据且归属符合授权的原文。附件和本机路径不作为协议字段。
abstract final class OxHarnessMemory {
  static const _recordLimit = 8;
  static const _maxIdBytes = 256;
  static const _maxRecordBytes = 6000;
  static const _maxBodyBytes = 16000;
  static final _controls = RegExp(r'[\x00-\x1f\x7f-\x9f]');
  static final _words = RegExp(r'[a-z0-9]+', caseSensitive: false);
  static final _han = RegExp(
    r'[\u3400-\u4dbf\u4e00-\u9fff\uf900-\ufaff\u{20000}-\u{323af}]+',
    unicode: true,
  );
  static const _queryNoise = {
    'about',
    'could',
    'have',
    'please',
    'should',
    'thank',
    'that',
    'the',
    'tell',
    'this',
    'what',
    'when',
    'where',
    'which',
    'with',
    'would',
    'you',
    'your',
    '怎么',
    '什么',
    '你好',
    '谢谢',
    '关于',
    '我想',
    '请问',
    '一下',
    '能否',
    '告诉',
    '诉我',
    '能不',
    '能帮',
    '帮我',
  };

  static OxHarnessMemorySnapshot select({
    required String agentId,
    required String sessionId,
    required OxHarnessMemoryScope scope,
    required String query,
    required Iterable<OxMemoryRecord> records,
    required Map<String, Set<String>> allowedTurns,
    required Set<String> conversationText,
  }) {
    if (scope == OxHarnessMemoryScope.off || agentId.isEmpty) {
      return OxHarnessMemorySnapshot(agentId: agentId);
    }

    final terms = _queryTerms(query);
    final versions = <String, String>{};
    final matches =
        <
          ({OxMemoryRecord record, String key, int score, int start, int end})
        >[];
    for (final record in records) {
      if (record.agentId != agentId ||
          record.layer == OxMemoryLayer.l3 ||
          record.id.trim().isEmpty ||
          _controls.hasMatch(record.id) ||
          utf8.encode(record.id).length > _maxIdBytes ||
          record.content.trim().isEmpty ||
          (scope == OxHarnessMemoryScope.session &&
              record.sourceSession != sessionId)) {
        continue;
      }
      final source = allowedTurns[record.sourceSession];
      if (record.sourceTurnId.isNotEmpty &&
          (source == null || !source.contains(record.sourceTurnId))) {
        continue;
      }
      if (record.sourceSession.startsWith('s_') && source == null) continue;
      if (record.layer == OxMemoryLayer.l0 &&
          (record.sourceSession != sessionId || record.sourceTurnId.isEmpty)) {
        continue;
      }

      final key = OxHarnessDigest.sha256Hex(
        '${record.layer.key}\u0000${record.id}',
      );
      final version = OxHarnessDigest.sha256Hex(
        jsonEncode([record.content, record.sourceSession, record.sourceTurnId]),
      );
      if (versions.containsKey(key)) continue;
      versions[key] = version;

      if (terms.isEmpty || conversationText.contains(record.content.trim())) {
        continue;
      }
      final content = record.content.trim();
      final latin = <String, int>{};
      for (final word in _words.allMatches(content)) {
        latin.putIfAbsent(word[0]!.toLowerCase(), () => word.start);
      }
      var score = 0;
      var start = 0;
      var length = 0;
      for (final term in terms) {
        final position = _han.hasMatch(term)
            ? content.indexOf(term)
            : (latin[term] ?? -1);
        if (position < 0) continue;
        score++;
        if (term.length > length ||
            (term.length == length && position < start)) {
          start = position;
          length = term.length;
        }
      }
      if (score > 0) {
        matches.add((
          record: record,
          key: key,
          score: score,
          start: start,
          end: start + length,
        ));
      }
    }
    matches.sort((a, b) {
      final related = b.score.compareTo(a.score);
      if (related != 0) return related;
      return b.record.updatedAt.compareTo(a.record.updatedAt);
    });

    final excerpts = <OxHarnessMemoryExcerpt>[];
    final ids = <String>{};
    final contents = <String>{};
    var remaining = _maxBodyBytes;
    for (final entry in matches) {
      final record = entry.record;
      final content = _clip(
        record.content.trim(),
        math.min(_maxRecordBytes, remaining),
        entry.start,
        entry.end,
      );
      if (content.isEmpty || !ids.add(record.id) || !contents.add(content)) {
        continue;
      }
      remaining -= utf8.encode(content).length;
      excerpts.add(
        OxHarnessMemoryExcerpt(
          key: entry.key,
          id: record.id,
          layer: record.layer.key.toLowerCase(),
          content: content,
        ),
      );
      if (excerpts.length == _recordLimit || remaining == 0) break;
    }
    return OxHarnessMemorySnapshot(
      agentId: agentId,
      scope: scope,
      versions: versions,
      excerpts: excerpts,
    );
  }

  static Set<String> _queryTerms(String query) {
    final runes = query.toLowerCase().runes.take(1024);
    final text = String.fromCharCodes(runes);
    final terms = <String>{
      for (final match in _words.allMatches(text))
        if (match[0]!.length >= 3) match[0]!,
    };
    for (final match in _han.allMatches(text)) {
      final characters = match[0]!.runes.toList();
      for (var i = 1; i < characters.length; i++) {
        terms.add(String.fromCharCodes([characters[i - 1], characters[i]]));
      }
    }
    terms.removeAll(_queryNoise);
    return terms;
  }

  static String _clip(String content, int limit, int matchStart, int matchEnd) {
    final bytes = utf8.encode(content);
    if (bytes.length <= limit) return content;

    // 两侧各为省略号预留三个字节。边界从原文的 UTF-8 字符之间切开。
    final window = limit - 6;
    final firstMatchByte = utf8.encode(content.substring(0, matchStart)).length;
    final matchBytes = utf8
        .encode(content.substring(matchStart, matchEnd))
        .length;
    if (matchBytes > window) return '';
    var start = (firstMatchByte - window ~/ 3).clamp(0, bytes.length - window);
    start = math.max(start, firstMatchByte + matchBytes - window);
    while (start < firstMatchByte && bytes[start] & 0xc0 == 0x80) {
      start++;
    }
    var end = math.min(start + window, bytes.length);
    while (end < bytes.length && bytes[end] & 0xc0 == 0x80) {
      end--;
    }
    final excerpt = utf8.decode(bytes.sublist(start, end)).trim();
    return '${start == 0 ? '' : '…'}$excerpt${end == bytes.length ? '' : '…'}';
  }
}
