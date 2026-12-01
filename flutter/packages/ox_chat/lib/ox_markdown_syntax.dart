/// Markdown 围栏只有遇到相同字符、长度足够的独占行才会闭合。
class OxMarkdownFence {
  OxMarkdownFence._(this._marker, this.info);

  static final _open = RegExp(r'^ {0,3}(`{3,}|~{3,})(.*)$');
  static final _close = RegExp(r'^ {0,3}(`{3,}|~{3,})[ \t]*$');
  final String _marker;
  final String info;

  static OxMarkdownFence? open(String line) {
    final found = _open.firstMatch(line);
    if (found == null) return null;
    final marker = found[1]!;
    final info = found[2]!;
    if (marker.startsWith('`') && info.contains('`')) return null;
    return OxMarkdownFence._(marker, info.trim());
  }

  bool closes(String line) =>
      _close.firstMatch(line)?[1]?.startsWith(_marker) ?? false;
}

/// Operit 的计划标签包裹一段 Markdown。位置以原文的行和列为准。
class OxMarkdownPlanBlock {
  const OxMarkdownPlanBlock._(this.bodyStart, this.bodyEnd, this.nextLine);

  static final _opening = RegExp(
    r'^ {0,3}<plantodo[ \t]*>',
    caseSensitive: false,
  );
  static final _markup = RegExp(
    r'\\.|`+|<!--|<!\[CDATA\[|<(/?)([A-Za-z][\w:.-]*)(?:[ \t][^<>]*)?/?>',
  );
  static const _closing = '</plantodo>';

  final int bodyStart;
  final int? bodyEnd;
  final int nextLine;
  bool get complete => bodyEnd != null;

