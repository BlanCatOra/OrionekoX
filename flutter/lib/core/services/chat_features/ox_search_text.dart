import 'dart:math' as math;

/// 在原文匹配并返回 UTF-16 偏移，供 Flutter 文本选区和高亮共同使用。
abstract final class OxSearchText {
  // 沿用原生搜索对 I、i 与 İ 的等价处理，位置仍取自原文。
  static final _dottedI = RegExp('[iIİ]');
  static RegExp literal(String query) => RegExp(
    RegExp.escape(query).replaceAll(_dottedI, '[iİ]'),
    caseSensitive: false,
    unicode: true,
  );

  static ({int start, int end}) window(
    String text,
    int start,
    int end, {
    int before = 30,
    int after = 50,
    int maxMatch = 160,
  }) {
    int boundary(int i) {
      if (i > 0 && i < text.length) {
        final code = text.codeUnitAt(i);
        if (code >= 0xdc00 && code <= 0xdfff) return i - 1;
      }
      return i;
    }

    var left = boundary(math.max(0, start - before));
    final leading = text.substring(left, start);
    left += math.max(leading.lastIndexOf('\r'), leading.lastIndexOf('\n')) + 1;
    final shownEnd = math.min(start + maxMatch, end);
    var right = boundary(math.min(text.length, shownEnd + after));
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
