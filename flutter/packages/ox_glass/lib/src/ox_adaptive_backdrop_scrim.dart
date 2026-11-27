import 'dart:ui' show ImageFilter;

import 'package:flutter/widgets.dart';

import 'ox_glass_surface.dart';

/// 主题自适应背景遮罩：为底部弹层、抽屉与浮窗提供柔暗径向暗角及可选轻量磨砂模糊。
///
/// 遵循全局玻璃开关 [oxGlassEnabled]；关闭或 [blurSigma] 为 0 时自动退化为纯色径向暗角，
/// 避免额外离屏模糊开销。
class OxAdaptiveBackdropScrim extends StatelessWidget {
  const OxAdaptiveBackdropScrim({
    super.key,
    required this.baseColor,
    this.opacity = 0.42,
    this.blurSigma = 0.0,
    this.onTap,
    this.child,
  });

  /// 遮罩主色（深色主题建议纯黑，浅色主题建议深墨色）。
  final Color baseColor;

  /// 外缘目标不透明度（中心自动略浅 0.72x 以保留纵深焦距）。
  final double opacity;

  /// 可选轻量背景模糊半径；仅在 `oxGlassEnabled == true && blurSigma > 0` 时生效。
  final double blurSigma;

  /// 点击空白遮罩时的回调。
  final VoidCallback? onTap;

  /// 遮罩之上的内容层。
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final centerAlpha = (opacity * 0.72).clamp(0.0, 1.0);
    final edgeAlpha = opacity.clamp(0.0, 1.0);
    final useBlur = OxGlassScope.allowsBlur(context) && blurSigma > 0.01;

    Widget backdrop = DecoratedBox(
      decoration: BoxDecoration(
        gradient: RadialGradient(
          radius: 1.15,
          colors: <Color>[
            baseColor.withValues(alpha: centerAlpha),
            baseColor.withValues(alpha: edgeAlpha),
          ],
        ),
      ),
      child: child ?? const SizedBox.expand(),
    );

    if (useBlur) {
      backdrop = ClipRect(
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: blurSigma, sigmaY: blurSigma),
          child: backdrop,
        ),
      );
    }

    if (onTap == null) return backdrop;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: backdrop,
    );
  }
}
