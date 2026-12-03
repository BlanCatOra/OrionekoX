import 'dart:convert';
import 'dart:math';

import 'package:orionekox/core/services/chat_features/ox_protected_reply.dart';

enum OxReplyMode {
  off('关闭'),
  short('按句切分'),
  longform('按行切分'),
  auto('自动');

  const OxReplyMode(this.label);
  final String label;

  static OxReplyMode fromName(Object? name) =>
      values.where((mode) => mode.name == name).firstOrNull ?? off;
}

class OxReplySegment {
  const OxReplySegment(this.text, this.availableAt);

  final String text;
  final int availableAt;

  Map<String, Object> toJson() => {'text': text, 'availableAt': availableAt};

  static List<OxReplySegment> read(Object? raw) {
    if (raw is! List || raw.length < 2) return const [];
    final result = <OxReplySegment>[];
    for (final row in raw) {
      if (row case {'text': final String text, 'availableAt': final int time}
          when text.isNotEmpty &&
              time >= 0 &&
              (result.isEmpty || time >= result.last.availableAt)) {
        result.add(OxReplySegment(text, time));
      } else {
        return const [];
      }
    }
    return result;
  }
}

/// 一次发送使用的宿主规则。Markdown 注释始终留在文件里。
class OxReplyRules {
  const OxReplyRules._(
    this.mode,
    this.preserve,
    this.typing,
    this.charMs,
    this.minMs,
    this.maxMs,
    this.limit,
    this._delivery, [
    this._pace = 1.0,
  ]);

  static const legacy = OxReplyRules._(
    'inherit',
    false,
    false,
    40,
    250,
    3000,
    0,
    null,
  );
  static final defaults = parse(template);
  static const maxBytes = 32768;
  static const template = '''# 宿主切句规则

mode 可选 inherit（跟随全局）、off、short、longform 或 auto。
punctuation 选择 preserve 保留标点，或 legacy 沿用短句标点规则。
delivery 选择 stream 边生成边显示，或 complete 生成完再显示。
timing 选择 typing 按本段字数计时，或 calibrated 根据语气和句长调整间隔。
第一段立即显示，超过 max_segments 的段落合并到最后一段。

```ox-waifu
{
  "version": 1,
  "mode": "inherit",
  "punctuation": "preserve",
  "delivery": "stream",
  "timing": "calibrated",
  "typing_ms_per_char": 40,
  "min_delay_ms": 120,
  "max_delay_ms": 1100,
  "max_segments": 64
}
```
''';

  final String mode;
  final bool preserve;
  final bool typing;
  final String? _delivery;
  final double _pace;

  /// Only the current answer uses this pace. Fixed typing speed and the
  /// configured boundaries remain authoritative.
  OxReplyRules withPace(String pace) {
    if (typing || mode == 'off' || (pace != 'brisk' && pace != 'gentle')) return this;
    return OxReplyRules._(mode, preserve, typing, charMs, minMs, maxMs,
        limit, _delivery, pace == 'brisk' ? 0.65 : 1.5);
  }

  bool get live => _delivery == 'stream';
  final int charMs, minMs, maxMs, limit;

  static Never _invalid(String message) =>
      throw FormatException('waifu.md：$message');

  static Never _invalidAt(String markdown, int offset, String message) {
    final prefix = markdown.substring(0, offset);
    final line = '\n'.allMatches(prefix).length + 1;
    final column =
        prefix.substring(prefix.lastIndexOf('\n') + 1).runes.length + 1;
    throw FormatException(
      'waifu.md 第 $line 行，第 $column 列：$message',
      null,
      offset,
    );
  }

  static final _opening = RegExp(
    r'^ {0,3}(`{3,}|~{3,})[ \t]*ox-waifu[ \t]*\r?$',
    multiLine: true,
  );
  static final _jsonKey = RegExp(r'"(?:\\.|[^"\\])*"\s*:');

