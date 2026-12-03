import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/attachments/ox_workspace_documents.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/chat/widgets/ox_live_markdown.dart';
import 'package:ox_motion/ox_motion.dart';

import 'remote_watch_reader.dart';

enum _Detail { thinking, tools }

typedef _ReadingProgress = ({double offset, bool following});

/// 同一轮正文重新挂载时使用的阅读位置。
class OxRemoteWatchReadingPosition {
  _ReadingProgress? _progress;
}

class OxRemoteWatchReading extends StatefulWidget {
  const OxRemoteWatchReading({
    super.key,
    required this.reader,
    required this.owner,
    required this.onExit,
    this.exitLabel = '退出观看',
    this.position,
    this.originSequence,
    this.onReturnToOrigin,
    this.returningToOrigin = false,
  });

  final OxRemoteWatchReader reader;
  final String owner;
  final VoidCallback onExit;
  final String exitLabel;
  final OxRemoteWatchReadingPosition? position;
  final int? originSequence;
  final VoidCallback? onReturnToOrigin;
  final bool returningToOrigin;

  @override
  State<OxRemoteWatchReading> createState() => _OxRemoteWatchReadingState();
}

class _OxRemoteWatchReadingState extends State<OxRemoteWatchReading> {
  _Detail? _expanded;
  bool _exporting = false;

  Future<void> _openMarkdownPreview(OxRemoteWatchReader reader) async {
    final source = _WatchMarkdownSource(reader);
    try {
      await showOxLiveMarkdown(
        context,
        listenable: source,
        readSnapshot: source.readSnapshot,
      );
    } finally {
      source.dispose();
    }
  }

  Future<void> _export() async {
    final reader = widget.reader;
    if (_exporting || !reader.completed || reader.answer.isEmpty) return;
    setState(() => _exporting = true);
    try {
      final stamp = DateTime.now().toIso8601String().substring(0, 19).replaceAll(':', '-');
      final saved = await OxWorkspaceDocuments.save(
        '远程回复-$stamp.md',
        reader.answer,
        bom: false,
      );
      if (saved && mounted) OxToast.show(context, '正文已导出');
    } on FormatException catch (error) {
      if (mounted) OxToast.show(context, error.message);
    } on Exception {
      if (mounted) OxToast.show(context, '保存失败，请重新选择文件位置');
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final reader = widget.reader;
    return ListenableBuilder(
      listenable: reader,
      builder: (context, _) {
        final answer = reader.answer;
        final latest = reader.activities.lastOrNull;
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '${widget.owner} · ${reader.status}',
              style: t.typography.label,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            if (widget.originSequence case final sequence?)
              Text('原对话 · 第 $sequence 轮', style: t.typography.bodyMuted),
            if (latest != null)
              Text(
                latest,
                style: t.typography.bodyMuted,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            if (answer.isNotEmpty || reader.hasThinking || latest != null) ...[
              SizedBox(height: t.spacing.sm),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, bounds) {
                    final details = reader.hasThinking || latest != null
                        ? _details(bounds.maxHeight, answer.isNotEmpty)
                        : null;
                    if (answer.isEmpty) {
                      return Align(
                        alignment: Alignment.topCenter,
                        child: details,
                      );
                    }
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(
                          child: _ReadingText(
                            key: const ValueKey('watch-answer'),
                            label: '回复',
                            text: answer,
                            style: t.typography.resolvedBodyReading,
                            expand: true,
                            position: widget.position,
                            finished: reader.finished,
                          ),
                        ),
                        if (details != null) ...[
                          SizedBox(height: t.spacing.sm),
                          details,
                        ],
                      ],
                    );
                  },
                ),
              ),
            ],
            SizedBox(height: t.spacing.sm),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: t.spacing.sm,
              runSpacing: t.spacing.xs,
              children: [
                if (answer.isNotEmpty &&
                    reader.state != OxRemoteWatchState.closed)
                  OxButton(
                    label: 'Markdown 预览',
                    icon: Icons.article_outlined,
                    size: OxButtonSize.compact,
                    tone: OxButtonTone.ghost,
                    onPressed: () => _openMarkdownPreview(reader),
                  ),
                if (reader.completed && answer.isNotEmpty && OxWorkspaceDocuments.supported)
                  OxButton(
                    label: '导出正文',
                    size: OxButtonSize.compact,
                    tone: OxButtonTone.secondary,
                    onPressed: _exporting ? null : _export,
                  ),
                if (reader.canRetry)
                  OxButton(
                    label: '继续连接',
                    size: OxButtonSize.compact,
                    onPressed: reader.start,
                  ),
                if (reader.completed && widget.onReturnToOrigin != null)
                  OxButton(
                    label: '返回原对话',
                    size: OxButtonSize.compact,
                    busy: widget.returningToOrigin,
                    onPressed: widget.returningToOrigin ? null : widget.onReturnToOrigin,
                  ),
                OxButton(
                  label: widget.exitLabel,
                  size: OxButtonSize.compact,
                  tone: OxButtonTone.secondary,
                  onPressed: widget.onExit,
                ),
              ],
            ),
          ],
        );
      },
    );
  }

  Widget _details(double height, bool hasAnswer) {
    final t = OxThemeScope.of(context);
    final reader = widget.reader;
    Widget disclosure(_Detail detail, String title) {
      final open = _expanded == detail;
      return OxElasticAccordion(
        title: title,
        expanded: open,
        onToggle: () => setState(() => _expanded = open ? null : detail),
        titleStyle: t.typography.label,
        chevronColor: t.colors.contentSecondary,
        dividerColor: t.colors.borderSubtle,
        headerPadding: EdgeInsets.symmetric(
          horizontal: t.spacing.md,
          vertical: t.spacing.sm,
        ),
        bodyPadding: EdgeInsets.all(t.spacing.sm),
        body: open
            ? ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: height * (hasAnswer ? 0.28 : 0.65),
                ),
                child: _ReadingText(
                  key: ValueKey(detail),
                  label: title,
                  text: detail == _Detail.thinking
                      ? reader.thinking
                      : reader.activities.join('\n'),
                  style: t.typography.body,
                ),
              )
            : const SizedBox.shrink(),
      );
    }

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: height * (hasAnswer ? 0.60 : 1)),
      child: SingleChildScrollView(
        primary: false,
        child: OxCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              if (reader.hasThinking) disclosure(_Detail.thinking, '公开思考'),
              if (reader.activities.isNotEmpty)
                disclosure(_Detail.tools, '工具动态 · ${reader.activities.length}'),
            ],
          ),
        ),
      ),
    );
  }
}

