import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

/// 宿主与测试可关闭所有实时玻璃表面。
bool oxGlassEnabled = true;

enum OxBackdropMode { opaque, blur, refractive }

/// 当前窗口的背景合成能力与用户选择。
class OxGlassScope extends InheritedWidget {
  const OxGlassScope({super.key, required this.mode, required super.child});

  final OxBackdropMode mode;

  static OxBackdropMode of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<OxGlassScope>();
    if (!oxGlassEnabled) return OxBackdropMode.opaque;
    return scope?.mode ?? OxBackdropMode.refractive;
  }

  static bool allowsBlur(BuildContext context) => of(context) != OxBackdropMode.opaque;

  static Color fallbackColor(BuildContext context, Color color) {
    final scope = context.dependOnInheritedWidgetOfExactType<OxGlassScope>();
    return scope?.mode == OxBackdropMode.opaque ? color.withAlpha(255) : color;
  }

  @override
  bool updateShouldNotify(OxGlassScope oldWidget) => mode != oldWidget.mode;
}

/// 玻璃表面的模糊档位。按设备能力与场景降级。
enum OxGlassBlurTier {
  /// 不模糊，仅半透明填充。最低成本，也是不支持平台的回退档。
  none,

  /// 静态模糊一次，滚动与动画期间复用结果。
  staticBlur,

  /// 按真实背景采样实时模糊。
  live,
}

/// 玻璃表面的完整光学表现参数。
///
/// 玻璃用于悬浮控制层、导航抽屉、输入胶囊、菜单与弹层，
/// 按当前屏幕坐标实时采样底层内容与壁纸，前景文字保持清晰可读。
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

  /// 高斯模糊的 sigma。
  final double blurSigma;

  /// 饱和度补偿（1.0 为原始饱和度；1.2–1.55 补偿高斯模糊带来的色彩衰减）。
  final double saturation;

  /// 表面圆角。
  final BorderRadius borderRadius;

  /// 叠在模糊之上的半透明填充色。
  final Color tintColor;

  /// 不支持模糊或关闭透明度时的不透明替代色。
  final Color fallbackColor;

  /// 外描边颜色。
  final Color borderColor;

  /// 外描边宽度。
  final double borderWidth;

  /// 内顶光学高光颜色。
  final Color innerHighlightColor;

  /// 模糊档位。
  final OxGlassBlurTier tier;

  /// 内容内边距。
  final EdgeInsetsGeometry padding;

  static ui.ColorFilter _saturationFilter(double sat) {
    final s = sat.clamp(0.0, 2.5);
    final inv = 1.0 - s;
    final r = 0.2126 * inv;
    final g = 0.7152 * inv;
    final b = 0.0722 * inv;
    return ui.ColorFilter.matrix(<double>[
      r + s, g, b, 0, 0,
      r, g + s, b, 0, 0,
      r, g, b + s, 0, 0,
      0, 0, 0, 1, 0,
    ]);
  }

  ui.ImageFilter _buildOpticalFilter() {
    final blurFilter = ui.ImageFilter.blur(
      sigmaX: blurSigma,
      sigmaY: blurSigma,
      tileMode: TileMode.clamp,
    );
    if ((saturation - 1.0).abs() < 0.02) {
      return blurFilter;
    }
    return ui.ImageFilter.compose(
      outer: _saturationFilter(saturation),
      inner: blurFilter,
    );
  }

  @override
  Widget build(BuildContext context) {
    final bool blur = OxGlassScope.allowsBlur(context) && tier != OxGlassBlurTier.none;

    final Widget surface = DecoratedBox(
      decoration: BoxDecoration(
        color: blur ? tintColor : OxGlassScope.fallbackColor(context, fallbackColor),
        borderRadius: borderRadius,
        border: borderWidth == 0
            ? null
            : Border.all(color: borderColor, width: borderWidth),
      ),
      child: ClipRRect(
        borderRadius: borderRadius,
        child: CustomPaint(
          painter: innerHighlightColor.a == 0
              ? null
              : _InnerRimPainter(borderRadius, borderWidth, innerHighlightColor),
          child: Align(
            alignment: AlignmentDirectional.topStart,
            widthFactor: 1,
            heightFactor: 1,
            child: Padding(padding: padding, child: child),
          ),
        ),
      ),
    );

    if (!blur) {
      return surface;
    }

    return ClipRRect(
      borderRadius: borderRadius,
      child: BackdropFilter(
        filter: _buildOpticalFilter(),
        child: surface,
      ),
    );
  }
}

class _InnerRimPainter extends CustomPainter {
  const _InnerRimPainter(this.radius, this.borderWidth, this.color);

  final BorderRadius radius;
  final double borderWidth;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    const rimWidth = 1.0;
    if (size.shortestSide <= 2 * (borderWidth + rimWidth)) return;

    // 从描边内沿起绘，保留各个圆角的形状，高光向两侧渐隐。
    final edge = radius.toRRect(Offset.zero & size).deflate(borderWidth).scaleRadii();
    final depth = edge.tlRadiusY > edge.trRadiusY ? edge.tlRadiusY : edge.trRadiusY;
    final paint = Paint()
      ..shader = ui.Gradient.linear(
        Offset(0, edge.top),
        Offset(0, edge.top + depth.clamp(rimWidth, edge.height / 2)),
        [color.withValues(alpha: color.a * 0.6), color.withValues(alpha: 0)],
      );
    canvas.drawDRRect(edge, edge.deflate(rimWidth), paint);
  }

  @override
  bool hitTest(Offset position) => false;

  @override
  bool shouldRepaint(_InnerRimPainter oldDelegate) =>
      oldDelegate.radius != radius ||
      oldDelegate.borderWidth != borderWidth ||
      oldDelegate.color != color;
}
