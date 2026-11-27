import 'dart:math' as math;

import 'ox_core_memory_receipt.dart';
import 'ox_memory_record.dart';

typedef OxRecallSpan = ({
  OxMemoryRecord record,
  int start,
  int end,
  bool excerpt,
});

typedef _RecallText = ({
  String text,
  List<OxRecallSpan> spans,
  Set<OxMemoryRecord> uncertain,
});

/// 记录本轮排版时实际插入的正文区间，直到请求写出。
class OxRecallPlacement {
  OxRecallPlacement(Map<Map<String, dynamic>, List<OxRecallSpan>> placed)
    : records = List.unmodifiable({
        for (final spans in placed.values)
          for (final span in spans) span.record,
      }) {
    for (final entry in placed.entries) {
      _messages[entry.key] = (
        text: entry.key['content'] as String,
        spans: entry.value,
        uncertain: const {},
      );
    }
  }

  final List<OxMemoryRecord> records;
  final _messages = Map<Map<String, dynamic>, _RecallText>.identity();
  static final _word = RegExp(r'[\p{L}\p{M}\p{N}\p{Pc}]', unicode: true);

  /// 使用 Operit 给出的原消息，按相同方式定位合并前的每段正文。
  void textReplaced(
    List<Map<String, dynamic>> origins,
    Map<String, dynamic> updated,
    String before,
  ) {
    if (!origins.any(_messages.containsKey)) return;
    final after = updated['content'];
    if (after is! String) return;
    final parts = <String>[];
    final spans = <OxRecallSpan>[];
    final uncertain = <OxMemoryRecord>{};
    var offset = 0;
    for (final origin in origins) {
      final part = _text(origin['content']);
      parts.add(part);
      final previous = _messages[origin];
      if (previous != null) {
        uncertain.addAll(previous.uncertain);
        if (part == previous.text) {
          spans.addAll(
            previous.spans.map((span) => _at(span, span.start + offset)),
          );
        } else {
          uncertain.addAll(previous.spans.map((span) => span.record));
        }
      }
      offset += part.length + 2;
    }
    final retained = <OxRecallSpan>[];
    if (parts.join('\n\n') != before) {
      uncertain.addAll(spans.map((span) => span.record));
    } else if (before == after) {
      retained.addAll(spans);
    } else if (spans.isNotEmpty) {
      final preserved = _uniqueIndex(after, before);
      final (prefix, suffix) = _commonEdges(before, after);
      final aligned = math.min(before.length, after.length);
      // 重合的前后缀存在多种对齐方式，只沿能唯一对齐的两端传递区间。
      final prefixEnd = math.min(prefix, aligned - suffix);
      final suffixStart = before.length - math.min(suffix, aligned - prefix);
      final delta = after.length - before.length;
      final pureDeletion = delta < 0 && prefix + suffix >= after.length;

      int position(OxRecallSpan span, String fragment) {
        if (preserved >= 0) return preserved + span.start;
        if (span.end <= prefixEnd) return span.start;
        if (span.start >= suffixStart) return span.start + delta;
        // 只在这次替换的正文里核对原位片段。重复文本无法确定归属。
        return _uniqueIndex(before, fragment) == span.start
            ? _uniqueIndex(after, fragment)
            : -1;
      }

      for (final span in spans) {
        final fragment = before.substring(span.start, span.end);
        final candidate = position(span, fragment);
        if (candidate >= 0 &&
            _sameEdge(before, span.start - 1, after, candidate - 1) &&
            _sameEdge(before, span.end, after, candidate + fragment.length)) {
          retained.add(_at(span, candidate));
        } else if (!pureDeletion ||
            math.max(after.length - suffix, span.end + delta) >
                math.min(prefix, span.start) ||
            after.contains(fragment)) {
          uncertain.add(span.record);
        }
      }
    }
    _messages[updated] = (text: after, spans: retained, uncertain: uncertain);
  }

  OxCoreMemoryReceipt receipt(
    String owner,
    List<Map<String, dynamic>> originalMessages,
    List<Map<String, dynamic>> outgoing,
  ) {
    final confirmed = <OxMemoryRecord, bool>{};
    final uncertain = <OxMemoryRecord>{};
    final original = Set<Map<String, dynamic>>.identity()
      ..addAll(originalMessages);
    var opaqueRewrite = false;
    for (final message in outgoing) {
      final observed = _messages[message];
      if (observed == null) {
        opaqueRewrite |= !original.contains(message);
        continue;
      }
      uncertain.addAll(observed.uncertain);
      if (message['content'] != observed.text) {
        uncertain.addAll(observed.spans.map((span) => span.record));
        continue;
      }
      for (final span in observed.spans) {
        confirmed.update(
          span.record,
          (excerpt) => excerpt && span.excerpt,
          ifAbsent: () => span.excerpt,
        );
      }
    }
    if (opaqueRewrite) {
      uncertain.addAll(
        records.where((record) => !confirmed.containsKey(record)),
      );
    }
    return OxCoreMemoryReceipt(owner, [
      for (final record in records)
        if (confirmed[record] case final bool excerpt)
          OxCoreMemorySource(
            record.id,
            record.version,
            OxCoreMemorySource.fingerprint(record.content),
            layer: record.layer,
            excerpt: excerpt,
          ),
    ], uncertain: uncertain.any((record) => confirmed[record] != false));
  }

  static OxRecallSpan _at(OxRecallSpan span, int start) => (
    record: span.record,
    start: start,
    end: start + span.end - span.start,
    excerpt: span.excerpt,
  );

  static int _uniqueIndex(String text, String fragment) {
    final start = text.indexOf(fragment);
    return start == text.lastIndexOf(fragment) ? start : -1;
  }

  static bool _sameEdge(String a, int i, String b, int j) {
    final left = i < 0 || i == a.length ? '' : a[i];
    final right = j < 0 || j == b.length ? '' : b[j];
    return left == right || (!_word.hasMatch(left) && !_word.hasMatch(right));
  }

  static (int, int) _commonEdges(String before, String after) {
    final length = math.min(before.length, after.length);
    var prefix = 0;
    while (prefix < length &&
        before.codeUnitAt(prefix) == after.codeUnitAt(prefix)) {
      prefix++;
    }
    var suffix = 0;
    while (suffix < length &&
        before.codeUnitAt(before.length - suffix - 1) ==
            after.codeUnitAt(after.length - suffix - 1)) {
      suffix++;
    }
    return (prefix, suffix);
  }

  static String _text(Object? content) => switch (content) {
    String text => text,
    List parts =>
      parts
          .whereType<Map>()
          .where((part) => part['type'] == 'text')
          .map((part) => part['text'])
          .whereType<String>()
          .join('\n'),
    _ => '',
  };
}