  static String updateDocument(String markdown, Map<String, Object> changes) {
    final rules = parse(markdown);
    final fields = {...rules.toJson(), ...changes};
    _fromFields(fields);
    final body = _bodyRange(markdown);
    final crlf = body.start > 0 && markdown.codeUnitAt(body.start - 1) == 13;
    final newline = crlf ? '\r\n' : '\n';
    final json = const JsonEncoder.withIndent('  ').convert(fields);
    return markdown.replaceRange(
      crlf ? body.start - 1 : body.start,
      body.end,
      '$newline${json.replaceAll('\n', newline)}$newline',
    );
  }

  static ({int start, int end}) _bodyRange(String markdown) {
    final matches = _opening.allMatches(markdown).iterator;
    if (!matches.moveNext()) _invalidAt(markdown, 0, '需要一个 ox-waifu 配置围栏');
    final first = matches.current;
    if (matches.moveNext()) {
      _invalidAt(markdown, matches.current.start, '只能有一个 ox-waifu 配置围栏');
    }
    final marker = first[1]!;
    final end = RegExp(
      '^ {0,3}${marker[0]}{${marker.length},}[ \\t]*\\r?\$',
      multiLine: true,
    ).allMatches(markdown, first.end).firstOrNull;
    if (end == null) _invalidAt(markdown, first.start, 'ox-waifu 围栏尚未闭合');
    return (start: first.end, end: end.start);
  }

  static OxReplyRules parse(String markdown) {
    if (markdown.length > maxBytes || utf8.encode(markdown).length > maxBytes) {
      _invalid('文件不能超过 32 KB');
    }
    if (markdown.runes.any((c) => c >= 0xd800 && c <= 0xdfff)) {
      _invalid('包含不完整的 Unicode 字符');
    }
    final range = _bodyRange(markdown);
    final body = markdown.substring(range.start, range.end);
    dynamic decoded;
    try {
      decoded = jsonDecode(body);
    } on FormatException catch (error) {
      _invalidAt(
        markdown,
        range.start + (error.offset ?? 0),
        '围栏内容需要是有效的 JSON 对象',
      );
    }
    final start = range.start + body.indexOf(RegExp(r'\S'));
    if (decoded is! Map<String, dynamic>) {
      _invalidAt(markdown, start, '围栏内容需要是 JSON 对象');
    }
    // JSON 解码器保留同名键的最后一个值。按 JSON 字符串边界复核原文中的键。
    final offsets = <String, int>{};
    for (final token in RegExp(r'"(?:\\.|[^"\\])*"').allMatches(body)) {
      if (_jsonKey.matchAsPrefix(body, token.start) == null) continue;
      final key = jsonDecode(token[0]!) as String;
      final offset = range.start + token.start;
      if (offsets.containsKey(key)) _invalidAt(markdown, offset, '字段重复：$key');
      offsets[key] = offset;
    }
    return _fromFields(
      decoded,
      (key, message) => _invalidAt(markdown, offsets[key] ?? start, message),
    );
  }

  factory OxReplyRules.fromFields(Map<String, Object> fields) =>
      _fromFields(fields);

  static OxReplyRules _fromFields(
    Map<String, dynamic> fields, [
    Never Function(String key, String message)? locate,
  ]) {
    Never invalid(String key, String message) {
      if (locate != null) locate(key, message);
      _invalid(message);
    }

    const names = {
      'version',
      'delivery',
      'mode',
      'punctuation',
      'timing',
      'typing_ms_per_char',
      'min_delay_ms',
      'max_delay_ms',
      'max_segments',
    };
    for (final key in fields.keys) {
      if (!names.contains(key)) invalid(key, '未知字段：$key');
    }
    String choice(String key, List<String> choices) {
      if (!fields.containsKey(key)) return choices.first;
      final value = fields[key];
      if (value is! String || !choices.contains(value)) {
        invalid(key, '$key 可选 ${choices.join(' / ')}');
      }
      return value;
    }

    int integer(String key, int fallback, int min, int max) {
      final value = fields.containsKey(key) ? fields[key] : fallback;
      if (value is! int || value < min || value > max) {
        invalid(key, '$key 需为 $min–$max 的整数');
      }
      return value;
    }

    if (!fields.containsKey('version')) invalid('version', '缺少必填字段 version');
    integer('version', -1, 1, 1);
    final min = integer('min_delay_ms', 250, 0, 30000);
    final max = integer('max_delay_ms', 3000, 0, 30000);
    if (min > max) {
      invalid(
        fields.containsKey('min_delay_ms') ? 'min_delay_ms' : 'max_delay_ms',
        'min_delay_ms 不能大于 max_delay_ms',
      );
    }
    return OxReplyRules._(
      choice('mode', ['inherit', ...OxReplyMode.values.map((v) => v.name)]),
      choice('punctuation', ['preserve', 'legacy']) == 'preserve',
      choice('timing', ['typing', 'calibrated']) == 'typing',
      integer('typing_ms_per_char', 40, 0, 200),
      min,
      max,
      integer('max_segments', 64, 1, 128),
      fields.containsKey('delivery')
          ? choice('delivery', ['complete', 'stream'])
          : null,
    );
  }

