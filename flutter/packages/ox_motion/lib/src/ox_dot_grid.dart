import 'dart:math' as math;

import 'package:flutter/widgets.dart';

/// 在有界区域绘制居中点阵。视图变大时拉开点距，保持近似的绘制数量。
class OxDotGrid extends StatelessWidget {
  const OxDotGrid({super.key, required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: _OxDotGridPainter(color),
    child: const SizedBox.expand(),
  );
}

class _OxDotGridPainter extends CustomPainter {
  const _OxDotGridPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final step = math.max(11.0, math.sqrt(size.width * size.height / 480));
    final paint = Paint()..color = color;
    final offsetX = (size.width % step) / 2;
    final offsetY = (size.height % step) / 2;
    for (var y = offsetY; y <= size.height; y += step) {
      for (var x = offsetX; x <= size.width; x += step) {
        canvas.drawCircle(Offset(x, y), 0.82, paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _OxDotGridPainter oldDelegate) =>
      oldDelegate.color != color;
}
