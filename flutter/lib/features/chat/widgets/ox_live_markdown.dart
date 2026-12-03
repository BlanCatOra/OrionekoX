import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/widgets/ox_dialog.dart';
import 'package:orionekox/core/widgets/ox_icon_button.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_skeleton.dart';
import 'package:orionekox/features/chat/widgets/ox_plan_ask_card.dart';
import 'package:orionekox/features/chat/widgets/ox_plan_block.dart';
import 'package:ox_chat/ox_chat.dart';

enum OxLiveMarkdownStatus { generating, waitingForApproval, done, interrupted, failed }

@immutable
class OxLiveMarkdownSnapshot {
  const OxLiveMarkdownSnapshot({
    required this.text,
    required this.status,
    this.statusLabel,
    this.nextUpdateAt,
    this.canSaveArtifact = false,
    this.artifactSaved = false,
  });

  final String text;
  final OxLiveMarkdownStatus status;

  /// 连接中断等由来源提供的实际状态。
  final String? statusLabel;
  final bool canSaveArtifact;
  final bool artifactSaved;

  /// 下一段正文的显示时间，使用 Unix 毫秒时间戳。
  final int? nextUpdateAt;
}

/// 从 [readSnapshot] 读取打开预览时所选的消息或围栏。
/// 返回 null 时保留最近展示的正文，并移除生成光标。
Future<void> showOxLiveMarkdown(
  BuildContext context, {
  required Listenable listenable,
  required OxLiveMarkdownSnapshot? Function() readSnapshot,
  bool showPlanBlocks = false,
  void Function(BuildContext context, String target)? onTapLink,
  bool Function(String target)? canOpenLink,
  String title = 'Markdown 预览',
  Future<void> Function(String markdown)? onSaveArtifact,
  Future<void> Function(BuildContext context, String markdown)? onOpenArtifact,
}) {
  return OxSheet.show<void>(
    context,
    title: title,
    bodyHandlesScroll: true,
    child: _OxLiveMarkdown(
      listenable: listenable,
      readSnapshot: readSnapshot,
      showPlanBlocks: showPlanBlocks,
      onTapLink: onTapLink,
      canOpenLink: canOpenLink,
      onSaveArtifact: onSaveArtifact,
      onOpenArtifact: onOpenArtifact,
    ),
  );
}

OxEditorialMarkdownTheme buildOxReplyMarkdownTheme(
  OxThemeTokens t, {
  Color? bodyColor,
}) {
  final c = t.colors;
  return OxEditorialMarkdownTheme(
    bodyStyle: t.typography.resolvedBodyReading.copyWith(
      color: bodyColor ?? c.contentPrimary,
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
    required this.showPlanBlocks,
    required this.onTapLink,
    required this.canOpenLink,
    required this.onSaveArtifact,
    required this.onOpenArtifact,
  });

  final Listenable listenable;
  final OxLiveMarkdownSnapshot? Function() readSnapshot;
  final bool showPlanBlocks;
  final void Function(BuildContext context, String target)? onTapLink;
  final bool Function(String target)? canOpenLink;
  final Future<void> Function(String markdown)? onSaveArtifact;
  final Future<void> Function(BuildContext context, String markdown)? onOpenArtifact;

  @override
  State<_OxLiveMarkdown> createState() => _OxLiveMarkdownState();
}

enum _MarkdownView { preview, source }

class _OxLiveMarkdownState extends State<_OxLiveMarkdown> {
  static const _endTolerance = 2.0;
  final _scroll = ScrollController(keepScrollOffset: false);
  final _selection = GlobalKey<SelectionAreaState>();
  final _readingOffsets = <_MarkdownView, double>{};
  String _text = '';
  OxLiveMarkdownStatus? _status;
  String? _statusLabel;
  int? _nextUpdateAt;
  Timer? _timer;
  int? _refreshFrame;
  bool _followQueued = false;
  bool _scrollStateQueued = false;
  bool _canJumpToLatest = false;
  _MarkdownView _view = _MarkdownView.preview;
  bool _hasSelection = false;
  bool _canSaveArtifact = false;
  bool _artifactSaved = false;
  bool _saving = false;
  bool get _showSource => _view == _MarkdownView.source;

  ScrollPosition? get _position =>
      _scroll.hasClients && _scroll.position.hasContentDimensions
      ? _scroll.position
      : null;

