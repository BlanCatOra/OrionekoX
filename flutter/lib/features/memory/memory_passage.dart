import 'dart:isolate';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/chat_features/ox_search_text.dart';

/// 密集命中按序号稀疏存储，间隔较远的命中直接记录位置。
class _PassageMatches {
  const _PassageMatches(this.count, this.anchors);
  final int count;
  final List<({int index, int start})> anchors;

  static _PassageMatches scan(String text, String query) {
    final anchors = <({int index, int start})>[];
    var count = 0;
    for (final match in OxSearchText.literal(query).allMatches(text)) {
      if (count % 32 == 0 || match.start - anchors.last.start >= 1024) {
        anchors.add((index: count, start: match.start));
      }
      count++;
    }
    return _PassageMatches(count, anchors);
  }

  static Future<_PassageMatches> scanLong(String text, String query) =>
      Isolate.run(() => scan(text, query));

  Match at(String text, RegExp pattern, int index) {
    var left = 0;
    var right = anchors.length;
    while (right - left > 1) {
      final middle = (left + right) ~/ 2;
      if (anchors[middle].index <= index) {
        left = middle;
      } else {
        right = middle;
      }
    }
    final anchor = anchors[left];
    return pattern
        .allMatches(text, anchor.start)
        .elementAt(index - anchor.index);
  }
}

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
  _PassageMatches _matches = const _PassageMatches(0, []);
  RegExp? _pattern;
  int _selected = 0;
  int _revision = 0;
  bool _loading = false;
  int _page = 0;
  int _focus = 0;

  int _boundary(int offset) {
    if (offset > 0 && offset < widget.text.length) {
      final code = widget.text.codeUnitAt(offset);
      if (code >= 0xdc00 && code <= 0xdfff) return offset - 1;
    }
    return offset;
  }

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
    final generation = ++_revision;
    final text = widget.text;
    final query = widget.query.trim();
    _pattern = query.isEmpty ? null : OxSearchText.literal(query);
    _matches = const _PassageMatches(0, []);
    _loading = false;
    _select(0);
    if (query.isEmpty) return;
    if (text.length <= 48 * 1024) {
      _matches = _PassageMatches.scan(text, query);
      _select(0);
      return;
    }
    _loading = true;
    _PassageMatches.scanLong(text, query).then((matches) {
      if (!mounted || _revision != generation) return;
      setState(() {
        _loading = false;
        _matches = matches;
        _select(0);
      });
    });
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
            if (showCount) ...[
              Semantics(
                liveRegion: true,
                label: count > 0 ? '第 ${_selected + 1} 处，共 $count 处匹配' : null,
                excludeSemantics: count > 0,
                child: Text(
                  _loading
                      ? '查找中'
                      : count == 0
                      ? '未找到'
                      : '${_selected + 1} / $count',
                  style: t.typography.label,
                ),
              ),
              if (count > 1) ...[
                IconButton(
                  tooltip: '上一处匹配',
                  icon: const Icon(Icons.keyboard_arrow_up_rounded),
                  onPressed: _selected == 0
                      ? null
                      : () => setState(
                          () => _select(_selected - 1, keepVisible: true),
                        ),
                ),
                IconButton(
                  tooltip: '下一处匹配',
                  icon: const Icon(Icons.keyboard_arrow_down_rounded),
                  onPressed: _selected + 1 >= count
                      ? null
                      : () => setState(
                          () => _select(_selected + 1, keepVisible: true),
                        ),
                ),
              ],
            ],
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
