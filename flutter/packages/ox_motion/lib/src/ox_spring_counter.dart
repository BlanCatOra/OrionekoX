import 'package:flutter/physics.dart';
import 'package:flutter/widgets.dart';

import 'ox_motion_spec.dart';

/// 物理弹簧驱动的等宽数字平滑计数器。
///
/// 数值变化时按过阻尼弹簧连续滚入目标值，天然开启 `tabularFigures` 防止数字跳宽；
/// 当减弱动效或关闭动效开启时，直接呈现目标值，不产生额外帧消耗。
class OxSpringCounter extends StatefulWidget {
  const OxSpringCounter({
    super.key,
    required this.value,
    this.formatter,
    this.style,
    this.textAlign,
    this.spring,
  });

  final double value;
  final String Function(double value)? formatter;
  final TextStyle? style;
  final TextAlign? textAlign;
  final SpringDescription? spring;

  @override
  State<OxSpringCounter> createState() => _OxSpringCounterState();
}

class _OxSpringCounterState extends State<OxSpringCounter>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController.unbounded(vsync: this, value: widget.value);
  }

  @override
  void didUpdateWidget(covariant OxSpringCounter oldWidget) {
    super.didUpdateWidget(oldWidget);
    if ((oldWidget.value - widget.value).abs() < 0.0001) return;
    final motion = OxMotionScope.of(context);
    if (!motion.physicsEnabled) {
      _ctrl.value = widget.value;
      return;
    }
    _ctrl.animateWith(
      SpringSimulation(
        widget.spring ?? OxMotionSpec.gentleSpring,
        _ctrl.value,
        widget.value,
        0.0,
      ),
    );
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final baseStyle = (widget.style ?? const TextStyle()).copyWith(
      fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
    );
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (context, _) {
        final formatted = widget.formatter != null
            ? widget.formatter!(_ctrl.value)
            : _ctrl.value.round().toString();
        return Text(
          formatted,
          textAlign: widget.textAlign,
          style: baseStyle,
        );
      },
    );
  }
}
