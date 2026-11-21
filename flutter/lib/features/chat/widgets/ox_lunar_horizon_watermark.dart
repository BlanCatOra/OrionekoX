import 'package:material_ui/material_ui.dart';

/// 月面地平线细线水印（专用于星仪素纸主题空态对话背景，柔和烘托空气感且不干扰文字可读性）。
class OxLunarHorizonWatermark extends StatelessWidget {
  const OxLunarHorizonWatermark({
    super.key,
    required this.inkColor,
    this.opacity = 0.085,
  });

  final Color inkColor;
  final double opacity;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: RepaintBoundary(
        child: CustomPaint(
          painter: _LunarHorizonPainter(
            inkColor: inkColor,
            opacity: opacity,
          ),
        ),
      ),
    );
  }
}

class _LunarHorizonPainter extends CustomPainter {
  const _LunarHorizonPainter({
    required this.inkColor,
    required this.opacity,
  });

  final Color inkColor;
  final double opacity;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final radius = size.width * 1.04;
    final center = Offset(size.width * 0.64, size.height + radius * 0.44);

    // 柔和月面弧底
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.25, -0.75),
          radius: 0.9,
          colors: <Color>[
            inkColor.withValues(alpha: opacity * 0.62),
            inkColor.withValues(alpha: opacity * 0.22),
            inkColor.withValues(alpha: 0.0),
          ],
          stops: const <double>[0.0, 0.55, 1.0],
        ).createShader(Rect.fromCircle(center: center, radius: radius)),
    );

    // 月面边沿细线与外层同心轨道线
    final arcPaint = Paint()
      ..color = inkColor.withValues(alpha: opacity * 1.25)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.85;
    canvas.drawCircle(center, radius, arcPaint);
    canvas.drawCircle(
      center,
      radius + 24,
      Paint()
        ..color = inkColor.withValues(alpha: opacity * 0.65)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.65,
    );

    // 克制的环形山轮廓（无杂散脏点）
    final craters = <({double dx, double dy, double r})>[
      (dx: 0.58, dy: 0.72, r: 22.0),
      (dx: 0.77, dy: 0.78, r: 34.0),
      (dx: 0.40, dy: 0.81, r: 15.0),
    ];
    for (final cr in craters) {
      final p = Offset(size.width * cr.dx, size.height * cr.dy);
      canvas.drawOval(
        Rect.fromCenter(center: p, width: cr.r * 2.1, height: cr.r * 1.3),
        Paint()
          ..color = inkColor.withValues(alpha: opacity * 0.85)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.7,
      );
    }
  }

  @override
  bool shouldRepaint(_LunarHorizonPainter oldDelegate) =>
      oldDelegate.inkColor != inkColor || oldDelegate.opacity != opacity;
}