  @override
  void initState() {
    super.initState();
    final snapshot = widget.readSnapshot();
    _text = snapshot?.text ?? '';
    _status = snapshot?.status;
    _statusLabel = snapshot?.statusLabel;
    _canSaveArtifact = snapshot?.canSaveArtifact ?? false;
    _artifactSaved = snapshot?.artifactSaved ?? false;
    _scheduleRefresh(snapshot?.nextUpdateAt);
    widget.listenable.addListener(_sourceChanged);
    _scroll.addListener(_scheduleScrollState);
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
    if (_refreshFrame case final id?) {
      WidgetsBinding.instance.cancelFrameCallbackWithId(id);
    }
    _scroll.dispose();
    super.dispose();
  }

  void _sourceChanged() {
    if (_refreshFrame != null) return;
    _refreshFrame = WidgetsBinding.instance.scheduleFrameCallback((_) {
      _refreshFrame = null;
      if (!mounted) return;
      final snapshot = widget.readSnapshot();
      _scheduleRefresh(snapshot?.nextUpdateAt);
      final nextText = snapshot?.text ?? _text;
      final nextStatus = snapshot?.status;
      final nextStatusLabel = snapshot?.statusLabel;
      final nextCanSave = snapshot?.canSaveArtifact ?? false;
      final nextArtifactSaved = snapshot?.artifactSaved ?? false;
      if (nextText == _text &&
          nextStatus == _status &&
          nextStatusLabel == _statusLabel &&
          nextCanSave == _canSaveArtifact &&
          nextArtifactSaved == _artifactSaved) {
        return;
      }
      if (nextText != _text || nextStatus != _status) {
        _followBottomAfterLayout();
      }
      setState(() {
        _text = nextText;
        _status = nextStatus;
        _statusLabel = nextStatusLabel;
        _canSaveArtifact = nextCanSave;
        _artifactSaved = nextArtifactSaved;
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
    final position = _position;
    if (_followQueued ||
        _hasSelection ||
        position == null ||
        position.isScrollingNotifier.value ||
        position.extentAfter > _endTolerance) {
      return;
    }
    final previousOffset = position.pixels;
    final previousView = _view;
    _followQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _followQueued = false;
      if (!mounted || _position != position || _view != previousView) {
        return;
      }
      if (_hasSelection ||
          position.isScrollingNotifier.value ||
          (position.pixels - previousOffset).abs() > _endTolerance ||
          position.extentAfter <= 0.5) {
        return;
      }
      _scroll.jumpTo(position.maxScrollExtent);
    });
  }

  void _scheduleScrollState() {
    if (_scrollStateQueued) return;
    _scrollStateQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scrollStateQueued = false;
      if (!mounted) return;
      final canJump = (_position?.extentAfter ?? 0) > _endTolerance;
      if (_canJumpToLatest != canJump) {
        setState(() => _canJumpToLatest = canJump);
      }
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  Future<void> _jumpToLatest() async {
    final position = _position;
    if (position == null) return;
    _selection.currentState?.selectableRegion.clearSelection();
    final currentView = _view;
    final target = position.maxScrollExtent;
    final motion = OxMotionScope.of(context);
    final duration = motion.scale(OxMotionSpec.moveDuration);
    if (duration > Duration.zero &&
        position.extentAfter < position.viewportDimension * 2) {
      await position.animateTo(
        target,
        duration: duration,
        curve: OxMotionSpec.moveCurve,
      );
      if (!mounted ||
          _position != position ||
          _view != currentView ||
          position.isScrollingNotifier.value ||
          (position.pixels < target - _endTolerance &&
              position.extentAfter > _endTolerance)) {
        return;
      }
    }
    if (position.extentAfter > 0.5) {
      position.jumpTo(position.maxScrollExtent);
    }
  }

  void _toggleSource() {
    final position = _position;
    final nextView = _showSource ? _MarkdownView.preview : _MarkdownView.source;
    if (position != null) _readingOffsets[_view] = position.pixels;
    final wasScrollable = position != null && position.maxScrollExtent > 0;
    final follow = wasScrollable && position.extentAfter <= _endTolerance;
    final progress = wasScrollable
        ? position.pixels / position.maxScrollExtent
        : 0.0;
    _selection.currentState?.selectableRegion.clearSelection();
    setState(() => _view = nextView);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _view != nextView) return;
      final updated = _position;
      if (updated == null) return;
      final target = follow
          ? updated.maxScrollExtent
          : _readingOffsets[nextView] ?? progress * updated.maxScrollExtent;
      final offset = target.clamp(
        updated.minScrollExtent,
        updated.maxScrollExtent,
      );
      if ((updated.pixels - offset).abs() > 0.5) updated.jumpTo(offset);
    });
  }

