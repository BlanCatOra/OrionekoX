import 'package:flutter/physics.dart';
import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart' show Icons;

import 'ox_motion_spec.dart';

/// 精密弹簧步进器（`− / 数值 / +`）。
///
/// 采用等宽表格数字与真实弹簧微脉冲反馈：
/// - 触达 `min` / `max` 边界时自动柔化禁用并停止多余触觉；
/// - 每次有效步进触发轻量选择触觉与阻尼弹簧脉冲；
/// - 严格遵循 [OxMotionScope]：减弱动效下直接落位，零冗余动画。
class OxSpringStepper extends StatefulWidget {
  const OxSpringStepper({
    super.key,
    required this.value,
    required this.onChanged,
    this.min = 0,
    this.max = 100,
    this.step = 1,
    this.formatValue,
    this.surfaceColor = const Color(0xFFF4F1EA),
    this.buttonColor = const Color(0xFFFFFFFF),
    this.borderColor = const Color(0x26000000),
    this.foregroundColor = const Color(0xFF1C1917),
    this.accentColor = const Color(0xFF9E3A26),
    this.disabledColor = const Color(0x551C1917),
    this.valueStyle,
    this.height = 36.0,
    this.borderRadius = 11.0,
    this.minValueWidth = 64.0,
    this.semanticLabel,
    this.decrementSemanticLabel = '减少',
    this.incrementSemanticLabel = '增加',
  }) : assert(step > 0, 'step 必须大于 0');

  final int value;
  final int min;
  final int max;
  final int step;
  final ValueChanged<int> onChanged;
  final String Function(int value)? formatValue;
  final Color surfaceColor;
  final Color buttonColor;
  final Color borderColor;
  final Color foregroundColor;
  final Color accentColor;
  final Color disabledColor;
  final TextStyle? valueStyle;
  final double height;
  final double borderRadius;
  final double minValueWidth;
  final String? semanticLabel;
  final String decrementSemanticLabel;
  final String incrementSemanticLabel;

  @override
  State<OxSpringStepper> createState() => _OxSpringStepperState();
}

