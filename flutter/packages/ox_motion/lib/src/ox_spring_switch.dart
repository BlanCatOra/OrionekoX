import 'package:flutter/physics.dart';
import 'package:flutter/widgets.dart';

import 'ox_motion_spec.dart';

/// 物理弹簧胶囊开关（44×26dp 视觉轨道 + 按压横向拉伸 + 1:1 拖拽拨动，外包 48×48dp 触控热区）。
///
/// - 滑块位移采用 [SpringSimulation] 物理模拟；
/// - 按下时滑块横向拉伸（20dp -> 24dp），支持手指左右拖拽实时跟手拨动，松手过半或甩速达标即切换；
/// - 减弱动态或关闭动效模式下取消过冲与拉伸，直接到位。
class OxSpringSwitch extends StatefulWidget {
  const OxSpringSwitch({
    super.key,
    required this.value,
    required this.onChanged,
    required this.activeTrackColor,
    required this.inactiveTrackColor,
    required this.thumbColor,
    this.activeThumbColor,
    this.disabledTrackColor,
    this.disabledThumbColor,
    this.activeBorderColor,
    this.inactiveBorderColor,
    this.semanticLabel,
    this.trackWidth = 44.0,
    this.trackHeight = 26.0,
    this.alignment = Alignment.centerRight,
  });

  final bool value;
  final ValueChanged<bool>? onChanged;
  final Color activeTrackColor;
  final Color inactiveTrackColor;
  final Color thumbColor;
  final Color? activeThumbColor;
  final Color? disabledTrackColor;
  final Color? disabledThumbColor;
  final Color? activeBorderColor;
  final Color? inactiveBorderColor;
  final String? semanticLabel;
  final double trackWidth;
  final double trackHeight;
  final AlignmentGeometry alignment;

  @override
  State<OxSpringSwitch> createState() => _OxSpringSwitchState();
}

class _OxSpringSwitchState extends State<OxSpringSwitch>
    with SingleTickerProviderStateMixin {
  late final AnimationController _posCtrl;
  bool _pressed = false;
  bool _dragging = false;

  @override
  void initState() {
    super.initState();
    _posCtrl = AnimationController.unbounded(
      vsync: this,
      value: widget.value ? 1.0 : 0.0,
    );
  }

  @override
  void didUpdateWidget(OxSpringSwitch oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.value == oldWidget.value && !_dragging) return;
    if (_dragging) return;
    _animateTo(widget.value ? 1.0 : 0.0, velocity: widget.value ? 2.0 : -2.0);
  }

  void _animateTo(double target, {double velocity = 0.0}) {
    final motion = OxMotionScope.of(context);
    if (!motion.physicsEnabled) {
      _posCtrl.value = target;
      return;
    }
    _posCtrl.animateWith(
      SpringSimulation(
        OxMotionSpec.tactileSpring,
        _posCtrl.value,
        target,
        velocity,
      ),
    );
  }

  void _commitValue(bool next, {double velocity = 0.0}) {
    final motion = OxMotionScope.of(context);
    if (next != widget.value) {
      OxHaptics.trigger(OxHapticKind.select, enabled: motion.hapticsEnabled);
      widget.onChanged?.call(next);
    } else {
      _animateTo(widget.value ? 1.0 : 0.0, velocity: velocity);
    }
  }

  @override
  void dispose() {
    _posCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final motion = OxMotionScope.of(context);
    final enabled = widget.onChanged != null;
    final thumbBase = widget.trackHeight - 6.0;
    final travel = (widget.trackWidth - widget.trackHeight).clamp(1.0, 100.0);
    final thumbWidth =
        ((_pressed || _dragging) && enabled && motion.physicsEnabled)
            ? thumbBase + 4.0
            : thumbBase;

    return Semantics(
      toggled: widget.value,
      enabled: enabled,
      label: widget.semanticLabel,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: enabled ? (_) => setState(() => _pressed = true) : null,
        onTapUp: enabled ? (_) => setState(() => _pressed = false) : null,
        onTapCancel: enabled ? () => setState(() => _pressed = false) : null,
        onTap: !enabled ? null : () => _commitValue(!widget.value),
        onHorizontalDragStart: !enabled
            ? null
            : (_) {
                _posCtrl.stop();
                setState(() {
                  _dragging = true;
                  _pressed = true;
                });
              },
        onHorizontalDragUpdate: !enabled
            ? null
            : (details) {
                final next =
                    (_posCtrl.value + details.delta.dx / travel).clamp(0.0, 1.0);
                _posCtrl.value = next;
              },
        onHorizontalDragEnd: !enabled
            ? null
            : (details) {
                final vx = details.primaryVelocity ?? 0.0;
                final bool targetBool;
                if (vx.abs() >= 180.0) {
                  targetBool = vx > 0;
                } else {
                  targetBool = _posCtrl.value >= 0.5;
                }
                setState(() {
                  _dragging = false;
                  _pressed = false;
                });
                _commitValue(
                  targetBool,
                  velocity: (vx / travel).clamp(-6.0, 6.0),
                );
              },
        onHorizontalDragCancel: !enabled
            ? null
            : () {
                setState(() {
                  _dragging = false;
                  _pressed = false;
                });
                _animateTo(widget.value ? 1.0 : 0.0);
              },
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 48.0, minHeight: 48.0),
          child: Align(
            alignment: widget.alignment,
            widthFactor: 1.0,
            child: AnimatedBuilder(
              animation: _posCtrl,
              builder: (context, _) {
                final p = _posCtrl.value.clamp(0.0, 1.0);
                final effectiveTrack = !enabled
                    ? (widget.disabledTrackColor ?? widget.inactiveTrackColor)
                    : (Color.lerp(
                          widget.inactiveTrackColor,
                          widget.activeTrackColor,
                          p,
                        ) ??
                        widget.activeTrackColor);
                final activeThumb = widget.activeThumbColor ?? widget.thumbColor;
                final effectiveThumb = !enabled
                    ? (widget.disabledThumbColor ?? widget.thumbColor)
                    : (Color.lerp(widget.thumbColor, activeThumb, p) ??
                          activeThumb);
                final effectiveBorder = Color.lerp(
                  widget.inactiveBorderColor ?? const Color(0x00000000),
                  widget.activeBorderColor ?? const Color(0x00000000),
                  p,
                );
                final alignX = -1.0 + 2.0 * p;
                return Container(
                  width: widget.trackWidth,
                  height: widget.trackHeight,
                  padding: const EdgeInsets.all(2.5),
                  decoration: BoxDecoration(
                    color: effectiveTrack,
                    borderRadius: BorderRadius.circular(999),
                    border: effectiveBorder != null && effectiveBorder.a > 0
                        ? Border.all(color: effectiveBorder, width: 1.0)
                        : null,
                  ),
                  child: Align(
                    alignment: Alignment(alignX, 0.0),
                    child: AnimatedContainer(
                      duration: motion.microDuration,
                      curve: OxMotionSpec.microCurve,
                      width: thumbWidth,
                      height: thumbBase,
                      decoration: BoxDecoration(
                        color: effectiveThumb,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: const Color(0x1C000000),
                          width: 0.8,
                        ),
                        boxShadow: const <BoxShadow>[
                          BoxShadow(
                            color: Color(0x28000000),
                            blurRadius: 3.0,
                            offset: Offset(0, 1),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
