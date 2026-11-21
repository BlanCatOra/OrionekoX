import 'dart:math' as math;

import 'package:flutter/physics.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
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
        items.length > 4 ||
        !maxWidth.isFinite) {
      return false;
    }
    const double innerPad = 6.0;
    final double slotWidth = (maxWidth - innerPad) / items.length;
    if (slotWidth < 68.0) return false;

    final TextScaler scaler = MediaQuery.textScalerOf(context);
    final TextDirection dir = Directionality.of(context);
    final TextStyle probeStyle = t.typography.body.copyWith(
      fontSize: 13.0,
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
    const double trackPad = 3.0;
    const double visualTrackH = 38.0;
    final double innerW = math.max(0.0, totalWidth - trackPad * 2);
    final double slotW = innerW / count;
    final double targetStart = _activeIndex * slotW;

    return Semantics(
      container: true,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44.0),
        child: Center(
          child: Container(
            width: totalWidth,
            height: visualTrackH + trackPad * 2,
            padding: const EdgeInsets.all(trackPad),
            decoration: BoxDecoration(
              color: c.surfaceMuted,
              borderRadius: t.radius.controlBorderRadius,
              border: Border.all(
                color: c.borderDefault,
                width: t.components.borderThin,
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
                      top: 0,
                      bottom: 0,
                      width: span.extent,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: c.surfaceElevated,
                          borderRadius: t.radius.chipBorderRadius,
                          border: Border.all(
                            color: c.brandPrimary.withValues(alpha: 0.24),
                            width: 0.85,
                          ),
                          boxShadow: <BoxShadow>[
                            BoxShadow(
                              color: c.shadowColor,
                              blurRadius: 8,
                              offset: const Offset(0, 2),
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
    return Semantics(
      button: true,
      selected: selected,
      label: label,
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
                        fontSize: 13,
                        height: 1.2,
                        fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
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
  }
}

/// 多项单选胶囊组（用于协议列表、模型标签、Agent 选择等超过 4 项或需自适应换行的场景）。
class OxChoiceChipGroup<T> extends StatelessWidget {
  const OxChoiceChipGroup({
    super.key,
    required this.items,
    required this.selectedValue,
    required this.onChanged,
    this.trailing,
  });

  final List<OxSegmentItem<T>> items;
  final T selectedValue;
  final ValueChanged<T> onChanged;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;

    return Wrap(
      spacing: sp.sm,
      runSpacing: sp.sm,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: <Widget>[
        for (final item in items)
          _ChoiceChipItem(
            label: item.label,
            icon: item.icon,
            selected: item.value == selectedValue,
            onTap: () => onChanged(item.value),
          ),
        ?trailing,
      ],
    );
  }
}

class _ChoiceChipItem extends StatefulWidget {
  const _ChoiceChipItem({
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
      SpringSimulation(OxMotionSpec.snappySpring, _scaleCtrl.value, 1.0, 0.7),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final motion = OxMotionScope.of(context);

    final bg = widget.selected ? c.surfaceTinted : c.surfaceMuted;
    final borderColor = widget.selected
        ? c.brandPrimary.withValues(alpha: 0.68)
        : c.borderDefault;
    final fg = widget.selected ? c.accentInk : c.contentPrimary;

    return Semantics(
      button: true,
      selected: widget.selected,
      label: widget.label,
      child: ExcludeSemantics(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) => _pressDown(motion),
          onTapUp: (_) => _release(motion),
          onTapCancel: () => _release(motion),
          onTap: () {
            OxHaptics.trigger(
              OxHapticKind.select,
              enabled: motion.hapticsEnabled,
            );
            widget.onTap();
          },
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 42.0),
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
                  constraints: const BoxConstraints(minHeight: 34.0),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
                  decoration: BoxDecoration(
                    color: bg,
                    borderRadius: t.radius.controlBorderRadius,
                    border: Border.all(
                      color: borderColor,
                      width: t.components.borderThin,
                    ),
                    boxShadow: widget.selected
                        ? <BoxShadow>[
                            BoxShadow(
                              color: c.brandPrimary.withValues(alpha: 0.10),
                              blurRadius: 8,
                              offset: const Offset(0, 2),
                            ),
                          ]
                        : null,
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
                            fontSize: 13.0,
                            height: 1.25,
                            fontWeight: widget.selected
                                ? FontWeight.w600
                                : FontWeight.w400,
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
  }
}
