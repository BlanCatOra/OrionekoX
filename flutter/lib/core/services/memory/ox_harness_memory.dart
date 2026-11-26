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
  static final _words = RegExp(r'[a-z0-9]+');
  static final _han = RegExp(r'[\u3400-\u9fff]+');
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
    final matches = <({OxMemoryRecord record, String key, int score})>[];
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
      final content = record.content.toLowerCase();
      final latin = _words.allMatches(content).map((word) => word[0]).toSet();
      var score = 0;
      for (final term in terms) {
        if (_han.hasMatch(term)
            ? content.contains(term)
            : latin.contains(term)) {
          score++;
        }
      }
      if (score > 0) matches.add((record: record, key: key, score: score));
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
      for (final match in _han.allMatches(text))
        for (var i = 1; i < match[0]!.length; i++)
          match[0]!.substring(i - 1, i + 1),
    };
    terms.removeAll(_queryNoise);
    return terms;
  }

  static String _clip(String content, int limit) {
    final bytes = utf8.encode(content);
    if (bytes.length <= limit) return content;
    if (limit < 4) return '';
    var end = limit - 3;
    while (end > 0 && bytes[end] & 0xc0 == 0x80) {
      end--;
    }
    return '${utf8.decode(bytes.sublist(0, end)).trimRight()}…';
  }
}
