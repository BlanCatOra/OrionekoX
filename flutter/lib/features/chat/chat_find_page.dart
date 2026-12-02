import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable, compute;
import 'package:flutter/services.dart' show KeyDownEvent, LogicalKeyboardKey;
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/chat_features/ox_search_text.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_page_route.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_search_field.dart';
import 'package:orionekox/core/widgets/ox_search_highlight.dart';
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

class ChatFindRoute extends OxPageRoute<String> {
  ChatFindRoute({required super.builder, required OxMotionConfig motion})
    : super(motionConfig: motion);

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => FadeTransition(opacity: animation, child: child);
}

class ChatFindPage extends StatefulWidget {
  const ChatFindPage({
    super.key,
    required this.runtime,
    required this.session,
    required this.authorOf,
    required this.initialQuery,
    required this.onQuery,
    this.origin,
    this.transition,
    this.focusOnOpen = true,
    this.autofocusBlocked,
    this.onExit,
    this.onOpenResult,
  });

  final OxChatRuntimeController runtime;
  final String session;
  final String Function(OxChatMessage) authorOf;
  final String initialQuery;
  final ValueChanged<String> onQuery;
  final OxSearchOrigin? origin;
  final Animation<double>? transition;
  final bool focusOnOpen;
  final ValueListenable<bool>? autofocusBlocked;
  final VoidCallback? onExit;
  final void Function(String messageId, String query)? onOpenResult;

  @override
  State<ChatFindPage> createState() => _ChatFindPageState();
}

class _ChatFindPageState extends State<ChatFindPage> {
  late final TextEditingController _input;
  List<_Line> _hits = const [];
  String _shownQuery = '';
  ({String id, String query})? _lastOpened;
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
        if (mounted && widget.runtime.activeSessionId != widget.session) {
          _exit();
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
    final query = _input.text.trim();
    final current = widget.runtime.messages
        .where((m) => m.id == hit.id)
        .firstOrNull;
    final text = current?.visibleTextAt(DateTime.now().millisecondsSinceEpoch);
    if (widget.runtime.activeSessionId != widget.session ||
        text == null ||
        query.isEmpty ||
        !OxSearchText.literal(query).hasMatch(text)) {
      _schedule();
      return;
    }
    if (widget.onOpenResult case final onOpen?) {
      setState(() => _lastOpened = (id: hit.id, query: query));
      onOpen(hit.id, query);
    } else {
      Navigator.of(context).pop(hit.id);
    }
  }

  void _exit() {
    if (widget.onExit case final onExit?) {
      onExit();
    } else if (ModalRoute.of(context)?.isCurrent == true) {
      unawaited(Navigator.of(context).maybePop());
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final animateContent = widget.origin != null &&
        OxMotionScope.of(context).physicsEnabled;
    final query = _input.text.trim();
    final ready =
        query.isNotEmpty &&
        query == _shownQuery &&
        widget.runtime.activeSessionId == widget.session;
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: (_, event) {
        if (event is! KeyDownEvent ||
            event.logicalKey != LogicalKeyboardKey.escape ||
            (_input.value.isComposingRangeValid &&
                !_input.value.composing.isCollapsed)) {
          return KeyEventResult.ignored;
        }
        _exit();
        return KeyEventResult.handled;
      },
      child: OxPageScaffold(
        title: '查找聊天记录',
        contentTransition: animateContent ? widget.transition : null,
        toolbarContent: OxSearchField(
          controller: _input,
          autofocus: widget.focusOnOpen,
          autofocusBlocked: widget.autofocusBlocked,
          hint: '搜索本次对话',
          onChanged: _edit,
          origin: widget.origin,
          transition: widget.transition ?? ModalRoute.of(context)?.animation,
        ),
        slivers: [
          if (query.isNotEmpty)
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.only(bottom: t.spacing.sm),
                child: Text(
                  !ready
                      ? '正在查找…'
                      : _hits.isEmpty
                      ? '没有匹配的消息'
                      : '${_hits.length} 条消息',
                  style: t.typography.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
          if (ready && _hits.isNotEmpty)
            SliverList.builder(
              key: ValueKey(query),
              itemCount: _hits.length,
              itemBuilder: (context, index) {
                final hit = _hits[index];
                final recentlyOpened = _lastOpened == (id: hit.id, query: query);
                return InkWell(
                  key: ValueKey(hit.id),
                  onTap: () => _open(hit),
                  child: Padding(
                    padding: EdgeInsets.symmetric(vertical: t.spacing.sm),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                [hit.author, hit.time]
                                    .where((value) => value.isNotEmpty)
                                    .join(' · '),
                                style: t.typography.label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            if (recentlyOpened)
                              Tooltip(
                                message: '上次查看',
                                child: Icon(
                                  Icons.history_rounded,
                                  size: 16,
                                  color: t.colors.inkMuted,
                                ),
                              ),
                          ],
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
        ],
      ),
    );
  }
}
