import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/chat_features/ox_search_text.dart';
import 'package:orionekox/core/widgets/ox_text_match_navigation.dart';
import 'package:orionekox/core/widgets/ox_text_field.dart';

/// 在当前版本的原文中定位匹配。长记录按段阅读，避免一次排版整份正文。
class OxTextPassage extends StatefulWidget {
  const OxTextPassage({
    super.key,
    required this.text,
    required this.query,
    this.initialOffset = 0,
    required this.style,
    this.finding = false,
    this.scrollBody = false,
    this.footer,
    this.onSelectedText,
    this.pageSelectionBuilder,
  });
  static const pageLength = 1600;

  final String text, query;
  final int initialOffset;
  final TextStyle style;
  final bool finding, scrollBody;
  final Widget? footer;
  final ValueChanged<String?>? onSelectedText;
  final Widget Function(Widget body, int start)? pageSelectionBuilder;

  @override
  State<OxTextPassage> createState() => _OxTextPassageState();
}

class _OxTextPassageState extends State<OxTextPassage> {
  static const _length = OxTextPassage.pageLength;
  Match? _match;
  OxTextMatches _matches = OxTextMatches.empty;
  RegExp? _pattern;
  int _selected = 0;
  int _revision = 0;
  int _scrollRevision = 0;
  bool _loading = false;
  bool _scanning = false;
  bool _keepPositionOnRefresh = false;
  int _page = 0;
  int _focus = 0;

  int _boundary(int offset) =>
      OxSearchText.codePointBoundary(widget.text, offset);

  int _edge(int page) =>
      _boundary((_focus + page * _length).clamp(0, widget.text.length));

  int get _start => _edge(_page);
  int get _end => _edge(_page + 1);

  void _select(int index, {bool keepVisible = false}) {
    _selected = index;
    _match = _matches.count == 0
        ? null
        : _matches.at(widget.text, _pattern!, index);
    final match = _match;
    if (keepVisible &&
        _page == 0 &&
        match != null &&
        match.start >= _start &&
        match.end <= _end) {
      return;
    }
    final origin =
        _match?.start ??
        (widget.query.trim().isEmpty
            ? widget.initialOffset.clamp(0, widget.text.length)
            : 0);
    if (match != null && widget.scrollBody) {
      _focus = OxSearchText.window(
        widget.text,
        origin,
        origin,
        before: 48,
        after: 0,
      ).start;
    } else {
      _focus = widget.text.length <= _length
          ? 0
          : _boundary(math.max(0, origin - 90));
    }
    _page = 0;
  }

  void _applyMatches(OxTextMatches matches) {
    final previous = _match;
    _matches = matches;
    if (_keepPositionOnRefresh) {
      if (previous == null && matches.count == 0) return;
      if (previous != null && _selected < matches.count) {
        final current = matches.at(widget.text, _pattern!, _selected);
        if (current.start == previous.start && current.end == previous.end) {
          _match = current;
          return;
        }
      }
    }
    _select(0);
  }

  void _locate({bool keepPosition = false}) {
    _revision++;
    _keepPositionOnRefresh = keepPosition;
    final text = widget.text;
    final query = widget.query.trim();
    _pattern = query.isEmpty ? null : OxSearchText.literal(query);
    _loading = false;
    if (!keepPosition) {
      _scrollRevision++;
      _matches = OxTextMatches.empty;
      _select(0);
    }
    if (query.isEmpty) return;
    if (text.length <= OxTextMatches.backgroundThreshold) {
      _applyMatches(OxTextMatches.scan(text, query));
      return;
    }
    _loading = true;
    if (!_scanning) unawaited(_scanLong());
  }

  Future<void> _scanLong() async {
    _scanning = true;
    try {
      while (mounted && _loading) {
        final generation = _revision;
        final matches = await OxTextMatches.scanLong(
          widget.text,
          widget.query.trim(),
        );
        if (!mounted || !_loading) return;
        if (generation != _revision) continue;
        widget.onSelectedText?.call(null);
        setState(() {
          _loading = false;
          _applyMatches(matches);
        });
      }
    } finally {
      _scanning = false;
    }
  }

  void _navigate(VoidCallback update) {
    widget.onSelectedText?.call(null);
    setState(update);
  }

  @override
  void initState() {
    super.initState();
    _locate();
  }

