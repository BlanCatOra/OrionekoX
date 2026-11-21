import 'package:flutter/widgets.dart';

import 'ox_motion_spec.dart';

/// 滚动驱动的景深视差顶栏头图容器。
///
/// 接收外部 [scrollOffset]：前景保持 1:1 跟手滚动，背景按 [parallaxFactor]
/// （默认 `0.35`）缓慢漂移并带可控渐隐，形成纸面与星仪页面的层次景深。
/// 减弱动效开启时冻结视差位移，仅保留静态裁切。
class OxParallaxHeader extends StatelessWidget {
  const OxParallaxHeader({
    super.key,
    required this.height,
    required this.scrollOffset,
    required this.background,
    required this.foreground,
    this.parallaxFactor = 0.35,
    this.maxParallaxDrift = 48.0,
    this.borderRadius = BorderRadius.zero,
  });

  final double height;
  final double scrollOffset;
  final Widget background;
  final Widget foreground;
  final double parallaxFactor;
  final double maxParallaxDrift;
  final BorderRadius borderRadius;

  @override
  Widget build(BuildContext context) {
    final motion = OxMotionScope.of(context);
    final drift = motion.physicsEnabled
        ? (scrollOffset * parallaxFactor).clamp(
            -maxParallaxDrift,
            maxParallaxDrift,
          )
        : 0.0;

    return ClipRRect(
      borderRadius: borderRadius,
      child: SizedBox(
        height: height,
        width: double.infinity,
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            Transform.translate(
              offset: Offset(0, -drift),
              child: background,
            ),
            foreground,
          ],
        ),
      ),
    );
  }
}
