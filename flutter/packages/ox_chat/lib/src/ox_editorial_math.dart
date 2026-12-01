part of 'ox_editorial_markdown.dart';

typedef _MdEquation = ({String tex, String source, String open, String close});

class _MdDisplayMath extends _MdBlock {
  const _MdDisplayMath(this.equation, this.nextLine);

  final _MdEquation equation;
  final int nextLine;
}

const _maxEquationUnits = 4096;
final _displayMathOpener = RegExp(r'^ {0,3}(\$\$(?!\$)|\\\[)');

({_MdDisplayMath? block, bool pending}) _readDisplayMath(
  _MarkdownLines lines,
  int start,
) {
  final opener = _displayMathOpener.firstMatch(lines[start]);
  if (opener == null) return (block: null, pending: false);
  final open = opener[1]!;
  final close = open == r'$$' ? open : r'\]';
  final bodyStart = lines.startOf(start) + opener.end;

  for (var i = start; i < lines.length; i++) {
    final line = lines[i];
    final from = i == start ? opener.end : 0;
    if ((i != start && OxMarkdownFence.open(line) != null) ||
        lines.startOf(i) + line.length - bodyStart > _maxEquationUnits) {
      return (block: null, pending: false);
    }
    for (
      var at = line.indexOf(close, from);
      at >= 0;
      at = line.indexOf(close, at + close.length)
    ) {
      if (_escapedAt(line, at)) continue;
      if (line.substring(at + close.length).trim().isNotEmpty) {
        return (block: null, pending: false);
      }
      final tex = lines.source
          .substring(bodyStart, lines.startOf(i) + at)
          .trim();
      if (tex.isEmpty) return (block: null, pending: false);
      final equation = (
        tex: tex,
        source: lines.blockText(start, i + 1).trim(),
        open: open,
        close: close,
      );
      return (block: _MdDisplayMath(equation, i + 1), pending: false);
    }
  }
  return (block: null, pending: true);
}

bool _escapedAt(String text, int offset) {
  var start = offset;
  while (start > 0 && text.codeUnitAt(start - 1) == 0x5c) {
    start--;
  }
  return (offset - start).isOdd;
}

const _mathScanner = latex.MathScanner(
  delimiters: [
    latex.MathDelimiter(r'$$', r'$$', display: true),
    latex.MathDelimiter(r'\[', r'\]', display: true),
    latex.MathDelimiter(r'\(', r'\)', display: false),
    latex.MathDelimiter(r'$', r'$', display: false),
  ],
  environments: false,
  markdown: true,
);
final _moneyBeforeProse = RegExp(
  r'^\d[\d.,]*(?:[\u3000-\u303f\u3400-\u9fff\uff01-\uff60]|'
  r'[ \t]+[A-Za-z]{2,}[ \t]+[A-Za-z]{2,})',
);

typedef _InlineEquation = ({_MdEquation equation, int end, bool display});

Map<int, _InlineEquation> _scanInlineMath(
  String text,
  Iterable<RegExpMatch> markers,
  OxMarkdownInlineSyntax syntax,
) {
  if (text.length > _maxEquationUnits * 2 ||
      text.startsWith('    ') ||
      text.startsWith('\t') ||
      !(text.contains(r'$') || text.contains(r'\(') || text.contains(r'\['))) {
    return const {};
  }

  final formulas = <int, _InlineEquation>{};
  var cursor = 0;
  void scanTo(int to) {
    var from = cursor;
    while (from < to) {
      int? retryFrom;
      for (final match
          in _mathScanner
              .scan(text.substring(from, to))
              .whereType<latex.MathSegment>()) {
        final start = from + match.span.start;
        final end = from + match.span.end;
        final tex = match.tex.trim();
        if (match.open == r'$' && _moneyBeforeProse.hasMatch(tex)) {
          // 紧接金额的正文可能与下一个公式的起始美元符号配对。
          retryFrom = start + 1;
          break;
        }
        if (tex.isEmpty || tex.length > _maxEquationUnits) continue;
        formulas[start] = (
          equation: (
            tex: tex,
            source: text.substring(start, end),
            open: match.open,
            close: match.close,
          ),
          end: end,
          display: match.display,
        );
      }
      if (retryFrom == null) break;
      from = retryFrom;
    }
  }

  // 先按 Markdown 的代码和链接边界切分，公式定界符只在同一段正文内配对。
  for (final mark in markers) {
    if (mark.start < cursor) continue;
    final token = mark[0]!;
    final int end;
    if (token.startsWith('`')) {
      end = syntax.codeEnd(mark.start);
      if (end < 0) {
        scanTo(mark.start);
        return formulas;
      }
    } else if (token == '[') {
      end = _readInlineLink(syntax, mark.start)?.end ?? -1;
    } else if (token.endsWith('://')) {
      end = syntax.webUrlEnd(mark.start);
    } else {
      continue;
    }
    if (end <= mark.start) continue;
    scanTo(mark.start);
    cursor = end;
  }
  scanTo(text.length);
  return formulas;
}

({int labelEnd, int end})? _readInlineLink(
  OxMarkdownInlineSyntax syntax,
  int start,
) {
  final labelEnd = syntax.labelEnd(start);
  if (labelEnd <= start + 2 ||
      labelEnd >= syntax.text.length ||
      syntax.text[labelEnd] != '(') {
    return null;
  }
  final end = syntax.destinationEnd(labelEnd);
  return end > labelEnd ? (labelEnd: labelEnd, end: end) : null;
}

InlineSpan _inlineEquationSpan(_InlineEquation formula, TextStyle style) =>
    WidgetSpan(
      alignment: PlaceholderAlignment.baseline,
      baseline: TextBaseline.alphabetic,
      child: Builder(
        builder: (context) {
          final equation = ClipRect(
            child: _equationWidget(
              formula.equation,
              style,
              display: formula.display,
              block: false,
            ),
          );
          // Text.rich 已经为 WidgetSpan 应用系统的字号缩放。
          final media = MediaQuery.maybeOf(context);
          return media == null
              ? equation
              : MediaQuery(
                  data: media.copyWith(textScaler: TextScaler.noScaling),
                  child: equation,
                );
        },
      ),
    );

Widget _equationWidget(
  _MdEquation equation,
  TextStyle style, {
  required bool display,
  required bool block,
}) => latex.Math.tex(
  equation.tex,
  displayMode: display,
  block: block,
  textStyle: style,
  parseOptions: latex.ParseOptions(
    displayMode: display,
    streaming: false,
    maxNesting: 64,
    maxNodes: 4096,
    maxTokens: 16000,
    maxSize: 24,
  ),
  copyFormat: latex.MathCopyFormat(
    'markdown',
    (copy) => '${equation.open}${copy.tex}${equation.close}',
  ),
  onError: (context, _) => Semantics(
    label: 'LaTeX 源码',
    child: Text(equation.source, style: style),
  ),
);
