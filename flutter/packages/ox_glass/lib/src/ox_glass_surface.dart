import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

/// 全局开关。Impeller 在 Linux OpenGL 桌面后端下，[BackdropFilter] 会吞掉
/// 其后绘制的内容层，因此桌面预览关闭玻璃。Android 端行为待真机验证。
bool oxGlassEnabled = true;

/// 玻璃表面的模糊档位。按设备能力与场景降级。
enum OxGlassBlurTier {
  /// 不模糊，仅半透明填充。最低成本，也是不支持的平台的回退档。
  none,

  /// 静态模糊一次，滚动与动画期间复用结果。
  staticBlur,

  /// 按真实背景采样实时模糊。
  live,
}

/// 玻璃表面的完整表现参数。
///
/// 玻璃只用于编码层级的场合：需要透出上下文以维持空间关系的表面，
/// 比如浮层、覆盖在内容上的工具栏、需要保持位置感的面板。
/// 把玻璃铺满每张卡片，它会从层级信号退化为装饰噪声。
class OxGlassSurface extends StatelessWidget {
  const OxGlassSurface({
    super.key,
    required this.child,
    this.blurSigma = 20.0,
    this.saturation = 1.0,
    this.borderRadius = const BorderRadius.all(Radius.circular(16)),
    this.tintColor = const Color(0x0DFFFFFF),
    this.fallbackColor = const Color(0xFF181A1F),
    this.borderColor = const Color(0x1FFFFFFF),
    this.borderWidth = 1.0,
    this.innerHighlightColor = const Color(0x1FFFFFFF),
    this.tier = OxGlassBlurTier.live,
    this.padding = EdgeInsets.zero,
  });

  /// 玻璃内部的内容。始终绘制在清晰前景层，模糊只作用于背后的背景。
  final Widget child;

  /// 高斯模糊的 sigma。20 左右是起点，按实际背景调。
  final double blurSigma;

  /// 饱和度补偿。模糊会洗掉颜色，1.1–1.4 之间找回层次。
  final double saturation;

  /// 表面圆角。嵌套圆角应按「内 = 外 − padding」计算，且不小于 4。
  final BorderRadius borderRadius;

  /// 叠在模糊之上的半透明填充色。
  final Color tintColor;

  /// 不支持模糊时的完全不透明替代色。玻璃失效时界面仍要成立。
  final Color fallbackColor;

  /// 外描边。发丝级，色阶颜色 6–10% 不透明度。
  final Color borderColor;

  /// 外描边宽度。
  final double borderWidth;

  /// 内顶高光。深色主题的抬升感主要来自这里，不来自投影。
  final Color innerHighlightColor;

  /// 模糊档位。
  final OxGlassBlurTier tier;

  /// 内容内边距。内圆角应按「外圆角 − padding」计算。
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final bool blur = oxGlassEnabled && tier != OxGlassBlurTier.none;

    final Widget surface = DecoratedBox(
      decoration: BoxDecoration(
        // 有模糊时用半透明叠加；无模糊时退回不透明，保证可读性。
        color: blur ? tintColor : fallbackColor,
        borderRadius: borderRadius,
        border: Border.all(color: borderColor, width: borderWidth),
      ),
      child: ClipRRect(
        borderRadius: borderRadius,
        child: Stack(
          children: <Widget>[
            // 内顶高光：深色主题的抬升感来自这条线，不是投影。
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              height: 1,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: innerHighlightColor,
                  borderRadius: BorderRadius.vertical(
                    top: borderRadius.topLeft,
                  ),
                ),
              ),
            ),
            Padding(padding: padding, child: child),
          ],
        ),
      ),
    );

    if (!blur) {
      return surface;
    }

    return ClipRRect(
      borderRadius: borderRadius,
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(
          sigmaX: blurSigma,
          sigmaY: blurSigma,
          tileMode: TileMode.clamp,
        ),
        child: surface,
      ),
    );
  }
}