  static OxMarkdownPlanBlock? at(
    int start,
    int lineCount,
    String Function(int) lineAt,
  ) {
    final openingLine = lineAt(start);
    final opening = _opening.firstMatch(openingLine);
    if (opening == null) return null;
    final bodyStart = opening.end;
    var depth = 1;
    var hasBody = false;
    var invalid =
        OxMarkdownFence.open(openingLine.substring(bodyStart)) != null;
    OxMarkdownFence? fence;
    for (var i = start; i < lineCount; i++) {
      final line = i == start ? openingLine : lineAt(i);
      final from = i == start ? bodyStart : 0;
      if (fence != null) {
        if (fence.closes(line)) fence = null;
        continue;
      }
      fence = OxMarkdownFence.open(line);
      if (fence != null) {
        hasBody = true;
        continue;
      }
      if (line.contains('<', from)) {
        final inline = OxMarkdownInlineSyntax(line);
        var codeEnd = from;
        for (final token in _markup.allMatches(line, from)) {
          if (token.start < codeEnd) continue;
          final mark = token[0]!;
          if (mark.startsWith(r'\')) continue;
          if (mark.startsWith('`')) {
            codeEnd = inline.codeEnd(token.start);
            continue;
          }
          if (token[2]?.toLowerCase() == 'plantodo') {
            if (token[1] == '/') {
              depth--;
              if (depth == 0) {
                final complete =
                    !invalid &&
                    mark.toLowerCase() == _closing &&
                    line.substring(token.end).trim().isEmpty &&
                    (hasBody ||
                        line.substring(from, token.start).trim().isNotEmpty);
                return OxMarkdownPlanBlock._(
                  bodyStart,
                  complete ? token.start : null,
                  i + 1,
                );
              }
            } else if (!mark.endsWith('/>')) {
              depth++;
            }
          }
          invalid = true;
        }
      }
      hasBody = hasBody || line.substring(from).trim().isNotEmpty;
    }
    return OxMarkdownPlanBlock._(bodyStart, null, lineCount);
  }
}

/// 计划问答从独立行起读。未闭合及损坏的块也作为一段原文保留。
class OxMarkdownPlanAskBlock {
  const OxMarkdownPlanAskBlock._(this.nextLine, {this.closed = false});

  static final _opening = RegExp(
    r'^ {0,3}<planask(?=[ \t/>]|$)[^<>]*>?',
    caseSensitive: false,
  );
  static final _tag = RegExp(
    r'<(/?)planask(?=[ \t/>])[^<>]*>',
    caseSensitive: false,
  );

  final int nextLine;
  final bool closed;

  static bool starts(String line) => _opening.hasMatch(line);

  static OxMarkdownPlanAskBlock? at(
    int start,
    int lineCount,
    String Function(int) lineAt,
  ) {
    final opening = _opening.firstMatch(lineAt(start));
    if (opening == null) return null;
    if (opening[0]!.endsWith('/>')) return OxMarkdownPlanAskBlock._(start + 1);
    var depth = 1;
    for (var i = start; i < lineCount; i++) {
      for (final tag in _tag.allMatches(lineAt(i), i == start ? opening.end : 0)) {
        if (tag[1] == '/') {
          if (--depth == 0) {
            return OxMarkdownPlanAskBlock._(i + 1, closed: true);
          }
        } else if (!tag[0]!.endsWith('/>')) {
          depth++;
        }
      }
    }
    return OxMarkdownPlanAskBlock._(lineCount);
  }
}

/// 渲染与切句都从相同的原文位置识别行内标记。返回值是闭合标记之后的位置。
class OxMarkdownInlineSyntax {
  OxMarkdownInlineSyntax(this.text);

  final String text;
  final _labels = <int, int>{}, _destinations = <int, int>{};
  static final _space = RegExp(r'\s');
  static final _emphasis = RegExp(
    r'\*\*[^*\r\n]+\*\*|~~[^~\r\n]+~~|(?<!\*)\*[^*\r\n]+\*(?!\*)',
  );

  int emphasisEnd(int at) => _emphasis.matchAsPrefix(text, at)?.end ?? -1;
  int labelEnd(int at) => _pair(at, '[', ']', _labels);
  int destinationEnd(int at) => _pair(at, '(', ')', _destinations);

  static final _angleTarget = RegExp(r'^<((?:\\.|[^<>\\\r\n])*)>(?:\s|$)');
  static final _bareTarget = RegExp(r'^(?:\\.|[^\s\\])+');
  static final _escapedPunctuation = RegExp(r'\\([!-/:-@\[-`{-~])');
  static final _webUrl = RegExp(
    r'''https?://[^\s<>"`\\，。！？；、」』）》】]+''',
    caseSensitive: false,
  );

  int webUrlEnd(int start) {
    final match = _webUrl.matchAsPrefix(text, start);
    if (match == null) return -1;
    var end = match.end;
    while (end > start && '.,;:!?'.contains(text[end - 1])) {
      end--;
    }
    for (final (open, close) in [('(', ')'), ('[', ']'), ('{', '}')]) {
      if (end == start || text[end - 1] != close) continue;
      final value = text.substring(start, end);
      var surplus = close.allMatches(value).length - open.allMatches(value).length;
      while (surplus > 0 && text[end - 1] == close) {
        end--;
        surplus--;
      }
    }
    return end;
  }

  String linkTarget(int open, int end) {
    final value = text.substring(open + 1, end - 1).trim();
    final target =
        _angleTarget.firstMatch(value)?[1] ??
        _bareTarget.firstMatch(value)?[0] ??
        '';
    return target.replaceAllMapped(_escapedPunctuation, (m) => m[1]!);
  }

  int codeEnd(int start) {
    var next = start;
    while (next < text.length && text[next] == '`') {
      next++;
    }
    final length = next - start;
    while (next < text.length) {
      final i = text.indexOf('`', next);
      if (i < 0) break;
      next = i + 1;
      while (next < text.length && text[next] == '`') {
        next++;
      }
      if (next - i == length) return next;
    }
    return -1;
  }

  int _pair(int start, String open, String close, Map<int, int> cache) {
    final known = cache[start];
    if (known != null) return known;
    final stack = <int>[];
    var quote = '';
    for (var i = start; i < text.length; i++) {
      final c = text[i];
      if (c == r'\') {
        i++;
        continue;
      }
      if (quote.isNotEmpty) {
        if (c == quote) quote = '';
        continue;
      }
      if (open == '(' &&
          (c == '"' || c == "'") &&
          i > start &&
          _space.hasMatch(text[i - 1])) {
        quote = c;
        continue;
      }
      if (open == '[' && c == '`') {
        final end = codeEnd(i);
        if (end > i) {
          i = end - 1;
          continue;
        }
      }
      if (c == open) stack.add(i);
      if (c == close && stack.isNotEmpty) {
        cache[stack.removeLast()] = i + 1;
        if (stack.isEmpty) return i + 1;
      }
    }
    for (final i in stack) {
      cache[i] = -1;
    }
    return -1;
  }
}
