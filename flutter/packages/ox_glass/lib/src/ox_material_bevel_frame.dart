import 'package:flutter/widgets.dart';

/// 建筑级双色 1px 倒角光学外框（[OxMaterialBevelFrame]）。
///
/// 通过单层 `CustomPainter` 为高光仪器窗格（终端预览、星仪画布、磁带视窗、代码卡）
/// 叠加精细的方向性顶部受光沿与底部接触影沿，兼顾极简克制与实体深度，
/// 无额外布局测量开销且自动包裹在 [RepaintBoundary] 内。
class OxMaterialBevelFrame extends StatelessWidget {
  const OxMaterialBevelFrame({
    super.key,
    required this.child,
    required this.backgroundColor,
    this.borderRadius = 12.0,
    this.topRimColor,
    this.bottomRimColor,
    this.rimWidth = 1.0,
    this.padding = EdgeInsets.zero,
    this.isDark = false,
  });

  final Widget child;
  final Color backgroundColor;
  final double borderRadius;
  final Color? topRimColor;
  final Color? bottomRimColor;
  final double rimWidth;
  final EdgeInsetsGeometry padding;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    final resolvedTop = topRimColor ??
        (isDark
            ? const Color(0x2EFFFFFF)
            : const Color(0xC8FFFFFF));
    final resolvedBottom = bottomRimColor ??
        (isDark
            ? const Color(0x52000000)
            : const Color(0x241C1917));
    final radius = BorderRadius.circular(borderRadius);

    return ClipRRect(
      borderRadius: radius,
      child: CustomPaint(
        foregroundPainter: _OxBevelRimPainter(
          radius: borderRadius,
          topRimColor: resolvedTop,
          bottomRimColor: resolvedBottom,
          rimWidth: rimWidth,
        ),
        child: Container(
          padding: padding,
          color: backgroundColor,
          child: child,
        ),
      ),
    );
  }
}

class _OxBevelRimPainter extends CustomPainter {
  const _OxBevelRimPainter({
    required this.radius,
    required this.topRimColor,
    required this.bottomRimColor,
    required this.rimWidth,
  });

  final double radius;
  final Color topRimColor;
  final Color bottomRimColor;
  final double rimWidth;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(
      rect.deflate(rimWidth * 0.5),
      Radius.circular((radius - rimWidth * 0.5).clamp(0.0, 999.0)),
    );
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = rimWidth
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: <Color>[
          topRimColor,
          Color.lerp(topRimColor, bottomRimColor, 0.5)!,
          bottomRimColor,
        ],
        stops: const <double>[0.0, 0.48, 1.0],
      ).createShader(rect);
    canvas.drawRRect(rrect, paint);
  }

  @override
  bool shouldRepaint(_OxBevelRimPainter oldDelegate) =>
      oldDelegate.radius != radius ||
      oldDelegate.topRimColor != topRimColor ||
      oldDelegate.bottomRimColor != bottomRimColor ||
      oldDelegate.rimWidth != rimWidth;
}
