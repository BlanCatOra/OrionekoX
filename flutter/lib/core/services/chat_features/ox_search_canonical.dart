part of 'ox_search_text.dart';

final _beyondLatin = RegExp(r'[\u0300-\uffff]');

String _canonicalForm(String text) {
  if (!_beyondLatin.hasMatch(text)) return text;
  for (var i = 0; i < text.length; i++) {
    final unit = text.codeUnitAt(i);
    // 常用文本区间均为 NFC_QC=Yes 且规范组合类为 0。
    if (unit < 0x0300 ||
        (unit >= 0x3400 && unit <= 0x9fff) ||
        (unit >= 0x3000 && unit <= 0x3029) ||
        (unit >= 0x3030 && unit <= 0x3098) ||
        (unit >= 0xff01 && unit <= 0xff60)) {
      continue;
    }
    if (_possiblyNonNfc.matchAsPrefix(text, i) != null) {
      return unorm.nfc(text);
    }
  }
  return text;
}

typedef _ChangedSpan = ({
  int sourceStart,
  int sourceEnd,
  int normalizedStart,
  int normalizedEnd,
});

/// NFC 只用于匹配。把变化区间保留为稀疏的 UTF-16 映射。
final class _CanonicalSource {
  _CanonicalSource(this.original) : value = _canonicalForm(original);

  final String original;
  final String value;
  late final bool changed = value != original;
  late final List<_ChangedSpan> _spans = _projectChanges();

  List<_ChangedSpan> _projectChanges() {
    final spans = <_ChangedSpan>[];
    final range = original.characters.iterator;
    var normalizedStart = 0;
    while (range.moveNext()) {
      final sourceStart = range.stringBeforeLength;
      var source = range.current;
      var normalized = _canonicalForm(source);
      // 字素表与规范化表的 Unicode 版本不同时，新字符可能跨越旧边界。
      while (!value.startsWith(normalized, normalizedStart) &&
          range.expandNext()) {
        source = range.current;
        normalized = _canonicalForm(source);
      }
      final normalizedEnd = normalizedStart + normalized.length;
      if (source != normalized) {
        spans.add((
          sourceStart: sourceStart,
          sourceEnd: sourceStart + source.length,
          normalizedStart: normalizedStart,
          normalizedEnd: normalizedEnd,
        ));
      }
      normalizedStart = normalizedEnd;
    }
    return spans;
  }

  _ChangedSpan? _spanAt(int offset, {required bool originalSide}) {
    var left = 0;
    var right = _spans.length;
    while (left < right) {
      final middle = (left + right) ~/ 2;
      final span = _spans[middle];
      final start = originalSide ? span.sourceStart : span.normalizedStart;
      if (start <= offset) {
        left = middle + 1;
      } else {
        right = middle;
      }
    }
    return left == 0 ? null : _spans[left - 1];
  }

  int normalizedOffset(int offset) {
    final span = _spanAt(offset, originalSide: true);
    if (span == null) return offset;
    if (offset == span.sourceStart) return span.normalizedStart;
    return span.normalizedEnd + math.max(0, offset - span.sourceEnd);
  }

  int originalOffset(int offset, {bool end = false}) {
    final span = _spanAt(offset, originalSide: false);
    if (span == null) return offset;
    if (offset == span.normalizedStart) return span.sourceStart;
    if (offset < span.normalizedEnd) {
      return end ? span.sourceEnd : span.sourceStart;
    }
    return span.sourceEnd + offset - span.normalizedEnd;
  }
}

/// 保留原有的 Pattern 接口、字面量和大小写规则。
// Preserve original offsets for callers that consume RegExp matches.
// ignore: deprecated_implement
final class _CanonicalLiteral implements RegExp {
  const _CanonicalLiteral(this._pattern, this._mayHaveAlternative);

  final RegExp _pattern;
  final bool _mayHaveAlternative;

  @override
  String get pattern => _pattern.pattern;

  @override
  bool get isCaseSensitive => _pattern.isCaseSensitive;

  @override
  bool get isMultiLine => _pattern.isMultiLine;

  @override
  bool get isDotAll => _pattern.isDotAll;

  @override
  bool get isUnicode => _pattern.isUnicode;

  @override
  bool hasMatch(String input) =>
      _firstMatch(input, originalOffsets: false) != null;

  @override
  String? stringMatch(String input) => firstMatch(input)?.group(0);

  @override
  RegExpMatch? firstMatch(String input) =>
      _firstMatch(input, originalOffsets: true);

  RegExpMatch? _firstMatch(String input, {required bool originalOffsets}) {
    if (!_mayHaveAlternative) {
      // 此查询中的字符不会由规范化产生，先保留可直接定位的原文命中。
      final literal = _pattern.firstMatch(input);
      if (literal == null) return null;
      final range = CharacterRange.at(input, literal.start, literal.end)
        ..expandBack()
        ..expandNext();
      final surrounding = range.current;
      if (_canonicalForm(surrounding) == surrounding) return literal;
    }
    final source = _CanonicalSource(input);
    final match = _pattern.firstMatch(source.value);
    return match == null || !originalOffsets ? match : _mapMatch(source, match);
  }

  @override
  RegExpMatch? matchAsPrefix(String input, [int start = 0]) {
    RangeError.checkValueInInterval(start, 0, input.length, 'start');
    final source = _CanonicalSource(input);
    final match = _pattern.matchAsPrefix(
      source.value,
      source.changed ? source.normalizedOffset(start) : start,
    );
    if (match == null) return null;
    final original = _mapMatch(source, match as RegExpMatch);
    return original.start == start ? original : null;
  }

  @override
  Iterable<RegExpMatch> allMatches(String input, [int start = 0]) {
    RangeError.checkValueInInterval(start, 0, input.length, 'start');
    return _matches(_CanonicalSource(input), start);
  }

  Iterable<RegExpMatch> _matches(_CanonicalSource source, int start) {
    if (!source.changed) return _pattern.allMatches(source.original, start);
    return _projectedMatches(source, start);
  }

  Iterable<RegExpMatch> _projectedMatches(
    _CanonicalSource source,
    int start,
  ) sync* {
    var previousEnd = start;
    for (final match in _pattern.allMatches(
      source.value,
      source.normalizedOffset(start),
    )) {
      final original = _mapMatch(source, match);
      if (original.start < previousEnd) continue;
      yield original;
      previousEnd = original.end;
    }
  }

  RegExpMatch _mapMatch(_CanonicalSource source, RegExpMatch match) {
    if (!source.changed) return match;
    return _OriginalMatch(
      input: source.original,
      pattern: this,
      start: source.originalOffset(match.start),
      end: source.originalOffset(match.end, end: true),
    );
  }
}

// Preserve original offsets for callers that consume RegExp matches.
// ignore: deprecated_implement
final class _OriginalMatch implements RegExpMatch {
  const _OriginalMatch({
    required this.input,
    required this.pattern,
    required this.start,
    required this.end,
  });

  @override
  final String input;

  @override
  final RegExp pattern;

  @override
  final int start, end;

  @override
  int get groupCount => 0;

  @override
  Iterable<String> get groupNames => const [];

  @override
  String group(int group) {
    RangeError.checkValueInInterval(group, 0, 0, 'group');
    return input.substring(start, end);
  }

  @override
  String operator [](int index) => group(index);

  @override
  List<String> groups(List<int> groupIndices) =>
      groupIndices.map(group).toList(growable: false);

  @override
  String? namedGroup(String name) => throw ArgumentError.value(name, 'name');
}
