import 'package:flutter/widgets.dart';

import 'ox_motion_spec.dart';

/// 遵循 [OxMotionScope] 的安全尺寸过渡容器。
///
/// 当全局开启减弱动效或缩放后时长归零时，直接返回子节点而不挂载原生
/// [AnimatedSize]，彻底规避 `Duration.zero` 触发的 `RenderAnimatedSize`
/// 布局期重标脏异常。
class OxAnimatedSize extends StatelessWidget {
  const OxAnimatedSize({
    super.key,
    required this.child,
    this.duration = const Duration(milliseconds: 220),
    this.reverseDuration,
    this.curve = Curves.easeOutCubic,
    this.alignment = Alignment.topCenter,
    this.clipBehavior = Clip.hardEdge,
  });

  final Widget child;
  final Duration duration;
  final Duration? reverseDuration;
  final Curve curve;
  final AlignmentGeometry alignment;
  final Clip clipBehavior;

  @override
  Widget build(BuildContext context) {
    final motion = OxMotionScope.of(context);
    final scaled = motion.scale(duration);
    if (scaled == Duration.zero) {
      return child;
    }
    final scaledReverse = reverseDuration == null
        ? null
        : motion.scale(reverseDuration!);
    return AnimatedSize(
      duration: scaled,
      reverseDuration:
          scaledReverse == Duration.zero ? scaled : scaledReverse,
      curve: curve,
      alignment: alignment,
      clipBehavior: clipBehavior,
      child: child,
    );
  }
}