  OxReplyRules resolve(OxReplyMode global) => mode == 'inherit'
      ? OxReplyRules._(
          global.name,
          preserve,
          typing,
          charMs,
          minMs,
          maxMs,
          limit,
          _delivery,
        )
      : this;

  Map<String, Object> toJson() => {
    'version': 1,
    if (_delivery != null) 'delivery': _delivery,
    'mode': mode,
    'punctuation': preserve ? 'preserve' : 'legacy',
    'timing': typing ? 'typing' : 'calibrated',
    'typing_ms_per_char': charMs,
    'min_delay_ms': minMs,
    'max_delay_ms': maxMs,
    if (limit > 0) 'max_segments': limit,
  };

  static OxReplyRules? readSnapshot(Object? raw) {
    if (raw is! Map<String, dynamic>) return null;
    try {
      if (!raw.containsKey('max_segments')) {
        return legacy.resolve(OxReplyMode.fromName(raw['mode']));
      }
      return _fromFields(raw);
    } on FormatException {
      return null;
    }
  }

  // Only preview plain prose. Wait for the complete syntax of code, tables,
  // links and structured output before splitting those portions.
  static final _line = RegExp(r'[\r\n]');
  static final _stop = RegExp(r'[。！？!?…\r\n]|\.\s');
  static final _markup = RegExp(
    r'[`~*_\[\]{}<>|$\\]|https?://|^([ \t]*([-+#]|\d+[.)])\s|    |\t)',
    caseSensitive: false,
    multiLine: true,
  );

  List<OxReplySegment> streaming(
    String body,
    String delta,
    int now,
    List<OxReplySegment> previous,
  ) {
    if (!live ||
        limit <= 1 ||
        body.length > 8192 ||
        previous.length >= limit - 1 ||
        (!_stop.hasMatch(delta) && !delta.startsWith(' '))) {
      return previous;
    }
    final plainEnd = _markup.firstMatch(body)?.start ?? body.length;
    final plain = body.substring(0, plainEnd);
    final boundary = mode == 'longform' ? _line : _stop;
    final stop = boundary.allMatches(plain).lastOrNull;
    if (stop == null ||
        stop.end <= body.length - delta.length ||
        _systemMarker.hasMatch(plain.trimLeft())) {
      return previous;
    }
    // The last slot is reserved for the rest of the response.
    return _schedule(
      plain.substring(0, stop.end),
      now,
      partial: true,
      previous: previous,
    );
  }

  List<OxReplySegment> schedule(
    String body,
    int now, {
    Random? random,
    List<OxReplySegment> previous = const [],
  }) => _schedule(body, now, random: random, previous: previous);

