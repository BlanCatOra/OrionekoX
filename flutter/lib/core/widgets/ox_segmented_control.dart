import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/physics.dart';
import 'package:flutter/rendering.dart'
    show RenderAbstractViewport, ScrollDirection;
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/widgets/ox_horizontal_scroll_fade.dart';
import 'package:orionekox/core/widgets/ox_keyboard_action.dart';
import 'package:orionekox/core/widgets/ox_list_tile.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';

/// 分段控件单项定义。
@immutable
class OxSegmentItem<T> {
  const OxSegmentItem({
    required this.value,
    required this.label,
    this.icon,
  });

  final T value;
  final String label;
  final IconData? icon;
}

/// 统一带液态导航指示器（[OxLiquidIndicator]）的分段切换控件。
///
/// 切换时滑块先沿运动方向拉伸最多 40%，随后收缩并带约 8% 回弹（320ms 连续动作）；
/// 选项超过 4 项或窄屏大字号下自动降级为等高圆角胶囊组，保证零溢出。
class OxSegmentedControl<T> extends StatelessWidget {
  const OxSegmentedControl({
    super.key,
    required this.items,
    required this.selectedValue,
    required this.onChanged,
    this.allowSlidingBar = true,
    this.stackWhenNarrow = false,
  });

  final List<OxSegmentItem<T>> items;
  final T selectedValue;
  final ValueChanged<T> onChanged;
  final bool allowSlidingBar;

  /// 并列的表单选项在宽度不足时改为等宽列表。
  final bool stackWhenNarrow;

  int get _activeIndex {
    final idx = items.indexWhere((element) => element.value == selectedValue);
    return idx >= 0 ? idx : 0;
  }

