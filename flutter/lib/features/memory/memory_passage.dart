import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/chat_features/ox_search_text.dart';

/// 在当前版本的原文中定位匹配。长记录按段阅读，避免一次排版整份正文。
class OxMemoryPassage extends StatefulWidget {
  const OxMemoryPassage({
    super.key,
    required this.text,
    required this.query,
    required this.style,
  });
  final String text, query;
  final TextStyle style;

  @override
  State<OxMemoryPassage> createState() => _OxMemoryPassageState();
}

class _OxMemoryPassageState extends State<OxMemoryPassage> {
  static const _length = 1600;
  Match? _match;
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

  void _locate() {
    final query = widget.query.trim();
    _match = query.isEmpty
        ? null
        : OxSearchText.literal(query).firstMatch(widget.text);
    _focus = widget.text.length <= _length
        ? 0
        : _boundary(math.max(0, (_match?.start ?? 0) - 90));
    _page = 0;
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
    if (text.length <= _length) return body;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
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
            if (match != null && _start != _focus)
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
