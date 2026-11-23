import 'dart:async';

import 'package:flutter/physics.dart';
import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart' show Icons;

import 'ox_motion_spec.dart';

/// 精密弹簧步进器（`− / 数值 / +`）。
///
/// 采用等宽表格数字与真实弹簧微脉冲反馈：
/// - 支持长按 `−` / `+` 连续非线性加速步进（越按越快，大范围数值可自动提速）；
/// - 支持点击中间数值区触发 [onValueTap] 直接编辑自定义数字；
/// - 触达 `min` / `max` 边界时自动柔化禁用并停止多余触觉；
/// - 严格遵循 [OxMotionScope]：减弱动效下直接落位，零冗余动画。
class OxSpringStepper extends StatefulWidget {
  const OxSpringStepper({
    super.key,
    required this.value,
    required this.onChanged,
    this.onValueTap,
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
  final VoidCallback? onValueTap;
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
  Timer? _holdTimer;
  int _holdTicks = 0;
  int _holdDirection = 0;

  @override
  void initState() {
    super.initState();
    _pulseCtrl = AnimationController.unbounded(vsync: this, value: 0.0);
  }

  @override
  void dispose() {
    _stopHold();
    _pulseCtrl.dispose();
    super.dispose();
  }

  void _stopHold() {
    _holdTimer?.cancel();
    _holdTimer = null;
    _holdTicks = 0;
    _holdDirection = 0;
  }

  void _startHold(int direction) {
    _stopHold();
    _holdDirection = direction;
    _holdTicks = 0;
    _scheduleNextHoldTick(initialDelayMs: 320);
  }

  void _handleRelease(int direction) {
    final hadHoldTicks = _holdTicks > 0;
    _stopHold();
    if (!hadHoldTicks) {
      _stepBy(direction * widget.step);
    }
  }

  void _scheduleNextHoldTick({int? initialDelayMs}) {
    if (!mounted || _holdDirection == 0) return;
    // 非线性加速：间隔从 200ms 平滑递减至 38ms；长按后段对大跨度步进自动加倍
    final int delayMs = initialDelayMs ??
        (200.0 / (1.0 + _holdTicks * 0.34)).round().clamp(38, 200);
    _holdTimer = Timer(Duration(milliseconds: delayMs), () {
      if (!mounted || _holdDirection == 0) return;
      _holdTicks++;
      final span = (widget.max - widget.min).abs();
      int multiplier = 1;
      if (span >= widget.step * 20) {
        if (_holdTicks >= 16) {
          multiplier = 5;
        } else if (_holdTicks >= 8) {
          multiplier = 2;
        }
      }
      final delta = _holdDirection * widget.step * multiplier;
      final before = widget.value;
      _stepBy(delta, lightHaptic: _holdTicks % 3 == 1);
      final after = (before + delta).clamp(widget.min, widget.max);
      if (after == before || after == widget.min || after == widget.max) {
        _stopHold();
        return;
      }
      _scheduleNextHoldTick();
    });
  }

  void _stepBy(int delta, {bool lightHaptic = true}) {
    final next = (widget.value + delta).clamp(widget.min, widget.max);
    if (next == widget.value) return;
    final motion = OxMotionScope.of(context);
    if (lightHaptic) {
      OxHaptics.trigger(OxHapticKind.select, enabled: motion.hapticsEnabled);
    }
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

    final valueDisplay = ConstrainedBox(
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
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              Flexible(
                child: Text(
                  formatted,
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: effectiveValueStyle,
                ),
              ),
              if (widget.onValueTap != null) ...<Widget>[
                const SizedBox(width: 3),
                Icon(
                  Icons.edit_outlined,
                  size: 11.5,
                  color: widget.foregroundColor.withValues(alpha: 0.45),
                ),
              ],
            ],
          ),
        ),
      ),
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
              onTap: () => _handleRelease(-1),
              onHoldStart: () => _startHold(-1),
              onHoldEnd: _stopHold,
            ),
            if (widget.onValueTap != null)
              Semantics(
                button: true,
                label: '编辑${widget.semanticLabel ?? '数值'}',
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: widget.onValueTap,
                  child: Center(child: valueDisplay),
                ),
              )
            else
              valueDisplay,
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
              onTap: () => _handleRelease(1),
              onHoldStart: () => _startHold(1),
              onHoldEnd: _stopHold,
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
    required this.onHoldStart,
    required this.onHoldEnd,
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
  final VoidCallback onHoldStart;
  final VoidCallback onHoldEnd;

  @override
  State<_StepperButton> createState() => _StepperButtonState();
}

class _StepperButtonState extends State<_StepperButton> {
  bool _pressed = false;
  bool _holding = false;

  @override
  void dispose() {
    if (_holding) {
      widget.onHoldEnd();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final motion = OxMotionScope.of(context);
    return Semantics(
      button: true,
      enabled: widget.enabled,
      label: widget.semanticLabel,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: widget.enabled
            ? (_) {
                setState(() => _pressed = true);
                _holding = true;
                widget.onHoldStart();
              }
            : null,
        onTapUp: widget.enabled
            ? (_) {
                setState(() => _pressed = false);
                _holding = false;
                widget.onTap();
              }
            : null,
        onTapCancel: () {
          if (_pressed) setState(() => _pressed = false);
          if (_holding) {
            _holding = false;
            widget.onHoldEnd();
          }
        },
        child: AnimatedScale(
          scale: _pressed && motion.physicsEnabled ? 0.90 : 1.0,
          duration: motion.microDuration,
          curve: OxMotionSpec.enterCurve,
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
                  alpha: widget.enabled ? 0.72 : 0.30,
                ),
                width: 0.75,
              ),
            ),
            alignment: Alignment.center,
            child: Icon(
              widget.icon,
              size: 16.0,
              color: widget.enabled ? widget.iconColor : widget.disabledColor,
            ),
          ),
        ),
      ),
    );
  }
}