  bool _canFitSlidingBar(
    BuildContext context,
    OxThemeTokens t,
    double maxWidth,
  ) {
    if (!allowSlidingBar ||
        items.isEmpty ||
        items.length > 5 ||
        !maxWidth.isFinite) {
      return false;
    }
    final double innerPad = 8.0 + t.components.borderThin * 2;
    final double slotWidth = (maxWidth - innerPad) / items.length;
    if (slotWidth < 56.0) return false;

    final TextScaler scaler = MediaQuery.textScalerOf(context);
    final TextDirection dir = Directionality.of(context);
    final double bodySize = t.typography.body.fontSize ?? 15.0;
    final double probeFontSize = (bodySize * 0.87).clamp(11.5, 19.0);
    final TextStyle probeStyle = t.typography.body.copyWith(
      fontSize: probeFontSize,
      fontWeight: FontWeight.w600,
    );

    for (final item in items) {
      final painter = TextPainter(
        text: TextSpan(text: item.label, style: probeStyle),
        maxLines: 1,
        textScaler: scaler,
        textDirection: dir,
      )..layout();
      final double needed = painter.width + (item.icon != null ? 24.0 : 14.0);
      final fits = needed <= slotWidth && painter.height <= 37.0;
      painter.dispose();
      if (!fits) return false;
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();
    final t = OxThemeScope.of(context);

    return LayoutBuilder(
      builder: (context, constraints) {
        if (_canFitSlidingBar(context, t, constraints.maxWidth)) {
          return _buildSlidingBar(context, t, constraints.maxWidth);
        }
        if (stackWhenNarrow && constraints.hasBoundedWidth) {
          final motion = OxMotionScope.of(context);
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (final (index, item) in items.indexed)
              OxListTile(
                key: ValueKey(item.value),
                title: item.label,
                wrapTitle: true,
                selected: selectedValue == item.value,
                horizontalPadding: t.spacing.sm,
                showDivider: index + 1 < items.length,
                leading: Icon(
                  selectedValue == item.value ? Icons.radio_button_checked : Icons.radio_button_unchecked,
                  size: 18,
                  color: selectedValue == item.value ? t.colors.brandPrimary : t.colors.inkMuted,
                ),
                onTap: () {
                  if (selectedValue == item.value) return;
                  OxHaptics.trigger(OxHapticKind.select, enabled: motion.hapticsEnabled);
                  onChanged(item.value);
                },
              ),
          ]);
        }
        return OxChoiceChipGroup<T>(
          items: items,
          selectedValue: selectedValue,
          onChanged: onChanged,
        );
      },
    );
  }

  Widget _buildSlidingBar(
    BuildContext context,
    OxThemeTokens t,
    double totalWidth,
  ) {
    final c = t.colors;
    final motion = OxMotionScope.of(context);
    final int count = items.length;
    const double trackPad = 4.0;
    const double visualTrackH = 37.0;
    final double borderW = t.components.borderThin;
    final double innerW =
        math.max(0.0, totalWidth - trackPad * 2 - borderW * 2);
    final double slotW = innerW / count;

    final isDark = t.brightness == Brightness.dark;
    final isTerminal = t.id == 'terminal_mono';
    final outerRadius = t.radius.controlBorderRadius.topLeft.x;
    final innerRadius = math.max(4.0, outerRadius - trackPad);
    return Semantics(
      container: true,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44.0),
        child: Center(
          child: Container(
            width: totalWidth,
            height: visualTrackH + trackPad * 2 + borderW * 2,
            padding: const EdgeInsets.symmetric(horizontal: trackPad),
            decoration: BoxDecoration(
              color: isDark
                  ? c.surfaceMuted
                  : Color.lerp(c.surfaceMuted, c.contentPrimary, 0.068)!,
              borderRadius: BorderRadius.circular(outerRadius),
              border: Border.all(
                color: c.borderStrong.withValues(alpha: isDark ? 0.34 : 0.16),
                width: borderW,
              ),
            ),
            child: Stack(
              children: <Widget>[
                OxLiquidIndicator(
                  targetStart: _activeIndex.toDouble(),
                  baseExtent: 1,
                  maxBound: count.toDouble(),
                  builder: (context, span) {
                    return PositionedDirectional(
                      start: span.start * slotW,
                      top: trackPad,
                      bottom: trackPad,
                      width: span.extent * slotW,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: isDark
                              ? (isTerminal
                                  ? c.brandPrimary.withValues(alpha: 0.18)
                                  : Color.lerp(
                                      c.surfaceElevated,
                                      c.brandPrimary,
                                      0.14,
                                    )!)
                              : c.surfaceElevated,
                          borderRadius: BorderRadius.circular(innerRadius),
                          border: Border.all(
                            color: isDark
                                ? (isTerminal
                                    ? c.brandPrimary.withValues(alpha: 0.82)
                                    : c.accentInk.withValues(alpha: 0.72))
                                : c.borderStrong.withValues(alpha: 0.24),
                            width: isDark ? 1.25 : 0.75,
                          ),
                          boxShadow: isDark
                              ? <BoxShadow>[
                                  BoxShadow(
                                    color: c.brandPrimary.withValues(alpha: 0.18),
                                    blurRadius: 8,
                                    offset: const Offset(0, 1),
                                  ),
                                ]
                              : <BoxShadow>[
                                  BoxShadow(
                                    color: const Color(0x1C000000),
                                    blurRadius: 6,
                                    offset: const Offset(0, 1.5),
                                  ),
                                ],
                        ),
                      ),
                    );
                  },
                ),
                Row(
                  children: <Widget>[
                    for (final item in items)
                      Expanded(
                        child: _SegmentSlotButton(
                          label: item.label,
                          icon: item.icon,
                          selected: item.value == selectedValue,
                          onTap: () {
                            if (item.value == selectedValue) return;
                            OxHaptics.trigger(
                              OxHapticKind.select,
                              enabled: motion.hapticsEnabled,
                            );
                            onChanged(item.value);
                          },
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SegmentSlotButton extends StatelessWidget {
  const _SegmentSlotButton({
    required this.label,
    required this.selected,
    required this.onTap,
    this.icon,
  });

  final String label;
  final IconData? icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final control = Semantics(
      button: true,
      selected: selected,
      label: label,
      onTap: onTap,
      child: ExcludeSemantics(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  if (icon != null) ...<Widget>[
                    Icon(
                      icon,
                      size: 14,
                      color: selected ? c.brandPrimary : c.contentSecondary,
                    ),
                    const SizedBox(width: 4),
                  ],
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: t.typography.body.copyWith(
                        fontSize: ((t.typography.body.fontSize ?? 15.0) * 0.87)
                            .clamp(11.5, 19.0),
                        height: 1.2,
                        fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                        color: selected ? c.contentPrimary : c.contentSecondary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    return OxKeyboardAction(onActivate: onTap, child: control);
  }
}

/// 多项单选胶囊组（用于协议列表、模型标签、Agent 选择等超过 4 项或需自适应换行的场景）。
class OxChoiceChipGroup<T> extends StatefulWidget {
  const OxChoiceChipGroup({
    super.key,
    required this.items,
    required this.selectedValue,
    required this.onChanged,
    this.trailing,
    this.scrollable = false,
    this.compact = false,
    this.fadeRightEdge = true,
  });

  final List<OxSegmentItem<T>> items;
  final T selectedValue;
  final ValueChanged<T> onChanged;
  final Widget? trailing;
  final bool scrollable;
  final bool compact;
  final bool fadeRightEdge;

  @override
  State<OxChoiceChipGroup<T>> createState() => _OxChoiceChipGroupState<T>();
}

class _OxChoiceChipGroupState<T> extends State<OxChoiceChipGroup<T>> {
  final ScrollController _scrollCtrl = ScrollController();
  BuildContext? _selectedChip;
  bool _revealScheduled = false;

  @override
  void didUpdateWidget(covariant OxChoiceChipGroup<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.scrollable && oldWidget.selectedValue != widget.selectedValue) {
      _scheduleReveal();
    }
  }

  @override
  void dispose() {
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _scheduleReveal() {
    if (_revealScheduled) return;
    _revealScheduled = true;
    final binding = WidgetsBinding.instance;
    binding.addPostFrameCallback((_) {
      _revealScheduled = false;
      if (mounted && widget.scrollable) _revealSelectedChip();
    });
    binding.ensureVisualUpdate();
  }

  void _revealSelectedChip() {
    final chip = _selectedChip;
    if (chip == null || !chip.mounted || !_scrollCtrl.hasClients) return;
    final position = _scrollCtrl.position;
    if (!position.hasContentDimensions ||
        position.userScrollDirection != ScrollDirection.idle) {
      return;
    }
    final target = chip.findRenderObject()!;
    final viewport = RenderAbstractViewport.of(target);
    final start = viewport.getOffsetToReveal(target, 0).offset;
    final end = viewport.getOffsetToReveal(target, 1).offset;
    final fadeWidth = widget.fadeRightEdge
        ? math.min(18.0, position.viewportDimension / 4)
        : 0.0;
    final freeWidth = start - end;
    // 先给胶囊留出空间，超宽项从文字起始端显示。
    final inset = freeWidth >= 0
        ? math.min(fadeWidth, freeWidth / 2)
        : fadeWidth;
    final upper = start - inset;
    final lower = math.min(end + inset, upper);
    final offset = position.pixels
        .clamp(lower, upper)
        .clamp(position.minScrollExtent, position.maxScrollExtent)
        .toDouble();
    final alreadyVisible = offset == position.pixels;
    if (alreadyVisible && !position.isScrollingNotifier.value) return;

    final duration = OxMotionScope.of(context)
        .scale(OxMotionSpec.microDuration);
    if (alreadyVisible || duration == Duration.zero) {
      position.jumpTo(offset);
    } else {
      unawaited(
        position.animateTo(
          offset,
          duration: duration,
          curve: OxMotionSpec.standardCurve,
        ),
      );
    }
  }

  Widget _buildChip(OxSegmentItem<T> item) {
    final selected = item.value == widget.selectedValue;
    final chip = _ChoiceChipItem(
      label: item.label,
      icon: item.icon,
      selected: selected,
      compact: widget.compact,
      onTap: () {
        if (selected && widget.scrollable) _scheduleReveal();
        widget.onChanged(item.value);
      },
    );
    if (!widget.scrollable) return chip;
    return Builder(
      builder: (context) {
        if (selected) _selectedChip ??= context;
        return chip;
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;

    _selectedChip = null;
    final chips = <Widget>[
      for (final item in widget.items) _buildChip(item),
      ?widget.trailing,
    ];

    if (widget.scrollable) {
      final scrollView = SingleChildScrollView(
        controller: _scrollCtrl,
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 2),
        child: Row(
          children: <Widget>[
            for (var i = 0; i < chips.length; i++) ...<Widget>[
              if (i > 0) SizedBox(width: widget.compact ? 5 : 6),
              chips[i],
            ],
          ],
        ),
      );
      return widget.fadeRightEdge
          ? OxHorizontalScrollFade(controller: _scrollCtrl, child: scrollView)
          : scrollView;
    }

    return Wrap(
      spacing: sp.sm,
      runSpacing: sp.sm,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: chips,
    );
  }
}

class _ChoiceChipItem extends StatefulWidget {
  const _ChoiceChipItem({
    required this.label,
    required this.selected,
    required this.onTap,
    this.icon,
    this.compact = false,
  });

  final String label;
  final IconData? icon;
  final bool selected;
  final bool compact;
  final VoidCallback onTap;

  @override
  State<_ChoiceChipItem> createState() => _ChoiceChipItemState();
}

class _ChoiceChipItemState extends State<_ChoiceChipItem>
    with SingleTickerProviderStateMixin {
  late final AnimationController _scaleCtrl;

  @override
  void initState() {
    super.initState();
    _scaleCtrl = AnimationController.unbounded(vsync: this, value: 1.0);
  }

  @override
  void dispose() {
    _scaleCtrl.dispose();
    super.dispose();
  }

  void _pressDown(OxMotionConfig motion) {
    if (!motion.physicsEnabled) return;
    _scaleCtrl.animateTo(
      0.965,
      duration: motion.microDuration,
      curve: OxMotionSpec.microCurve,
    );
  }

  void _release(OxMotionConfig motion) {
    if (!motion.physicsEnabled) {
      _scaleCtrl.value = 1.0;
      return;
    }
    _scaleCtrl.animateWith(
      SpringSimulation(OxMotionSpec.tactileSpring, _scaleCtrl.value, 1.0, 0.5),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final motion = OxMotionScope.of(context);

    final isDark = t.brightness == Brightness.dark;
    final bg = widget.selected
        ? (isDark ? c.brandPrimary : c.contentPrimary)
        : (isDark ? c.surfaceSubtle : c.surfaceElevated);
    final borderColor = widget.selected
        ? (isDark ? c.brandPrimary : c.contentPrimary)
        : c.borderStrong.withValues(alpha: isDark ? 0.34 : 0.42);
    final fg = widget.selected
        ? (isDark ? c.accentOn : c.surface)
        : c.contentPrimary;

    void press() {
      OxHaptics.trigger(OxHapticKind.select, enabled: motion.hapticsEnabled);
      widget.onTap();
    }

    final control = Semantics(
      button: true,
      selected: widget.selected,
      label: widget.label,
      onTap: press,
      child: ExcludeSemantics(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) => _pressDown(motion),
          onTapUp: (_) => _release(motion),
          onTapCancel: () => _release(motion),
          onTap: press,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44.0),
            child: Center(
              widthFactor: 1.0,
              child: AnimatedBuilder(
                animation: _scaleCtrl,
                builder: (context, child) {
                  final s = motion.physicsEnabled
                      ? _scaleCtrl.value.clamp(0.92, 1.06)
                      : 1.0;
                  if ((s - 1.0).abs() < 0.0005) return child!;
                  return Transform.scale(scale: s, child: child);
                },
                child: AnimatedContainer(
                  duration: motion.microDuration,
                  curve: OxMotionSpec.microCurve,
                  constraints: BoxConstraints(
                    minHeight: widget.compact ? 34.0 : 36.0,
                  ),
                  padding: EdgeInsets.symmetric(
                    horizontal: widget.compact ? 9.5 : 12.0,
                    vertical: widget.compact ? 6.0 : 7.0,
                  ),
                  decoration: BoxDecoration(
                    color: bg,
                    borderRadius: t.radius.controlBorderRadius,
                    border: Border.all(
                      color: borderColor,
                      width: t.components.borderThin,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      if (widget.icon != null) ...<Widget>[
                        Icon(widget.icon, size: 14, color: fg),
                        const SizedBox(width: 5),
                      ],
                      Flexible(
                        child: Text(
                          widget.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: t.typography.body.copyWith(
                            fontSize: ((t.typography.body.fontSize ?? 15.0) *
                                    (widget.compact ? 0.82 : 0.87))
                                .clamp(11.0, 19.0),
                            height: 1.25,
                            fontWeight: widget.selected
                                ? FontWeight.w600
                                : FontWeight.w500,
                            color: fg,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    return OxKeyboardAction(onActivate: press, child: control);
  }
}
