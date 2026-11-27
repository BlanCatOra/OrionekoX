import 'dart:async';

import 'package:flutter/foundation.dart' show compute;
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/chat_features/ox_search_text.dart';
import 'package:orionekox/core/widgets/ox_search_highlight.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

typedef _Line = ({String id, String text, String author, String time});

List<_Line> _find(({String query, List<_Line> lines}) request) {
  final pattern = OxSearchText.literal(request.query);
  final hits = <_Line>[];
  for (final line in request.lines.reversed) {
    final match = pattern.firstMatch(line.text);
    if (match != null) {
      hits.add((
        id: line.id,
        author: line.author,
        time: line.time,
        text: OxSearchText.snippet(line.text, match),
      ));
    }
  }
  return hits;
}

class ChatFindSheet extends StatefulWidget {
  const ChatFindSheet({
    super.key,
    required this.runtime,
    required this.session,
    required this.authorOf,
    required this.initialQuery,
    required this.onQuery,
  });

  final OxChatRuntimeController runtime;
  final String session;
  final String Function(OxChatMessage) authorOf;
  final String initialQuery;
  final ValueChanged<String> onQuery;

  @override
  State<ChatFindSheet> createState() => _ChatFindSheetState();
}

class _ChatFindSheetState extends State<ChatFindSheet> {
  late final TextEditingController _input;
  List<_Line> _hits = const [];
  String _shownQuery = '';
  bool _scanning = false;
  bool _pending = false;
  Timer? _refresh;
  Timer? _nextSegment;

  @override
  void initState() {
    super.initState();
    _input = TextEditingController(text: widget.initialQuery);
    widget.runtime.addListener(_schedule);
    if (_input.text.trim().isNotEmpty) unawaited(_scan());
  }

  @override
  void dispose() {
    widget.runtime.removeListener(_schedule);
    _refresh?.cancel();
    _nextSegment?.cancel();
    _input.dispose();
    super.dispose();
  }

  void _schedule() {
    if (widget.runtime.activeSessionId != widget.session) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted &&
            widget.runtime.activeSessionId != widget.session &&
            ModalRoute.of(context)?.isCurrent == true) {
          Navigator.of(context).pop();
        }
      });
      WidgetsBinding.instance.ensureVisualUpdate();
      return;
    }
    if (_input.text.trim().isEmpty || _refresh != null) return;
    _refresh = Timer(const Duration(milliseconds: 150), () {
      _refresh = null;
      unawaited(_scan());
    });
  }

  void _edit(String value) {
    widget.onQuery(value);
    setState(() {});
    _schedule();
  }

  Future<void> _scan() async {
    if (_scanning) {
      _pending = true;
      return;
    }
    _scanning = true;
    try {
      do {
        _pending = false;
        _nextSegment?.cancel();
        final query = _input.text.trim();
        if (query.isEmpty || widget.runtime.activeSessionId != widget.session) {
          return;
        }
        final now = DateTime.now().millisecondsSinceEpoch;
        final lines = <_Line>[];
        var size = 0;
        int? nextRelease;
        for (final message in widget.runtime.messages) {
          final text = message.visibleTextAt(now);
          if (text.isNotEmpty) {
            size += text.length;
            lines.add((
              id: message.id,
              text: text,
              author: widget.authorOf(message),
              time: message.timestampLabel,
            ));
          }
          if (message.replySegments.isNotEmpty &&
              message.replySegments.last.availableAt > now) {
            final next = message.replySegments
                .firstWhere((s) => s.availableAt > now)
                .availableAt;
            if (nextRelease == null || next < nextRelease) nextRelease = next;
          }
        }
        if (nextRelease != null) {
          _nextSegment = Timer(
            Duration(milliseconds: nextRelease - now),
            _schedule,
          );
        }
        final request = (query: query, lines: lines);
        final hits = size >= OxTextMatches.backgroundThreshold
            ? await compute(_find, request)
            : _find(request);
        if (!mounted) return;
        if (query == _input.text.trim() &&
            widget.runtime.activeSessionId == widget.session) {
          setState(() {
            _hits = hits;
            _shownQuery = query;
          });
        }
      } while (_pending);
    } finally {
      _scanning = false;
    }
  }

  void _open(_Line hit) {
    final current = widget.runtime.messages
        .where((m) => m.id == hit.id)
        .firstOrNull;
    final text = current?.visibleTextAt(DateTime.now().millisecondsSinceEpoch);
    if (widget.runtime.activeSessionId != widget.session ||
        text == null ||
        !OxSearchText.literal(_input.text.trim()).hasMatch(text)) {
      _schedule();
      return;
    }
    Navigator.of(context).pop(hit.id);
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final query = _input.text.trim();
    final ready =
        query.isNotEmpty &&
        query == _shownQuery &&
        widget.runtime.activeSessionId == widget.session;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OxTextField(
          controller: _input,
          autofocus: true,
          showClearButton: true,
          hint: '搜索本次对话',
          semanticLabel: '搜索本次对话',
          prefixIcon: Icons.search_rounded,
          textInputAction: TextInputAction.search,
          onChanged: _edit,
        ),
        if (query.isNotEmpty) ...[
          SizedBox(height: t.spacing.sm),
          Text(
            !ready
                ? '正在查找…'
                : _hits.isEmpty
                ? '没有匹配的消息'
                : '${_hits.length} 条消息',
            style: t.typography.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          if (ready && _hits.isNotEmpty)
            Flexible(
              child: ListView.builder(
                key: ValueKey(query),
                shrinkWrap: true,
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                itemCount: _hits.length,
                itemBuilder: (context, index) {
                  final hit = _hits[index];
                  return InkWell(
                    onTap: () => _open(hit),
                    child: Padding(
                      padding: EdgeInsets.symmetric(vertical: t.spacing.sm),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            [
                              hit.author,
                              hit.time,
                            ].where((s) => s.isNotEmpty).join(' · '),
                            style: t.typography.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          SizedBox(height: t.spacing.xs),
                          OxSearchHighlight(
                            hit.text,
                            query: query,
                            baseStyle: t.typography.body,
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
        ],
      ],
    );
  }
}
