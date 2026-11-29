part of 'ox_editorial_markdown.dart';

/// 将 HTML 正文排版为 Flutter 文本和分隔线。
class OxStaticHtmlPreview extends StatelessWidget {
  const OxStaticHtmlPreview({
    super.key,
    required this.source,
    required this.theme,
    required this.fallback,
  });

  static const maxSourceUnits = 32 * 1024;

  final String source;
  final OxEditorialMarkdownTheme theme;
  final Widget fallback;

  @override
  Widget build(BuildContext context) {
    if (source.length > maxSourceUnits) return fallback;
    final body = _parseHtmlBody(source);
    if (body == null) return fallback;
    return _HtmlPreview(theme, compact: false).build(body) ?? fallback;
  }
}

html_dom.Element? _parseHtmlBody(String source) {
  try {
    final document = html_parser.parse(source);
    return document.documentElement?.children
        .where((element) => element.localName == 'body')
        .firstOrNull;
  } on FormatException {
    return null;
  }
}

class _HtmlFencePreview extends StatefulWidget {
  const _HtmlFencePreview({
    required this.source,
    required this.theme,
    required this.builder,
  });

  static const maxSourceUnits = 16 * 1024;

  final String source;
  final OxEditorialMarkdownTheme theme;
  final Widget Function(Widget? preview, VoidCallback? toggle) builder;

  @override
  State<_HtmlFencePreview> createState() => _HtmlFencePreviewState();
}

class _HtmlFencePreviewState extends State<_HtmlFencePreview> {
  html_dom.Element? _body;
  var _showPreview = true;

  @override
  void initState() {
    super.initState();
    _parse();
  }

  @override
  void didUpdateWidget(_HtmlFencePreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.source != oldWidget.source) _parse();
  }

  void _parse() {
    _body = _parseHtmlBody(widget.source);
  }

  @override
  Widget build(BuildContext context) {
    final body = _body;
    final preview = body == null
        ? null
        : _HtmlPreview(widget.theme).build(body);
    if (preview == null) return widget.builder(null, null);
    return widget.builder(
      _showPreview ? preview : null,
      () => setState(() => _showPreview = !_showPreview),
    );
  }
}

/// 只将 HTML 文档中的可读结构映射为 Flutter 文本与分隔线。
class _HtmlPreview {
  _HtmlPreview(this.theme, {this.compact = true})
    : _maxBlocks = compact ? 8 : 128,
      _remainingNodes = compact ? 256 : 4096,
      _remainingText = compact ? 1200 : OxStaticHtmlPreview.maxSourceUnits;

  static const _blockTags = {
    'article',
    'aside',
    'blockquote',
    'body',
    'caption',
    'dd',
    'div',
    'dl',
    'dt',
    'figcaption',
    'figure',
    'footer',
    'header',
    'h1',
    'h2',
    'h3',
    'h4',
    'h5',
    'h6',
    'li',
    'main',
    'nav',
    'ol',
    'p',
    'pre',
    'section',
    'table',
    'tbody',
    'tfoot',
    'thead',
    'tr',
    'ul',
  };
  static const _textTags = {
    'a',
    'abbr',
    'b',
    'br',
    'cite',
    'code',
    'del',
    'em',
    'hr',
    'i',
    'img',
    'kbd',
    'mark',
    'q',
    's',
    'samp',
    'small',
    'span',
    'strong',
    'sub',
    'sup',
    'td',
    'th',
    'u',
  };
  static final _htmlSpaces = RegExp(r'[ \t\n\f\r]+');
  static final _heading = RegExp(r'^h([1-6])$');
  final OxEditorialMarkdownTheme theme;
  final bool compact;
  final int _maxBlocks;
  final _blocks = <Widget>[];
  final _runs = <TextSpan>[];
  int _remainingNodes;
  int _remainingText;
  var _spacePending = false;
  var _truncated = false;

