import 'dart:isolate';
import 'dart:math' as math;

import 'package:characters/characters.dart';
import 'package:unorm_dart/unorm_dart.dart' as unorm;

part 'ox_search_canonical.dart';
part 'ox_search_normalization_data.dart';

/// 在原文匹配并返回 UTF-16 偏移，供 Flutter 文本选区和高亮共同使用。
abstract final class OxSearchText {
  // 沿用原生搜索对 I、i 与 İ 的等价处理，位置仍取自原文。
  static final _dottedI = RegExp('[iIİ]');
  static RegExp literal(String query) {
    final pattern = RegExp(
      RegExp.escape(_canonicalForm(query)).replaceAll(_dottedI, '[iİ]'),
      caseSensitive: false,
      unicode: true,
    );
    return query.isEmpty
        ? pattern
        : _CanonicalLiteral(pattern, needsLiteralCandidates(query));
  }

  /// 原字段可能采用另一种写法时，词面索引不足以排除候选。
  static bool needsLiteralCandidates(String query) =>
      _alternativeCanonicalSpelling.hasMatch(query);

  static int codePointBoundary(String text, int offset) {
    if (offset > 0 && offset < text.length) {
      final code = text.codeUnitAt(offset);
      if (code >= 0xdc00 && code <= 0xdfff) return offset - 1;
    }
    return offset;
  }

  static ({int start, int end}) window(
    String text,
    int start,
    int end, {
    int before = 30,
    int after = 50,
    int maxMatch = 160,
  }) {
    final matchStart = CharacterRange.at(text, start).stringBeforeLength;
    final leadingRange = CharacterRange.at(text, math.max(0, start - before));
    var left = math.min(
      matchStart,
      text.length - leadingRange.stringAfterLength,
    );
    final leading = text.substring(left, matchStart);
    left += math.max(leading.lastIndexOf('\r'), leading.lastIndexOf('\n')) + 1;
    final matchRange = CharacterRange.at(text, math.min(start + maxMatch, end));
    final shownEnd = text.length - matchRange.stringAfterLength;
    var right = CharacterRange.at(
      text,
      math.min(text.length, shownEnd + after),
    ).stringBeforeLength;
    var lines = 0;
    for (var i = shownEnd; i < right; i++) {
      final c = text.codeUnitAt(i);
      if (c != 10 && c != 13) continue;
      if (++lines == 4) {
        right = i;
        break;
      }
      if (c == 13 && i + 1 < right && text.codeUnitAt(i + 1) == 10) i++;
    }
    return (start: left, end: right);
  }

  static String snippet(String text, [Match? match]) {
    final part = window(
      text,
      match?.start ?? 0,
      match?.end ?? 0,
      after: match == null ? 80 : 50,
    );
    return '${part.start > 0 ? '…' : ''}${text.substring(part.start, part.end)}${part.end < text.length ? '…' : ''}';
  }
}

/// 密集命中按序号稀疏存储，间隔较远的命中直接记录位置。
class OxTextMatches {
  const OxTextMatches._(this.count, this._anchors, [this._canonical]);
  static const empty = OxTextMatches._(0, []);
  static const backgroundThreshold = 48 * 1024;
  final int count;
  final List<({int index, int start})> _anchors;
  final _CanonicalSource? _canonical;

  static OxTextMatches scan(String text, String query) {
    final pattern = OxSearchText.literal(query);
    final canonical = pattern is _CanonicalLiteral
        ? _CanonicalSource(text)
        : null;
    final matches = canonical == null
        ? pattern.allMatches(text)
        : (pattern as _CanonicalLiteral)._matches(canonical, 0);
    final anchors = <({int index, int start})>[];
    var count = 0;
    for (final match in matches) {
      if (count % 32 == 0 || match.start - anchors.last.start >= 1024) {
        anchors.add((index: count, start: match.start));
      }
      count++;
    }
    return OxTextMatches._(
      count,
      anchors,
      count != 0 && canonical?.changed == true ? canonical : null,
    );
  }

  static Future<OxTextMatches> scanLong(String text, String query) =>
      Isolate.run(() => scan(text, query));

  Match at(String text, RegExp pattern, int index) {
    var left = 0;
    var right = _anchors.length;
    while (right - left > 1) {
      final middle = (left + right) ~/ 2;
      if (_anchors[middle].index <= index) {
        left = middle;
      } else {
        right = middle;
      }
    }
    final anchor = _anchors[left];
    final source = _canonical;
    final matches =
        source != null &&
            pattern is _CanonicalLiteral &&
            source.original == text
        ? pattern._matches(source, anchor.start)
        : pattern.allMatches(text, anchor.start);
    return matches.elementAt(index - anchor.index);
  }
}
