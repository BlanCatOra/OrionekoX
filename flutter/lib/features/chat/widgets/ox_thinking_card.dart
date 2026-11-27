import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

/// 深度思考过程卡片。
///
/// - 流式思考中：展示温和呼吸脉动光点、实时计时（`深度思考中 · 2.4s`）与最新两行推理预览。
/// - 思考完成后：提供 ≥44dp 舒适触控热区的折叠胶囊（保留「思考过程 · 展开 / 收起」语义与字数计量），
///   展开后以编辑感左侧细竖线呈现完整思考内容，并内置一键复制反馈按钮。
class OxThinkingCard extends StatefulWidget {
  const OxThinkingCard({
    super.key,
    required this.thinkingText,
    required this.expanded,
    required this.onToggle,
    this.isStreamingThinking = false,
  });

  final String thinkingText;
  final bool expanded;
  final VoidCallback onToggle;

  /// 为 true 表示当前消息正处于流式思考阶段（尚未进入正文或仍在持续输出思考流）。
  final bool isStreamingThinking;

  @override
  State<OxThinkingCard> createState() => _OxThinkingCardState();
}

class _OxThinkingCardState extends State<OxThinkingCard>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final AnimationController _pulseCtrl;
  Timer? _elapsedTimer;
  final _phaseTime = Stopwatch();
  int? _characterCount;
  double _elapsedSeconds = 0.0;
  late String _snippet;

  @override
  void initState() {
    super.initState();
    _snippet = _previewSnippet(widget.thinkingText);
    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    );
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncLiveTracking();
  }

  @override
  void didUpdateWidget(covariant OxThinkingCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.thinkingText != oldWidget.thinkingText) {
      _characterCount = null;
      _snippet = _previewSnippet(widget.thinkingText);
    }
    if (widget.isStreamingThinking != oldWidget.isStreamingThinking) {
      _syncLiveTracking();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _syncLiveTracking();
  }

  void _syncLiveTracking() {
    final motion = OxMotionScope.of(context);
    final state = WidgetsBinding.instance.lifecycleState;
    final onScreen =
        TickerMode.valuesOf(context).enabled &&
        (state == null ||
            state == AppLifecycleState.resumed ||
            state == AppLifecycleState.inactive);
    if (widget.isStreamingThinking && !_phaseTime.isRunning) {
      _phaseTime.start();
      _elapsedSeconds = 0;
    } else if (!widget.isStreamingThinking) {
      _phaseTime..stop()..reset();
    }
    if (!widget.isStreamingThinking || !onScreen) {
      _stopLiveTracking();
      return;
    }
    _elapsedTimer ??= Timer.periodic(const Duration(milliseconds: 250), (_) {
      final elapsed = _phaseTime.elapsedMilliseconds / 1000;
      setState(() => _elapsedSeconds = elapsed);
    });
    if (motion.physicsEnabled) {
      if (!_pulseCtrl.isAnimating) {
        _pulseCtrl.repeat(reverse: true);
      }
    } else if (_pulseCtrl.isAnimating) {
      _pulseCtrl.stop();
    }
  }

  void _stopLiveTracking() {
    _elapsedTimer?.cancel();
    _elapsedTimer = null;
    if (_pulseCtrl.isAnimating) {
      _pulseCtrl.stop();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _elapsedTimer?.cancel();
    _pulseCtrl.dispose();
    super.dispose();
  }

  String _previewSnippet(String text) {
    final tail = text.characters.takeLast(120).toString();
    final cleaned = tail.replaceAll(RegExp(r'\s+'), ' ').trim();
    return tail.length == text.length ? cleaned : '…$cleaned';
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final motion = OxMotionScope.of(context);
    final isDark = t.brightness == Brightness.dark;

    final bodySize = t.typography.body.fontSize ?? 15.0;
    final labelFontSize = (bodySize * 0.84).clamp(11.5, 18.0);
    final metaFontSize = (bodySize * 0.76).clamp(10.5, 16.0);
    final reasoningFontSize = (bodySize * 0.88).clamp(12.0, 20.0);

    final charCount = widget.isStreamingThinking && !widget.expanded ? 0
        : (_characterCount ??= widget.thinkingText.trim().characters.length);
    final headerText = widget.isStreamingThinking
        ? '深度思考中'
        : (widget.expanded ? '思考过程 · 收起' : '思考过程 · 展开');
    final durationLabel = _elapsedSeconds >= 0.1
        ? '${_elapsedSeconds.toStringAsFixed(1)}s'
        : '';
    final metaParts = <String>[
      if (widget.isStreamingThinking && durationLabel.isNotEmpty) durationLabel,
      if (charCount > 0) '$charCount 字',
    ];
    final borderColor = widget.isStreamingThinking
        ? c.brandPrimary.withValues(alpha: isDark ? 0.50 : 0.38)
        : (widget.expanded ? c.borderStrong : c.borderDefault);
    final surfaceBg = widget.isStreamingThinking
        ? c.surfaceTinted.withValues(alpha: isDark ? 0.55 : 0.78)
        : (widget.expanded ? c.surfaceElevated : c.surfaceSubtle);

    return AnimatedContainer(
      duration: motion.scale(OxMotionSpec.microDuration),
      curve: OxMotionSpec.microCurve,
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: surfaceBg,
        borderRadius: t.radius.controlBorderRadius,
        border: Border.all(color: borderColor, width: t.components.borderThin),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Semantics(
            button: true,
            expanded: widget.expanded,
            label: headerText,
            child: InkWell(
              onTap: () {
                OxHaptics.trigger(
                  OxHapticKind.select,
                  enabled: motion.hapticsEnabled,
                );
                widget.onToggle();
              },
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 44.0),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  child: Row(
                    children: <Widget>[
                      _buildLeadingGlyph(c, motion),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              headerText,
                              style: t.typography.label.copyWith(
                                fontSize: labelFontSize,
                                fontWeight: FontWeight.w600,
                                color: widget.isStreamingThinking
                                    ? c.accentInk
                                    : c.contentPrimary,
                              ),
                            ),
                            if (metaParts.isNotEmpty)
                              Wrap(
                                spacing: 8,
                                runSpacing: 2,
                                children: [
                                  for (final label in metaParts)
                                    Text(
                                      label,
                                      style: t.typography.mono.copyWith(
                                        fontSize: metaFontSize,
                                        color: c.contentSecondary,
                                        fontFeatures: const [
                                          FontFeature.tabularFigures(),
                                        ],
                                      ),
                                    ),
                                ],
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 4),
                      AnimatedRotation(
                        turns: widget.expanded ? 0.25 : 0.0,
                        duration: motion.scale(
                          OxMotionSpec.expandCollapseDuration,
                        ),
                        curve: OxMotionSpec.microCurve,
                        child: Icon(
                          Icons.chevron_right_rounded,
                          size: 17,
                          color: c.contentSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (widget.thinkingText.trim().isNotEmpty)
            OxCollapsible(
              expanded: widget.isStreamingThinking && !widget.expanded,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
                child: Text(
                  _snippet,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: t.typography.bodyMuted.copyWith(
                    fontSize: (reasoningFontSize * 0.94).clamp(11.5, 18.0),
                    height: 1.5,
                    color: c.contentSecondary.withValues(alpha: 0.86),
                  ),
                ),
              ),
            ),
          OxCollapsible(
            expanded: widget.expanded,
            child: Container(
              width: double.infinity,
              decoration: BoxDecoration(
                color: isDark
                    ? c.surface.withValues(alpha: 0.72)
                    : c.canvas.withValues(alpha: 0.55),
                border: Border(
                  top: BorderSide(
                    color: c.borderSubtle,
                    width: t.components.borderThin,
                  ),
                ),
              ),
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Container(
                    padding: const EdgeInsets.only(left: 10),
                    decoration: BoxDecoration(
                      border: Border(
                        left: BorderSide(
                          color: c.brandPrimary.withValues(alpha: 0.45),
                          width: 2.0,
                        ),
                      ),
                    ),
                    child: SelectableText(
                      widget.thinkingText,
                      style: t.typography.bodyMuted.copyWith(
                        fontSize: reasoningFontSize,
                        height: 1.62,
                        color: c.contentSecondary,
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    alignment: WrapAlignment.end,
                    spacing: 4,
                    runSpacing: 4,
                    children: <Widget>[
                      if (charCount > 180) ...<Widget>[
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () =>
                              _openFullReadingSheet(context, charCount),
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(minHeight: 44),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 6,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: <Widget>[
                                  Icon(
                                    Icons.open_in_full_rounded,
                                    size: 13.5,
                                    color: c.contentSecondary,
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    '全屏阅读',
                                    style: t.typography.label.copyWith(
                                      fontSize: metaFontSize,
                                      color: c.contentSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                      OxCopyFeedbackButton.clipboard(
                        textToCopy: widget.thinkingText,
                        semanticLabel: '复制思考过程',
                        copiedLabel: '已复制思考',
                        badgeBackgroundColor: c.contentPrimary,
                        badgeTextColor: c.surface,
                        idleIcon: ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 44),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                Icon(
                                  Icons.content_copy_rounded,
                                  size: 13.5,
                                  color: c.contentSecondary,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  '复制思考',
                                  style: t.typography.label.copyWith(
                                    fontSize: metaFontSize,
                                    color: c.contentSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        copiedIcon: ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 44),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                Icon(
                                  Icons.check_rounded,
                                  size: 13.5,
                                  color: c.statusSuccess,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  '已复制',
                                  style: t.typography.label.copyWith(
                                    fontSize: metaFontSize,
                                    color: c.statusSuccess,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _openFullReadingSheet(BuildContext context, int charCount) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    OxSheet.show<void>(
      context,
      title: '完整思考过程（$charCount 字）',
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 500),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: c.surfaceSubtle,
                  borderRadius: BorderRadius.circular(t.radius.sm),
                  border: Border(
                    left: BorderSide(color: c.brandPrimary, width: 2.5),
                  ),
                ),
                child: SelectableText(
                  widget.thinkingText,
                  style: t.typography.body.copyWith(
                    height: 1.65,
                    color: c.contentPrimary,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              OxButton(
                label: '复制完整思考过程',
                icon: Icons.copy_rounded,
                tone: OxButtonTone.secondary,
                expanded: true,
                onPressed: () {
                  unawaited(
                    Clipboard.setData(ClipboardData(text: widget.thinkingText)),
                  );
                  OxToast.show(context, '已复制完整思考过程', tone: OxToastTone.success);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildLeadingGlyph(OxColorTokens c, OxMotionConfig motion) {
    if (!widget.isStreamingThinking) {
      return Icon(
        Icons.auto_awesome_outlined,
        size: 16,
        color: widget.expanded ? c.brandPrimary : c.contentSecondary,
      );
    }
    if (!motion.physicsEnabled) {
      return SizedBox.square(
        dimension: 16,
        child: Center(
          child: DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: c.brandPrimary,
            ),
            child: const SizedBox.square(dimension: 8),
          ),
        ),
      );
    }
    return AnimatedBuilder(
      animation: _pulseCtrl,
      builder: (_, _) {
        final v = _pulseCtrl.value;
        final scale = 0.85 + 0.30 * v;
        final alpha = 0.50 + 0.50 * v;
        return SizedBox(
          width: 16,
          height: 16,
          child: Center(
            child: Transform.scale(
              scale: scale,
              child: Container(
                width: 8.5,
                height: 8.5,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: c.brandPrimary.withValues(alpha: alpha),
                  boxShadow: <BoxShadow>[
                    BoxShadow(
                      color: c.brandPrimary.withValues(alpha: 0.35 * v),
                      blurRadius: 6,
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
