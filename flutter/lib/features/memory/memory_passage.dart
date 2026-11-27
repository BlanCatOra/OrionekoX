import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/chat_features/ox_search_text.dart';
import 'package:orionekox/core/widgets/ox_text_match_navigation.dart';

/// 在当前版本的原文中定位匹配。长记录按段阅读，避免一次排版整份正文。
class OxMemoryPassage extends StatefulWidget {
  const OxMemoryPassage({
    super.key,
    required this.text,
    required this.query,
    required this.style,
    this.finding = false,
  });
  final String text, query;
  final TextStyle style;
  final bool finding;

  @override
  State<OxMemoryPassage> createState() => _OxMemoryPassageState();
}

class _OxMemoryPassageState extends State<OxMemoryPassage> {
  static const _length = 1600;
  Match? _match;
  OxTextMatches _matches = OxTextMatches.empty;
  RegExp? _pattern;
  int _selected = 0;
  int _revision = 0;
  bool _loading = false;
  bool _scanning = false;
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
        match.end <= _end)
      return;
    _focus = widget.text.length <= _length
        ? 0
        : _boundary(math.max(0, (_match?.start ?? 0) - 90));
    _page = 0;
  }

  void _locate() {
    _revision++;
    final text = widget.text;
    final query = widget.query.trim();
    _pattern = query.isEmpty ? null : OxSearchText.literal(query);
    _matches = OxTextMatches.empty;
    _loading = false;
    _select(0);
    if (query.isEmpty) return;
    if (text.length <= OxTextMatches.backgroundThreshold) {
      _matches = OxTextMatches.scan(text, query);
      _select(0);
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
        setState(() {
          _loading = false;
          _matches = matches;
          _select(0);
        });
      }
    } finally {
      _scanning = false;
    }
  }

  @override
  void initState() {
    super.initState();
    _locate();
  }

  @override
  void didUpdateWidget(OxMemoryPassage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text || oldWidget.query != widget.query) {
      _locate();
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
    final paged = text.length > _length;
    final count = _matches.count;
    final showCount =
        count > 1 || (widget.finding && widget.query.trim().isNotEmpty);
    if (!paged && !showCount) return body;
    return Column(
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
                onSelected: (index) =>
                    setState(() => _select(index, keepVisible: true)),
              ),
            if (paged) ...[
              IconButton(
                tooltip: '上一段原文',
                icon: const Icon(Icons.chevron_left),
                onPressed: _start == 0 ? null : () => setState(() => _page--),
              ),
              IconButton(
                tooltip: '下一段原文',
                icon: const Icon(Icons.chevron_right),
                onPressed: end == text.length
                    ? null
                    : () => setState(() => _page++),
              ),
            ],
            if (match != null && _page != 0)
              TextButton(
                onPressed: () => setState(() => _page = 0),
                child: const Text('定位匹配处'),
              ),
          ],
        ),
        SelectionArea(child: body),
      ],
    );
  }
}
