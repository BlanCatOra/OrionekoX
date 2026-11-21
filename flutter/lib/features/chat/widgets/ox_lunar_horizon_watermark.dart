import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// 天文地平线精密弧线水印（专用于星仪素纸主题空态对话背景，同心弧与极细经度分划烘托素纸呼吸感）。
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
        child: ShaderMask(
          blendMode: BlendMode.dstIn,
          shaderCallback: (bounds) => const LinearGradient(
            begin: Alignment.centerLeft,
            end: Alignment.centerRight,
            colors: <Color>[
              Color(0x00FFFFFF),
              Color(0xFFFFFFFF),
              Color(0xFFFFFFFF),
              Color(0x00FFFFFF),
            ],
            stops: <double>[0.0, 0.12, 0.88, 1.0],
          ).createShader(bounds),
          child: ShaderMask(
            blendMode: BlendMode.dstIn,
            shaderCallback: (bounds) => const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: <Color>[
                Color(0xFFFFFFFF),
                Color(0xFFFFFFFF),
                Color(0x00FFFFFF),
              ],
              stops: <double>[0.0, 0.72, 0.96],
            ).createShader(bounds),
            child: CustomPaint(
              painter: _LunarHorizonPainter(
                inkColor: inkColor,
                opacity: opacity,
              ),
            ),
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
    final radius = size.width * 1.18;
    final center = Offset(size.width * 0.50, size.height + radius * 0.56);

    // 极淡柔和月面地平辉光（无杂散斑块）
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(0.0, -0.82),
          radius: 0.88,
          colors: <Color>[
            inkColor.withValues(alpha: opacity * 0.45),
            inkColor.withValues(alpha: opacity * 0.16),
            inkColor.withValues(alpha: 0.0),
          ],
          stops: const <double>[0.0, 0.50, 1.0],
        ).createShader(Rect.fromCircle(center: center, radius: radius)),
    );

    // 三条同心精密天球地平弧线
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = inkColor.withValues(alpha: opacity * 1.35)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.85,
    );
    canvas.drawCircle(
      center,
      radius + 22,
      Paint()
        ..color = inkColor.withValues(alpha: opacity * 0.72)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.65,
    );
    canvas.drawCircle(
      center,
      radius - 26,
      Paint()
        ..color = inkColor.withValues(alpha: opacity * 0.50)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.6,
    );

    // 沿主地平弧均匀排布的精密天体分划刻度（每 3° 一短刻、每 15° 一长刻）
    final tickPaint = Paint()
      ..color = inkColor.withValues(alpha: opacity * 1.1)
      ..strokeWidth = 0.7
      ..strokeCap = StrokeCap.round;
    for (var deg = -24; deg <= 24; deg += 3) {
      final rad = (-90 + deg) * math.pi / 180.0;
      final isMajor = deg % 15 == 0;
      final len = isMajor ? 9.0 : 4.5;
      final p0 = Offset(
        center.dx + radius * math.cos(rad),
        center.dy + radius * math.sin(rad),
      );
      final p1 = Offset(
        center.dx + (radius - len) * math.cos(rad),
        center.dy + (radius - len) * math.sin(rad),
      );
      canvas.drawLine(p0, p1, tickPaint);
    }
  }

  @override
  bool shouldRepaint(_LunarHorizonPainter oldDelegate) =>
      oldDelegate.inkColor != inkColor || oldDelegate.opacity != opacity;
}