  Future<void> _saveArtifact() async {
    if (_saving || !_canSaveArtifact || _artifactSaved) return;
    final markdown = _text;
    setState(() => _saving = true);
    try {
      await widget.onSaveArtifact!(markdown);
      if (!mounted) return;
      OxToast.show(context, '已保存到文件工作区的作品', tone: OxToastTone.success);
    } on FormatException catch (error) {
      if (mounted) OxToast.show(context, error.message);
    } catch (_) {
      if (mounted) OxToast.show(context, '无法保存作品，请检查存储空间后重试');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final generating = _status == OxLiveMarkdownStatus.generating;
    final empty = _text.trim().isEmpty;
    final canOpenArtifact = _artifactSaved && widget.onOpenArtifact != null;
    final statusLabel =
        _statusLabel ??
        switch (_status) {
          OxLiveMarkdownStatus.generating => '生成中',
          OxLiveMarkdownStatus.waitingForApproval => '等待工具确认',
          OxLiveMarkdownStatus.done => '生成完成',
          OxLiveMarkdownStatus.interrupted => '已停止生成',
          OxLiveMarkdownStatus.failed => '生成失败',
          null => '原消息已不可用',
        };
    final onTapLink = widget.onTapLink;
    final viewLabel = _showSource ? '查看排版预览' : '查看 Markdown 原文';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Semantics(
                liveRegion: true,
                child: Text(
                  canOpenArtifact ? '作品已保存' : statusLabel,
                  style: t.typography.label.copyWith(
                    color: switch (_status) {
                      OxLiveMarkdownStatus.generating => c.brandPrimary,
                      OxLiveMarkdownStatus.waitingForApproval => c.statusWarning,
                      OxLiveMarkdownStatus.failed => c.statusError,
                      _ => c.contentSecondary,
                    },
                  ),
                ),
              ),
            ),
            SizedBox.square(
              dimension: 44,
              child: _canJumpToLatest
                  ? OxIconButton(
                      icon: Icons.vertical_align_bottom_rounded,
                      semanticLabel: '回到最新',
                      tooltip: '回到最新',
                      color: c.contentSecondary,
                      onPressed: _jumpToLatest,
                    )
                  : null,
            ),
            SizedBox.square(
              dimension: 44,
              child: empty
                  ? null
                  : OxIconButton(
                      icon: _showSource
                          ? Icons.article_outlined
                          : Icons.code_rounded,
                      semanticLabel: viewLabel,
                      tooltip: viewLabel,
                      selected: _showSource,
                      color: _showSource ? c.brandPrimary : c.contentSecondary,
                      onPressed: _toggleSource,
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
            if (canOpenArtifact)
              OxIconButton(
                icon: Icons.folder_open_outlined,
                semanticLabel: '查看已保存作品',
                tooltip: '查看已保存作品',
                selected: true,
                onPressed: () => widget.onOpenArtifact!(context, _text),
              )
            else if (_canSaveArtifact && !empty && widget.onSaveArtifact != null)
              OxIconButton(
                icon: Icons.inventory_2_outlined,
                semanticLabel: '保存为作品',
                tooltip: '保存为作品',
                onPressed: _saving ? null : _saveArtifact,
              ),
          ],
        ),
        Divider(height: 1, color: c.borderSubtle),
        Expanded(
          child: NotificationListener<ScrollMetricsNotification>(
            onNotification: (notice) {
              if (notice.depth == 0) _scheduleScrollState();
              return false;
            },
            child: SingleChildScrollView(
              controller: _scroll,
              padding: EdgeInsets.symmetric(vertical: t.spacing.md),
              child: empty
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          generating ? '等待正文' : '暂无正文',
                          style: t.typography.bodyMuted,
                        ),
                        if (generating) ...[
                          SizedBox(height: t.spacing.md),
                          const OxSkeletonText(),
                        ],
                      ],
                    )
                  : SelectionArea(
                      key: _selection,
                      onSelectionChanged: (content) {
                        _hasSelection = content?.plainText.isNotEmpty ?? false;
                      },
                      child: _showSource
                          ? Text(
                              _text,
                              style: t.typography.mono.copyWith(
                                color: c.contentPrimary,
                              ),
                            )
                          : OxEditorialMarkdown(
                              text: _text,
                              streaming: generating,
                              theme: buildOxReplyMarkdownTheme(t),
                              wrapPlanBlock: widget.showPlanBlocks
                                  ? (body, _) => OxPlanBlock(body)
                                  : null,
                              buildPlanQuestionnaire: widget.showPlanBlocks
                                  ? (questions) => OxPlanAskCard(
                                      questions: questions,
                                      streaming: generating,
                                    )
                                  : null,
                              canOpenLink: widget.canOpenLink,
                              onTapLink: onTapLink == null
                                  ? null
                                  : (target) => onTapLink(context, target),
                            ),
                    ),
            ),
          ),
        ),
      ],
    );
  }
}
