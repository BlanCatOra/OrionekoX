import 'package:flutter/physics.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';

/// 物理弹簧胶囊开关（44x26dp 视觉轨道 + 按压拉伸微交互，外包 48x48dp 触控区）。
///
/// 全部颜色由语义令牌 [OxColorTokens] 驱动，滑块位移采用物理弹簧模拟，
/// 减弱动态模式下取消过冲直接到位。
class OxSwitch extends StatefulWidget {
  const OxSwitch({
    super.key,
    required this.value,
    required this.onChanged,
    this.semanticLabel,
  });

  final bool value;
  final ValueChanged<bool>? onChanged;
  final String? semanticLabel;

  @override
  State<OxSwitch> createState() => _OxSwitchState();
}

class _OxSwitchState extends State<OxSwitch>
    with SingleTickerProviderStateMixin {
  late final AnimationController _posCtrl;
  bool _pressed = false;

  @override
  void initState() {
    super.initState();
    _posCtrl = AnimationController.unbounded(
      vsync: this,
      value: widget.value ? 1.0 : 0.0,
    );
  }

  @override
  void didUpdateWidget(OxSwitch oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.value == oldWidget.value) return;
    final motion = OxMotionScope.of(context);
    final target = widget.value ? 1.0 : 0.0;
    if (!motion.physicsEnabled) {
      _posCtrl.value = target;
      return;
    }
    _posCtrl.animateWith(
      SpringSimulation(
        OxMotionSpec.snappySpring,
        _posCtrl.value,
        target,
        widget.value ? 2.0 : -2.0,
      ),
    );
  }

  @override
  void dispose() {
    _posCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final motion = OxMotionScope.of(context);
    final enabled = widget.onChanged != null;

    final isDark = t.brightness == Brightness.dark;
    final offTrack = isDark
        ? Color.lerp(c.controlTrack, c.contentPrimary, 0.24)!
        : Color.lerp(c.controlTrack, c.contentPrimary, 0.08)!;
    final trackColor = !enabled
        ? c.disabledBg
        : (widget.value ? c.brandPrimary : offTrack);
    final thumbColor = enabled ? c.controlThumb : c.contentDisabled;
    final double thumbWidth =
        (_pressed && enabled && motion.physicsEnabled) ? 24.0 : 20.0;

    return Semantics(
      toggled: widget.value,
      enabled: enabled,
      label: widget.semanticLabel,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: enabled ? (_) => setState(() => _pressed = true) : null,
        onTapUp: enabled ? (_) => setState(() => _pressed = false) : null,
        onTapCancel: enabled ? () => setState(() => _pressed = false) : null,
        onTap: !enabled
            ? null
            : () {
                OxHaptics.trigger(
                  OxHapticKind.select,
                  enabled: motion.hapticsEnabled,
                );
                widget.onChanged!(!widget.value);
              },
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 48.0, minHeight: 48.0),
          child: Align(
            alignment: Alignment.centerRight,
            widthFactor: 1.0,
            child: AnimatedContainer(
              duration: motion.microDuration,
              curve: OxMotionSpec.microCurve,
              width: 44.0,
              height: 26.0,
              padding: const EdgeInsets.all(2.5),
              decoration: BoxDecoration(
                color: trackColor,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(
                  color: widget.value
                      ? c.contentPrimary.withValues(alpha: isDark ? 0.16 : 0.14)
                      : c.contentPrimary.withValues(
                          alpha: isDark ? 0.24 : 0.28,
                        ),
                  width: 1.0,
                ),
              ),
              child: AnimatedBuilder(
                animation: _posCtrl,
                builder: (context, _) {
                  final p = _posCtrl.value.clamp(0.0, 1.0);
                  final alignX = -1.0 + 2.0 * p;
                  return Align(
                    alignment: Alignment(alignX, 0.0),
                    child: AnimatedContainer(
                      duration: motion.microDuration,
                      curve: OxMotionSpec.microCurve,
                      width: thumbWidth,
                      height: 20.0,
                      decoration: BoxDecoration(
                        color: thumbColor,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: const Color(0x1C000000),
                          width: 0.8,
                        ),
                        boxShadow: <BoxShadow>[
                          BoxShadow(
                            color: const Color(0x28000000),
                            blurRadius: 3.0,
                            offset: const Offset(0, 1),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}