class _WatchMarkdownSource extends ChangeNotifier {
  _WatchMarkdownSource(OxRemoteWatchReader reader) : _reader = reader {
    reader.addListener(_refresh);
  }

  OxRemoteWatchReader? _reader;
  late OxLiveMarkdownSnapshot _lastSnapshot;

  OxLiveMarkdownSnapshot readSnapshot() {
    final reader = _reader;
    if (reader == null) return _lastSnapshot;
    final state = reader.state;
    return OxLiveMarkdownSnapshot(
      text: reader.answer,
      status: switch (state) {
        OxRemoteWatchState.watching => OxLiveMarkdownStatus.generating,
        OxRemoteWatchState.completed => OxLiveMarkdownStatus.done,
        OxRemoteWatchState.sourceFailed => OxLiveMarkdownStatus.failed,
        _ => OxLiveMarkdownStatus.interrupted,
      },
      statusLabel: switch (state) {
        OxRemoteWatchState.watching || OxRemoteWatchState.completed => null,
        _ => reader.status,
      },
    );
  }

  void _refresh() {
    if (_reader?.state == OxRemoteWatchState.closed) _detach();
    notifyListeners();
  }

  void _detach() {
    final reader = _reader;
    if (reader == null) return;
    // 预览退场前可能仍需读取正文。
    _lastSnapshot = readSnapshot();
    _reader = null;
    reader.removeListener(_refresh);
  }

  @override
  void dispose() {
    _detach();
    super.dispose();
  }
}

/// 保留选区和阅读位置。源端若替换最终正文，只保留仍对应原文字的选区。
class _ReadingText extends StatefulWidget {
  const _ReadingText({
    super.key,
    required this.label,
    required this.text,
    required this.style,
    this.expand = false,
    this.position,
    this.finished = false,
  });

  final String label, text;
  final TextStyle style;
  final bool expand;
  final OxRemoteWatchReadingPosition? position;
  final bool finished;

  @override
  State<_ReadingText> createState() => _ReadingTextState();
}

class _ReadingTextState extends State<_ReadingText> {
  late final _text = TextEditingController(text: widget.text);
  final _scroll = ScrollController();
  late _ReadingProgress? _restore = widget.position?._progress;
  late bool _unseen = _restore?.following == false;
  int _textRevision = 0;