  Widget? build(html_dom.Element root) {
    _visit(root, theme.bodyStyle, 0);
    _flush();
    if (_blocks.isEmpty) return null;
    return Padding(
      padding: compact
          ? const EdgeInsets.fromLTRB(12, 10, 12, 8)
          : EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < _blocks.length; i++) ...[
            if (i > 0) const SizedBox(height: 5),
            _blocks[i],
          ],
          if (_truncated) ...[
            const SizedBox(height: 5),
            Text(
              '预览节选',
              style: theme.bodyStyle.copyWith(
                color: theme.mutedColor,
                fontSize: 12,
              ),
            ),
          ],
        ],
      ),
    );
  }

  bool get _atLimit =>
      _blocks.length >= _maxBlocks ||
      _remainingNodes <= 0 ||
      _remainingText <= 0;

  void _visit(
    html_dom.Node node,
    TextStyle style,
    int depth, {
    bool verbatim = false,
    String? itemLabel,
  }) {
    if (_atLimit || depth > 24) {
      _truncated = true;
      return;
    }
    _remainingNodes--;
    if (node is html_dom.Text) {
      _write(node.data, style, verbatim: verbatim);
      return;
    }
    if (node is! html_dom.Element ||
        node.attributes.containsKey('hidden') ||
        node.namespaceUri != 'http://www.w3.org/1999/xhtml') {
      return;
    }
    final tag = node.localName;
    final block = _blockTags.contains(tag);
    if (!block && !_textTags.contains(tag)) return;

    if (tag == 'br') {
      _write('\n', style, verbatim: true);
      return;
    }
    if (tag == 'img') {
      _write(node.attributes['alt'] ?? '', style, verbatim: false);
      return;
    }
    if (tag == 'hr') {
      _flush();
      if (!_atLimit) {
        _blocks.add(Divider(height: 1, color: theme.borderColor));
      } else {
        _truncated = true;
      }
      return;
    }
    if (block) _flush();

    final heading = int.tryParse(_heading.firstMatch(tag ?? '')?[1] ?? '');
    final textStyle = switch (tag) {
      'b' ||
      'strong' ||
      'th' ||
      'dt' => style.copyWith(fontWeight: FontWeight.w700),
      'cite' ||
      'em' ||
      'i' ||
      'blockquote' => style.copyWith(fontStyle: FontStyle.italic),
      'del' || 's' => style.copyWith(decoration: TextDecoration.lineThrough),
      'u' => style.copyWith(decoration: TextDecoration.underline),
      'code' || 'kbd' || 'pre' || 'samp' => theme.monoStyle,
      _ when heading != null => style.copyWith(
        fontSize: (style.fontSize ?? 15.5) + (heading <= 2 ? 3 : 1),
        fontWeight: FontWeight.w700,
      ),
      _ => style,
    };

    if (itemLabel != null) _write(itemLabel, textStyle, verbatim: false);
    var item = 1;
    for (final child in node.nodes) {
      if (_atLimit) {
        _truncated = true;
        break;
      }
      final childTag = child is html_dom.Element ? child.localName : null;
      if (tag == 'tr' && (childTag == 'th' || childTag == 'td') && item++ > 1) {
        _write(' · ', textStyle, verbatim: false);
      }
      _visit(
        child,
        textStyle,
        depth + 1,
        verbatim: verbatim || tag == 'pre',
        itemLabel: switch ((tag, childTag)) {
          ('ol', 'li') => '${item++}. ',
          ('ul', 'li') => '• ',
          _ => null,
        },
      );
    }
    if (block) _flush(heading: heading);
  }

  void _write(String source, TextStyle style, {required bool verbatim}) {
    if (source.isEmpty) return;
    var text = source;
    if (!verbatim) {
      final normalized = text.replaceAll(_htmlSpaces, ' ');
      final addSpace =
          _runs.isNotEmpty && (_spacePending || normalized.startsWith(' '));
      text = normalized.trim();
      _spacePending = normalized.endsWith(' ');
      if (addSpace && text.isNotEmpty) text = ' $text';
    } else {
      _spacePending = false;
    }
    if (text.isEmpty) return;
    if (text.length > _remainingText) {
      var cut = _remainingText;
      if ((text.codeUnitAt(cut) & 0xfc00) == 0xdc00) cut--;
      text = text.substring(0, cut);
      _truncated = true;
    }
    if (text.isEmpty) return;
    _remainingText -= text.length;
    _runs.add(TextSpan(text: text, style: style));
  }

  void _flush({int? heading}) {
    _spacePending = false;
    if (_runs.isEmpty) return;
    if (_blocks.length >= _maxBlocks) {
      _truncated = true;
      _runs.clear();
      return;
    }
    final body = Text.rich(
      TextSpan(children: List.of(_runs)),
      style: theme.bodyStyle,
      maxLines: compact ? 3 : null,
      overflow: compact ? TextOverflow.ellipsis : null,
    );
    _blocks.add(
      heading == null
          ? body
          : Semantics(header: true, headingLevel: heading, child: body),
    );
    _runs.clear();
  }
}
