import 'dart:math' as math;

import 'package:flutter/physics.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/widgets/ox_keyboard_action.dart';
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
  });

  final List<OxSegmentItem<T>> items;
  final T selectedValue;
  final ValueChanged<T> onChanged;
  final bool allowSlidingBar;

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
    const double innerPad = 6.0;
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
      painter.dispose();
      if (needed > slotWidth) return false;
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
    final double targetStart = _activeIndex * slotW;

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
                  targetStart: targetStart,
                  baseExtent: slotW,
                  minBound: 0.0,
                  maxBound: innerW,
                  builder: (context, span) {
                    return Positioned(
                      left: span.start,
                      top: trackPad,
                      bottom: trackPad,
                      width: span.extent,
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
  bool _canScrollLeft = false;
  bool _canScrollRight = false;

  @override
  void initState() {
    super.initState();
    _scrollCtrl.addListener(_syncFade);
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncFade());
  }

  @override
  void didUpdateWidget(covariant OxChoiceChipGroup<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.items.length != widget.items.length ||
        oldWidget.scrollable != widget.scrollable) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _syncFade());
    }
  }

  @override
  void dispose() {
    _scrollCtrl.removeListener(_syncFade);
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _syncFade() {
    if (!mounted || !_scrollCtrl.hasClients) return;
    final pos = _scrollCtrl.position;
    final nextLeft = pos.pixels > 2.0;
    final nextRight = pos.maxScrollExtent > 2.0 &&
        pos.pixels < pos.maxScrollExtent - 2.0;
    if (nextLeft != _canScrollLeft || nextRight != _canScrollRight) {
      setState(() {
        _canScrollLeft = nextLeft;
        _canScrollRight = nextRight;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final sp = t.spacing;

    final chips = <Widget>[
      for (final item in widget.items)
        _ChoiceChipItem(
          label: item.label,
          icon: item.icon,
          selected: item.value == widget.selectedValue,
          compact: widget.compact,
          onTap: () => widget.onChanged(item.value),
        ),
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
      if (!widget.fadeRightEdge || (!_canScrollLeft && !_canScrollRight)) {
        return scrollView;
      }
      return Stack(
        children: <Widget>[
          scrollView,
          if (_canScrollLeft)
            Positioned(
              top: 0,
              bottom: 0,
              left: 0,
              width: 36,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.centerRight,
                      end: Alignment.centerLeft,
                      colors: <Color>[
                        c.canvas.withValues(alpha: 0.0),
                        c.canvas.withValues(alpha: 0.85),
                        c.canvas,
                      ],
                      stops: const <double>[0.0, 0.58, 1.0],
                    ),
                  ),
                ),
              ),
            ),
          if (_canScrollRight)
            Positioned(
              top: 0,
              bottom: 0,
              right: 0,
              width: 44,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.centerLeft,
                      end: Alignment.centerRight,
                      colors: <Color>[
                        c.canvas.withValues(alpha: 0.0),
                        c.canvas.withValues(alpha: 0.85),
                        c.canvas,
                      ],
                      stops: const <double>[0.0, 0.58, 1.0],
                    ),
                  ),
                ),
              ),
            ),
        ],
      );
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