  List<OxReplySegment> _schedule(
    String body,
    int now, {
    Random? random,
    bool partial = false,
    required List<OxReplySegment> previous,
  }) {
    if (mode == 'off' || mode == 'inherit' || body.trim().isEmpty) {
      return const [];
    }
    final trimmed = body.trimLeft();
    if (trimmed.startsWith('{') || trimmed.startsWith('[')) {
      try {
        final value = jsonDecode(trimmed);
        if (value is Map || value is List) return const [];
      } on FormatException {
        // 普通 Markdown 链接和未构成 JSON 的段落按正文处理。
      }
    }
    if (!preserve && _systemMarker.hasMatch(body.trim())) return const [];
    final conversational = _delivery != null;
    final short =
        mode == 'short' ||
        (conversational && mode == 'auto') ||
        (mode == 'auto' &&
            body.length <= 120 &&
            '\n'.allMatches(body).length < 2 &&
            (body.length <= 60 || RegExp('[。！？]').allMatches(body).length < 3));
    final split = splitProtectedReply(
      body,
      short: short,
      preserve: preserve,
      conversational: conversational,
      splitClauses: mode != 'auto',
    );
    var parts = split.parts;
    final rng = random ?? Random();
    if (!conversational &&
        !preserve &&
        short &&
        !split.hasBlocks &&
        !(body.length > 25 && RegExp(r'[\s，,]').hasMatch(body))) {
      final sample = rng.nextDouble();
      const cumulative = [.544, .767, .863, .904, .922, .932];
      final index = cumulative.indexWhere((p) => sample <= p);
      final wanted = index < 0 ? 1 : index + 1;
      if (parts.length > wanted) {
        final per = (parts.length / wanted).ceil();
        parts = [
          for (var i = 0; i < parts.length; i += per)
            parts.sublist(i, min(i + per, parts.length)).join(' '),
        ];
      }
    }
    if (partial && parts.length >= limit) {
      parts = parts.sublist(0, limit - 1);
    } else if (limit > 0 && parts.length > limit) {
      parts = [
        ...parts.take(limit - 1),
        parts.skip(limit - 1).join(preserve ? '' : '\n'),
      ];
    }
    if (!partial && parts.length < 2) return const [];
    final result = <OxReplySegment>[];
    var matching = true;
    for (var i = 0; i < parts.length; i++) {
      final part = parts[i];
      if (matching &&
          i < previous.length &&
          part.trimRight().startsWith(previous[i].text.trimRight())) {
        result.add(OxReplySegment(part, previous[i].availableAt));
        continue;
      }
      matching = false;
      final gap = i == 0
          ? 0
          : typing
          ? (part.runes.length * charMs).clamp(minMs, maxMs)
          : _gap(parts[i - 1], part, rng);
      final due = i == 0 ? now : max(now, result.last.availableAt + gap);
      result.add(OxReplySegment(part, due));
    }
    return result;
  }

  int _gap(String previous, String next, Random rng) {
    final sample = _calibratedGap(previous.runes.length, next, rng) * _pace;
    // Map the long tail into the configured range without bunching
    // ordinary pauses at the maximum.
    final brief = next.trim().runes.length <= 4 && !_strong.hasMatch(next);
    final weight = sample / (sample + (brief ? 22000 : 14000));
    return minMs + ((maxMs - minMs) * weight).round();
  }

  static final _systemMarker = RegExp(
    r'^[⚠❌❗]|InvalidToolInputError|CONTEXT_WINDOW_EXCEEDED|tool call failed|Model call failed|quota exceeded|rate limit|API key|401 Unauthorized|403 Forbidden|500 Internal',
  );
  static final _strong = RegExp('抱歉|对不起|保证|承诺|郑重|务必|强烈建议');
  static final _hesitate = RegExp(
    '不好意思|打扰|麻烦你|可能不太|也许不|恐怕|担心|不确定|需要确认|再想想|考虑一下|不太确定|一定会|绝不会|正式|明确|确定|重要|关键|必须',
  );
  static int _calibratedGap(int previous, String next, Random rng) {
    final (low, median, high) = switch (previous) {
      <= 4 => (3, 6, 21),
      <= 10 => (3, 7, 24),
      <= 20 => (4, 8, 24),
      <= 40 => (4, 8, 23),
      _ => (4, 10, 40),
    };
    final r = rng.nextDouble();
    final seconds = r < .2
        ? low * r / .2
        : r < .8
        ? low + (median - low) * (r - .2) / .6 * 2
        : median + (high - median) * (r - .8) / .2;
    final multiplier = _strong.hasMatch(next)
        ? 1.85
        : !_hesitate.hasMatch(next)
        ? 1.0
        : next.length >= 8
        ? 1.85
        : 1.3;
    return (seconds.round() * 1000 * multiplier).round();
  }
}
