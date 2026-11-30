part of 'ox_editorial_markdown.dart';

class _MarkdownLines {
  _MarkdownLines(this.source) {
    _indexFrom(0);
  }

  String source;
  final _starts = <int>[0];
  ({int opening, int next})? _openFence;

  /// 增补同一段文本的行位置，调用方已确认旧文本是新文本的前缀。
  void append(String next) {
    final start = source.length;
    source = next;
    _indexFrom(start);
  }

  void _indexFrom(int start) {
    var offset = source.indexOf('\n', start);
    while (offset >= 0) {
      _starts.add(offset + 1);
      offset = source.indexOf('\n', offset + 1);
    }
  }
  int get length => _starts.length;
  int startOf(int index) => _starts[index];
  int _end(int index) {
    if (index + 1 == length) return source.length;
    final lf = _starts[index + 1] - 1;
    return lf > _starts[index] && source.codeUnitAt(lf - 1) == 13 ? lf - 1 : lf;
  }

  String operator [](int index) =>
      source.substring(_starts[index], _end(index));

  String blockText(int start, int nextLine) =>
      source.substring(_starts[start], _end(nextLine - 1));

  OxMarkdownPlanAskBlock? planAskAt(int index) =>
      OxMarkdownPlanAskBlock.at(index, length, (i) => this[i]);

  String planBody(int index, OxMarkdownPlanBlock plan) => source.substring(
    _starts[index] + plan.bodyStart,
    _starts[plan.nextLine - 1] + plan.bodyEnd!,
  );

  bool closes(OxMarkdownFence fence, int index) {
    final start = _starts[index], end = _end(index);
    for (var p = start; p < end && p <= start + 3; p++) {
      final c = source.codeUnitAt(p);
      if (c == 96 || c == 126) return fence.closes(this[index]);
      if (c != 32) break;
    }
    return false;
  }

  _MdCodeBlock? fenceAt(int index, int ordinal, {String? openingLine}) {
    final fence = OxMarkdownFence.open(openingLine ?? this[index]);
    if (fence == null) return null;
    final first = index + 1;
    final previous = _openFence;
    var stop = previous?.opening == index ? previous!.next : first;
    while (stop < length && !closes(fence, stop)) {
      stop++;
    }
    final closed = stop < length;
    if (!closed) {
      // 最后一行还可能继续增长，下一次从该行重新核对结束标记。
      _openFence = (opening: index, next: length > first ? length - 1 : first);
    } else if (previous?.opening == index) {
      _openFence = null;
    }
    final start = first < length ? _starts[first] : source.length;
    final end = stop > first ? _end(stop - 1) : start;
    final lines = stop > first ? stop - first : 1;
    return _MdCodeBlock(
      fence.info,
      source,
      start,
      end,
      lines,
      lines > _MdCodeBlock.previewLines
          ? _end(first + _MdCodeBlock.previewLines - 1)
          : end,
      ordinal: ordinal,
      closed: closed,
      nextLine: closed ? stop + 1 : stop,
    );
  }
}

class _MdCodeBlock extends _MdBlock {
  const _MdCodeBlock(
    this.language,
    this.source,
    this.start,
    this.end,
    this.lineCount,
    this.lineLimit, {
    required this.ordinal,
    required this.closed,
    required this.nextLine,
  });
  static const previewLines = 12, previewUnits = 1600;
  static final _markdownInfo = RegExp(
    r'^(?:md|markdown)(?:\s|$)',
    caseSensitive: false,
  );
  static final _htmlInfo = RegExp(r'^html?(?:\s|$)', caseSensitive: false);
  final String language, source;
  final int start, end, lineCount, lineLimit;
  final int ordinal, nextLine;
  final bool closed;
  bool get isMarkdown => _markdownInfo.hasMatch(language);
  bool get isHtml => _htmlInfo.hasMatch(language);
  String get code => source.substring(start, end);

  _MdCodeBlock retainBody() => _MdCodeBlock(
    language,
    code,
    0,
    end - start,
    lineCount,
    lineLimit - start,
    ordinal: ordinal,
    closed: closed,
    nextLine: nextLine,
  );

  bool get hasMore => lineCount > previewLines || end - start > previewUnits;
  String get preview {
    var cut = start + previewUnits;
    if (lineLimit <= cut) return source.substring(start, lineLimit);
    // 多取一个完整码点，去掉末尾仍可能延伸的字素，保留组合字符与 emoji。
    if ((source.codeUnitAt(cut) & 0xfc00) == 0xdc00) cut--;
    final next =
        (source.codeUnitAt(cut) & 0xfc00) == 0xd800 && cut + 1 < lineLimit
        ? 2
        : 1;
    return source
        .substring(start, cut + next)
        .characters
        .skipLast(1)
        .toString();
  }

  @override
  double get topSpacing => 11.0;
}

class _FenceHighlight extends StatefulWidget {
  const _FenceHighlight({
    required this.code,
    required this.language,
    required this.style,
    required this.palette,
    required this.caretColor,
  });
  final String code, language;
  final TextStyle style;
  final OxSyntaxPalette palette;
  final Color? caretColor;
  @override
  State<_FenceHighlight> createState() => _FenceHighlightState();
}

class _FenceHighlightState extends State<_FenceHighlight> {
  TextSpan? _span;
  @override
  void didUpdateWidget(_FenceHighlight oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.code != oldWidget.code ||
        widget.language != oldWidget.language ||
        widget.style != oldWidget.style ||
        widget.palette != oldWidget.palette) {
      _span = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final span = _span ??= OxSyntaxHighlighter.highlight(
      widget.code,
      language: widget.language,
      baseStyle: widget.style,
      palette: widget.palette,
    );
    return Text.rich(
      widget.caretColor == null
          ? span
          : TextSpan(
              style: span.style,
              children: [
                ...?span.children,
                WidgetSpan(
                  alignment: PlaceholderAlignment.middle,
                  child: OxStreamingCaret(
                    color: widget.caretColor!,
                    height: 13,
                  ),
                ),
              ],
            ),
    );
  }
}