  bool get _selected => _text.selection.isValid && !_text.selection.isCollapsed;

  @override
  void initState() {
    super.initState();
    if (widget.position != null) {
      _scroll.addListener(_rememberPosition);
      _afterLayout(follow: false);
    }
  }

  void _rememberPosition() {
    final reading = widget.position;
    if (reading == null || _restore != null || !_scroll.hasClients) return;
    final position = _scroll.position;
    if (!position.hasContentDimensions) return;
    reading._progress = (
      offset: position.pixels
          .clamp(position.minScrollExtent, position.maxScrollExtent)
          .toDouble(),
      following: position.extentAfter <= 2 && !_selected,
    );
  }

  void _afterLayout({required bool follow, double? from}) {
    final revision = _textRevision;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || revision != _textRevision || !_scroll.hasClients) return;
      final position = _scroll.position;
      if (!position.hasContentDimensions) return;
      final moved = from != null && (from - position.pixels).abs() > 2;
      if (_restore case final restore?) {
        // 重连先重播已有片段。等正文超过原位置后再恢复暂停跟随的阅读。
        if (!restore.following &&
            !widget.finished &&
            position.maxScrollExtent - restore.offset <= 2) {
          return;
        }
        final offset = restore.following
            ? position.maxScrollExtent
            : restore.offset
                  .clamp(position.minScrollExtent, position.maxScrollExtent)
                  .toDouble();
        _restore = null;
        if (position.pixels != offset) position.jumpTo(offset);
      } else if (follow && !moved && !_selected && !position.isScrollingNotifier.value &&
          position.extentAfter > 0) {
        position.jumpTo(position.maxScrollExtent);
      }
      _rememberPosition();
      final unseen = position.extentAfter > 2;
      if (_unseen != unseen) setState(() => _unseen = unseen);
    });
  }

  @override
  void didUpdateWidget(_ReadingText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text == widget.text) {
      if (_restore != null && widget.finished && !oldWidget.finished) {
        _afterLayout(follow: false);
      }
      return;
    }
    _textRevision++;
    if (_restore != null) {
      _afterLayout(follow: false);
    } else if (widget.expand && _scroll.hasClients && _scroll.position.hasContentDimensions) {
      final position = _scroll.position;
      if (widget.text.startsWith(oldWidget.text)) {
        _afterLayout(
          follow: position.extentAfter <= 2 && !position.isScrollingNotifier.value && !_selected,
          from: position.pixels,
        );
      } else {
        _unseen = false;
      }
    }
    var selection = _text.selection;
    if (selection.isValid &&
        (selection.end > widget.text.length ||
            (!selection.isCollapsed &&
                !widget.text.startsWith(
                  oldWidget.text.substring(selection.start, selection.end),
                  selection.start,
                )))) {
      selection = TextSelection.collapsed(
        offset: selection.start.clamp(0, widget.text.length),
      );
    }
    _text.value = TextEditingValue(text: widget.text, selection: selection);
  }

  @override
  void dispose() {
    _text.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final field = Semantics(
      label: widget.label,
      child: TextField(
        controller: _text,
        scrollController: _scroll,
        readOnly: true,
        showCursor: false,
        keyboardType: TextInputType.none,
        decoration: null,
        maxLines: null,
        expands: widget.expand,
        textAlignVertical: TextAlignVertical.top,
        style: widget.style,
      ),
    );
    if (!widget.expand) return field;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: NotificationListener<ScrollNotification>(
            onNotification: (event) {
              if (_restore != null && event is UserScrollNotification &&
                  event.direction != ScrollDirection.idle) {
                _restore = null;
                _rememberPosition();
              }
              if (_restore == null && event is ScrollEndNotification &&
                  _unseen && event.metrics.extentAfter <= 2) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted && _unseen && _scroll.hasClients &&
                      _scroll.position.extentAfter <= 2 && !_selected) {
                    setState(() => _unseen = false);
                  }
                });
              }
              return false;
            },
            child: SizedBox(width: double.infinity, child: field),
          ),
        ),
        if (_unseen)
          OxButton(
            label: '回到最新',
            icon: Icons.south_rounded,
            size: OxButtonSize.compact,
            tone: OxButtonTone.ghost,
            onPressed: () {
              _restore = null;
              _text.selection = const TextSelection.collapsed(offset: -1);
              setState(() => _unseen = false);
              _afterLayout(follow: true);
            },
          ),
      ],
    );
  }
}
