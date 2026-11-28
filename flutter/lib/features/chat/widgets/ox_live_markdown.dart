import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/widgets/ox_dialog.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:ox_chat/ox_chat.dart';

enum OxLiveMarkdownStatus { generating, done, interrupted, failed }

@immutable
class OxLiveMarkdownSnapshot {
  const OxLiveMarkdownSnapshot({
    required this.text,
    required this.status,
    this.nextUpdateAt,
  });

  final String text;
  final OxLiveMarkdownStatus status;

  /// 下一段正文的显示时间，使用 Unix 毫秒时间戳。
  final int? nextUpdateAt;
}

/// 从 [readSnapshot] 读取打开预览时所选的消息或围栏。
/// 返回 null 时保留最近展示的正文，并移除生成光标。
Future<void> showOxLiveMarkdown(
  BuildContext context, {
  required Listenable listenable,
  required OxLiveMarkdownSnapshot? Function() readSnapshot,
  void Function(BuildContext context, String target)? onTapLink,
  bool Function(String target)? canOpenLink,
}) {
  return OxSheet.show<void>(
    context,
    title: 'Markdown 预览',
    bodyHandlesScroll: true,
    child: _OxLiveMarkdown(
      listenable: listenable,
      readSnapshot: readSnapshot,
      onTapLink: onTapLink,
      canOpenLink: canOpenLink,
    ),
  );
}

OxEditorialMarkdownTheme buildOxReplyMarkdownTheme(OxThemeTokens t) {
  final c = t.colors;
  return OxEditorialMarkdownTheme(
    bodyStyle: t.typography.resolvedBodyReading.copyWith(
      color: c.contentPrimary,
    ),
    monoStyle: t.typography.mono,
    codeBg: c.surfaceMuted,
    codeHeaderBg: c.surfaceSubtle,
    codeFg: c.contentPrimary,
    borderColor: c.border,
    mutedColor: c.inkMuted,
    accentColor: c.brandPrimary,
    quoteBg: c.surfaceSubtle.withValues(alpha: 0.72),
    copyBadgeBg: c.contentPrimary,
    copyBadgeFg: c.surface,
    successColor: c.statusSuccess,
    syntaxPalette: OxSyntaxPalette.resolve(
      brightness: t.brightness,
      themeId: t.id,
    ),
  );
}

class _OxLiveMarkdown extends StatefulWidget {
  const _OxLiveMarkdown({
    required this.listenable,
    required this.readSnapshot,
    required this.onTapLink,
    required this.canOpenLink,
  });

  final Listenable listenable;
  final OxLiveMarkdownSnapshot? Function() readSnapshot;
  final void Function(BuildContext context, String target)? onTapLink;
  final bool Function(String target)? canOpenLink;

  @override
  State<_OxLiveMarkdown> createState() => _OxLiveMarkdownState();
}

class _OxLiveMarkdownState extends State<_OxLiveMarkdown> {
  final _scroll = ScrollController(keepScrollOffset: false);
  String _text = '';
  OxLiveMarkdownStatus? _status;
  int? _nextUpdateAt;
  Timer? _timer;
  bool _refreshQueued = false;
  bool _followQueued = false;

  @override
  void initState() {
    super.initState();
    final snapshot = widget.readSnapshot();
    _text = snapshot?.text ?? '';
    _status = snapshot?.status;
    _scheduleRefresh(snapshot?.nextUpdateAt);
    widget.listenable.addListener(_sourceChanged);
  }

  @override
  void didUpdateWidget(covariant _OxLiveMarkdown oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.listenable != widget.listenable) {
      oldWidget.listenable.removeListener(_sourceChanged);
      widget.listenable.addListener(_sourceChanged);
    }
    _sourceChanged();
  }

  @override
  void dispose() {
    widget.listenable.removeListener(_sourceChanged);
    _timer?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  void _sourceChanged() {
    if (_refreshQueued) return;
    _refreshQueued = true;
    scheduleMicrotask(() {
      _refreshQueued = false;
      if (!mounted) return;
      final snapshot = widget.readSnapshot();
      _scheduleRefresh(snapshot?.nextUpdateAt);
      final nextText = snapshot?.text ?? _text;
      final nextStatus = snapshot?.status;
      if (nextText == _text && nextStatus == _status) return;
      _followBottomAfterLayout();
      setState(() {
        _text = nextText;
        _status = nextStatus;
      });
    });
  }

  void _scheduleRefresh(int? timestamp) {
    if (timestamp == _nextUpdateAt) return;
    _nextUpdateAt = timestamp;
    _timer?.cancel();
    if (timestamp == null) return;
    _timer = Timer(
      Duration(milliseconds: timestamp - DateTime.now().millisecondsSinceEpoch),
      _sourceChanged,
    );
  }

  void _followBottomAfterLayout() {
    if (_followQueued || !_scroll.hasClients) return;
    final position = _scroll.position;
    if (!position.hasContentDimensions ||
        position.isScrollingNotifier.value ||
        position.extentAfter > 2) {
      return;
    }
    final previousOffset = position.pixels;
    _followQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _followQueued = false;
      if (!mounted || !_scroll.hasClients || _scroll.position != position) {
        return;
      }
      if (position.isScrollingNotifier.value ||
          position.pixels < previousOffset - 2 ||
          position.extentAfter <= 0.5) {
        return;
      }
      _scroll.jumpTo(position.maxScrollExtent);
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final generating = _status == OxLiveMarkdownStatus.generating;
    final empty = _text.trim().isEmpty;
    final statusLabel = switch (_status) {
      OxLiveMarkdownStatus.generating => '生成中',
      OxLiveMarkdownStatus.done => '生成完成',
      OxLiveMarkdownStatus.interrupted => '已停止生成',
      OxLiveMarkdownStatus.failed => '生成失败',
      null => '原消息已不可用',
    };
    final onTapLink = widget.onTapLink;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Semantics(
                liveRegion: true,
                child: Text(
                  statusLabel,
                  style: t.typography.label.copyWith(
                    color: switch (_status) {
                      OxLiveMarkdownStatus.generating => c.brandPrimary,
                      OxLiveMarkdownStatus.failed => c.statusError,
                      _ => c.contentSecondary,
                    },
                  ),
                ),
              ),
            ),
            SizedBox.square(
              dimension: 44,
              child: empty
                  ? null
                  : OxCopyFeedbackButton.clipboard(
                      textToCopy: _text,
                      semanticLabel: '复制 Markdown 原文',
                      badgeBackgroundColor: c.contentPrimary,
                      badgeTextColor: c.surface,
                      idleIcon: Icon(
                        Icons.content_copy_rounded,
                        size: t.components.iconMd,
                        color: c.contentSecondary,
                      ),
                      copiedIcon: Icon(
                        Icons.check_rounded,
                        size: t.components.iconMd,
                        color: c.statusSuccess,
                      ),
                    ),
            ),
          ],
        ),
        Divider(height: 1, color: c.borderSubtle),
        Expanded(
          child: SingleChildScrollView(
            controller: _scroll,
            padding: EdgeInsets.symmetric(vertical: t.spacing.md),
            child: empty
                ? Text(
                    generating ? '等待正文' : '暂无正文',
                    style: t.typography.bodyMuted,
                  )
                : SelectionArea(
                    child: OxEditorialMarkdown(
                      text: _text,
                      streaming: generating,
                      theme: buildOxReplyMarkdownTheme(t),
                      canOpenLink: widget.canOpenLink,
                      onTapLink: onTapLink == null
                          ? null
                          : (target) => onTapLink(context, target),
                    ),
                  ),
          ),
        ),
      ],
    );
  }
}