class _OxSpringStepperState extends State<OxSpringStepper>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulseCtrl;
  int _lastDirection = 0;

  @override
  void initState() {
    super.initState();
    _pulseCtrl = AnimationController.unbounded(vsync: this, value: 0.0);
  }

  @override
  void dispose() {
    _pulseCtrl.dispose();
    super.dispose();
  }

  void _stepBy(int delta) {
    final next = (widget.value + delta).clamp(widget.min, widget.max);
    if (next == widget.value) return;
    final motion = OxMotionScope.of(context);
    OxHaptics.trigger(OxHapticKind.select, enabled: motion.hapticsEnabled);
    _lastDirection = delta > 0 ? 1 : -1;
    if (motion.physicsEnabled) {
      _pulseCtrl.animateWith(
        SpringSimulation(
          const SpringDescription(mass: 1.0, stiffness: 460, damping: 24),
          1.0,
          0.0,
          0.0,
        ),
      );
    } else {
      _pulseCtrl.value = 0.0;
    }
    widget.onChanged(next);
  }

  @override
  Widget build(BuildContext context) {
    final canDecrement = widget.value > widget.min;
    final canIncrement = widget.value < widget.max;
    final formatted = widget.formatValue?.call(widget.value) ?? '${widget.value}';
    final nextUpVal = (widget.value + widget.step).clamp(widget.min, widget.max);
    final nextDownVal =
        (widget.value - widget.step).clamp(widget.min, widget.max);
    final formattedUp = widget.formatValue?.call(nextUpVal) ?? '$nextUpVal';
    final formattedDown =
        widget.formatValue?.call(nextDownVal) ?? '$nextDownVal';
    final innerRadius = (widget.borderRadius - 3.0).clamp(4.0, 20.0);
    final btnSize = (widget.height - 6.0).clamp(26.0, 40.0);

    final effectiveValueStyle = (widget.valueStyle ??
            TextStyle(
              fontSize: 13.0,
              fontWeight: FontWeight.w600,
              color: widget.foregroundColor,
            ))
        .copyWith(
      color: widget.foregroundColor,
      fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
    );

    return Semantics(
      label: widget.semanticLabel,
      value: formatted,
      increasedValue: canIncrement ? formattedUp : null,
      decreasedValue: canDecrement ? formattedDown : null,
      onIncrease: canIncrement ? () => _stepBy(widget.step) : null,
      onDecrease: canDecrement ? () => _stepBy(-widget.step) : null,
      child: Container(
        height: widget.height,
        padding: const EdgeInsets.all(3.0),
        decoration: BoxDecoration(
          color: widget.surfaceColor,
          borderRadius: BorderRadius.circular(widget.borderRadius),
          border: Border.all(color: widget.borderColor, width: 0.9),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            _StepperButton(
              icon: Icons.remove_rounded,
              size: btnSize,
              radius: innerRadius,
              enabled: canDecrement,
              fillColor: widget.buttonColor,
              borderColor: widget.borderColor,
              iconColor: widget.foregroundColor,
              disabledColor: widget.disabledColor,
              semanticLabel: widget.decrementSemanticLabel,
              onTap: () => _stepBy(-widget.step),
            ),
            ConstrainedBox(
              constraints: BoxConstraints(minWidth: widget.minValueWidth),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: AnimatedBuilder(
                  animation: _pulseCtrl,
                  builder: (context, child) {
                    final impulse = _pulseCtrl.value.clamp(-0.5, 1.2);
                    final scale = 1.0 + impulse * 0.065;
                    final dy = -_lastDirection * impulse * 1.4;
                    return Transform.translate(
                      offset: Offset(0, dy),
                      child: Transform.scale(scale: scale, child: child),
                    );
                  },
                  child: Text(
                    formatted,
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: effectiveValueStyle,
                  ),
                ),
              ),
            ),
            _StepperButton(
              icon: Icons.add_rounded,
              size: btnSize,
              radius: innerRadius,
              enabled: canIncrement,
              fillColor: widget.buttonColor,
              borderColor: widget.borderColor,
              iconColor: widget.foregroundColor,
              disabledColor: widget.disabledColor,
              semanticLabel: widget.incrementSemanticLabel,
              onTap: () => _stepBy(widget.step),
            ),
          ],
        ),
      ),
    );
  }
}

class _StepperButton extends StatefulWidget {
  const _StepperButton({
    required this.icon,
    required this.size,
    required this.radius,
    required this.enabled,
    required this.fillColor,
    required this.borderColor,
    required this.iconColor,
    required this.disabledColor,
    required this.semanticLabel,
    required this.onTap,
  });

  final IconData icon;
  final double size;
  final double radius;
  final bool enabled;
  final Color fillColor;
  final Color borderColor;
  final Color iconColor;
  final Color disabledColor;
  final String semanticLabel;
  final VoidCallback onTap;

  @override
  State<_StepperButton> createState() => _StepperButtonState();
}

class _StepperButtonState extends State<_StepperButton> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final motion = OxMotionScope.of(context);
    return Semantics(
      button: true,
      enabled: widget.enabled,
      label: widget.semanticLabel,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: widget.enabled ? (_) => setState(() => _pressed = true) : null,
        onTapUp: widget.enabled
            ? (_) {
                setState(() => _pressed = false);
                widget.onTap();
              }
            : null,
        onTapCancel: () {
          if (_pressed) setState(() => _pressed = false);
        },
        child: AnimatedScale(
          scale: _pressed && motion.physicsEnabled ? 0.90 : 1.0,
          duration: motion.microDuration,
          curve: Curves.easeOutCubic,
          child: Container(
            width: widget.size,
            height: widget.size,
            decoration: BoxDecoration(
              color: widget.enabled
                  ? widget.fillColor
                  : widget.fillColor.withValues(alpha: 0.45),
              borderRadius: BorderRadius.circular(widget.radius),
              border: Border.all(
                color: widget.borderColor.withValues(
                  alpha: widget.enabled ? 0.85 : 0.35,
                ),
                width: 0.75,
              ),
            ),
            alignment: Alignment.center,
            child: Icon(
              widget.icon,
              size: 16,
              color: widget.enabled ? widget.iconColor : widget.disabledColor,
            ),
          ),
        ),
      ),
    );
  }
}
