import 'package:flutter/widgets.dart';

import 'ox_motion_spec.dart';

/// 用输入电平控制局部光晕的亮度。电平由调用方提供，范围为 0 到 1。
class OxLevelGlow extends StatelessWidget {
  const OxLevelGlow({
    super.key,
    required this.level,
    required this.color,
    required this.child,
  });

  final double level;
  final Color color;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final strength = level.isFinite ? level.clamp(0.0, 1.0) : 0.0;
    if (OxMotionScope.of(context).isReduced || strength == 0) return child;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: RadialGradient(
          radius: 1.1,
          colors: [
            color.withValues(alpha: color.a * 0.28 * strength),
            color.withValues(alpha: color.a * 0.09 * strength),
            color.withValues(alpha: 0),
          ],
          stops: const [0, 0.48, 1],
        ),
      ),
      child: child,
    );
  }
}
