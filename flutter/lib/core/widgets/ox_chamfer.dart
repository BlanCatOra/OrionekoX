import 'package:material_ui/material_ui.dart';

/// 四角对称八角切角几何裁剪器（默认四角统一 14px 切角，消除不对称错位）。
class OxChamferClipper extends CustomClipper<Path> {
  const OxChamferClipper({
    this.primaryCut = 14.0,
    this.secondaryCut = 14.0,
  });

  final double primaryCut;
  final double secondaryCut;

  static Path buildPath(Size size, double primary, double secondary) {
    final w = size.width;
    final h = size.height;
    final p = primary.clamp(0.0, w * 0.25).clamp(0.0, h * 0.25);
    final s = secondary.clamp(0.0, w * 0.25).clamp(0.0, h * 0.25);

    return Path()
      ..moveTo(p, 0)
      ..lineTo(w - s, 0)
      ..lineTo(w, s)
      ..lineTo(w, h - p)
      ..lineTo(w - p, h)
      ..lineTo(s, h)
      ..lineTo(0, h - s)
      ..lineTo(0, p)
      ..close();
  }

  @override
  Path getClip(Size size) => buildPath(size, primaryCut, secondaryCut);

  @override
  bool shouldReclip(OxChamferClipper oldClipper) {
    return oldClipper.primaryCut != primaryCut ||
        oldClipper.secondaryCut != secondaryCut;
  }
}

/// 八角切角描边绘制器，左侧强调条严格对齐切角起止点 [primaryCut + 2, height - secondaryCut - 2]。
class OxChamferBorderPainter extends CustomPainter {
  const OxChamferBorderPainter({
    required this.borderColor,
    this.borderWidth = 1.0,
    this.primaryCut = 14.0,
    this.secondaryCut = 14.0,
    this.leftAccentColor,
    this.leftAccentWidth = 3.0,
  });

  final Color borderColor;
  final double borderWidth;
  final double primaryCut;
  final double secondaryCut;
  final Color? leftAccentColor;
  final double leftAccentWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final path = OxChamferClipper.buildPath(size, primaryCut, secondaryCut);
    final paint = Paint()
      ..color = borderColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = borderWidth;
    canvas.drawPath(path, paint);

    if (leftAccentColor != null && size.height > primaryCut + secondaryCut + 8) {
      final accentPaint = Paint()
        ..color = leftAccentColor!
        ..style = PaintingStyle.stroke
        ..strokeWidth = leftAccentWidth
        ..strokeCap = StrokeCap.round;
      final top = primaryCut + 2.0;
      final bottom = size.height - secondaryCut - 2.0;
      canvas.drawLine(
        Offset(leftAccentWidth * 0.5, top),
        Offset(leftAccentWidth * 0.5, bottom),
        accentPaint,
      );
    }
  }

  @override
  bool shouldRepaint(OxChamferBorderPainter oldDelegate) {
    return oldDelegate.borderColor != borderColor ||
        oldDelegate.borderWidth != borderWidth ||
        oldDelegate.primaryCut != primaryCut ||
        oldDelegate.secondaryCut != secondaryCut ||
        oldDelegate.leftAccentColor != leftAccentColor;
  }
}

/// 四角星菱形装饰点。
class OxDiamondAccent extends StatelessWidget {
  const OxDiamondAccent({
    super.key,
    this.size = 10,
    required this.color,
  });

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(painter: _OxDiamondPainter(color)),
    );
  }
}

class _OxDiamondPainter extends CustomPainter {
  const _OxDiamondPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final p = Path()
      ..moveTo(w * 0.5, 0)
      ..lineTo(w * 0.6, h * 0.4)
      ..lineTo(w, h * 0.5)
      ..lineTo(w * 0.6, h * 0.6)
      ..lineTo(w * 0.5, h)
      ..lineTo(w * 0.4, h * 0.6)
      ..lineTo(0, h * 0.5)
      ..lineTo(w * 0.4, h * 0.4)
      ..close();
    canvas.drawPath(p, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_OxDiamondPainter oldDelegate) => oldDelegate.color != color;
}