  @override
  void didUpdateWidget(OxTextPassage oldWidget) {
    super.didUpdateWidget(oldWidget);
    final sameQuery = oldWidget.query == widget.query &&
        oldWidget.initialOffset == widget.initialOffset;
    if (!sameQuery || oldWidget.text != widget.text) {
      _locate(keepPosition: sameQuery && widget.text.startsWith(oldWidget.text));
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final text = widget.text;
    final end = _end;
    final match = _match;
    final marked = match != null && match.end > _start && match.start < end;
    final Widget body;
    if (marked) {
      final left = math.max(_start, match.start);
      final right = math.min(end, match.end);
      body = Text.rich(
        TextSpan(
          children: [
            TextSpan(text: text.substring(_start, left)),
            TextSpan(
              text: text.substring(left, right),
              style: TextStyle(
                color: t.colors.accentInk,
                backgroundColor: t.colors.accentSoft,
                fontWeight: FontWeight.w600,
              ),
            ),
            TextSpan(text: text.substring(right, end)),
          ],
        ),
        style: widget.style,
      );
    } else {
      body = Text(text.substring(_start, end), style: widget.style);
    }
    final paged = text.length > _length || _focus > 0;
    final count = _matches.count;
    final showCount =
        count > 1 || (widget.finding && widget.query.trim().isNotEmpty);
    if (!paged && !showCount) return body;
    Widget passage = SelectionArea(
      key: widget.onSelectedText == null
          ? null
          : ValueKey((_revision, _start, end)),
      onSelectionChanged: widget.onSelectedText == null
          ? null
          : (content) => widget.onSelectedText!(content?.plainText),
      child: paged
          ? widget.pageSelectionBuilder?.call(body, _start) ?? body
          : body,
    );
    if (widget.scrollBody) {
      passage = Flexible(
        child: SingleChildScrollView(
          primary: false,
          key: ValueKey((_scrollRevision, _start, _selected)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [passage, ?widget.footer],
          ),
        ),
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (showCount)
              OxTextMatchNavigation(
                selected: _selected,
                count: count,
                loading: _loading,
                onSelected: (index) => _navigate(
                  () => _select(index, keepVisible: !widget.scrollBody),
                ),
              ),
            if (paged) ...[
              IconButton(
                tooltip: '上一段原文',
                icon: const Icon(Icons.chevron_left),
                onPressed: _start == 0 ? null : () => _navigate(() => _page--),
              ),
              IconButton(
                tooltip: '下一段原文',
                icon: const Icon(Icons.chevron_right),
                onPressed: end == text.length
                    ? null
                    : () => _navigate(() => _page++),
              ),
            ],
            if (match != null && _page != 0)
              TextButton(
                onPressed: () => _navigate(() => _page = 0),
                child: const Text('定位匹配处'),
              ),
          ],
        ),
        passage,
      ],
    );
  }
}

/// 弹层中选择一段原文，长文本可查找并分段显示。
class OxExcerptReader extends StatefulWidget {
  const OxExcerptReader({
    super.key,
    required this.text,
    required this.style,
    this.onSelection,
    this.footer,
    required this.searchLabel,
    this.initialOffset = 0,
    this.searchShortText = false,
    this.initialQuery = '',
    this.pageSelectionBuilder,
  });

  final String text, searchLabel, initialQuery;
  final int initialOffset;
  final bool searchShortText;
  final TextStyle style;
  final ValueChanged<String?>? onSelection;
  final Widget Function(Widget body, int start)? pageSelectionBuilder;
  final Widget? footer;

  @override
  State<OxExcerptReader> createState() => _OxExcerptReaderState();
}

class _OxExcerptReaderState extends State<OxExcerptReader> {
  late String _query = widget.initialQuery;

  @override
  void didUpdateWidget(covariant OxExcerptReader oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialQuery != oldWidget.initialQuery) {
      _query = widget.initialQuery;
    }
  }

  @override
  Widget build(BuildContext context) {
    final long = widget.text.length > OxTextPassage.pageLength;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (long || widget.searchShortText || widget.initialQuery.isNotEmpty)
          OxTextField(
            key: ValueKey(widget.initialQuery),
            initialValue: widget.initialQuery,
            hint: '查找正文',
            semanticLabel: widget.searchLabel,
            showClearButton: true,
            onChanged: (value) {
              widget.onSelection?.call(null);
              setState(() => _query = value.trim());
            },
          ),
        Flexible(
          child: long || _query.isNotEmpty
              ? OxTextPassage(
                  text: widget.text,
                  initialOffset: widget.initialOffset,
                  query: _query,
                  finding: _query.isNotEmpty,
                  style: widget.style,
                  onSelectedText: widget.onSelection,
                  pageSelectionBuilder: widget.pageSelectionBuilder,
                  scrollBody: true,
                  footer: widget.footer,
                )
              : SingleChildScrollView(
                  primary: false,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SelectableText(
                        widget.text,
                        style: widget.style,
                        onSelectionChanged: widget.onSelection == null
                            ? null
                            : (range, _) => widget.onSelection!(
                                range.isValid && !range.isCollapsed
                                    ? range.textInside(widget.text)
                                    : null,
                              ),
                      ),
                      ?widget.footer,
                    ],
                  ),
                ),
        ),
      ],
    );
  }
}
