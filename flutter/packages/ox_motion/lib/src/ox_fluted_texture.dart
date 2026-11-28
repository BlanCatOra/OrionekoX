import 'package:flutter/widgets.dart';

/// 用明暗相间的竖纹绘制棱面。颜色由承载的材质提供。
class OxFlutedTexture extends StatelessWidget {
  const OxFlutedTexture({
    super.key,
    required this.highlight,
    required this.shadow,
  });

  final Color highlight;
  final Color shadow;

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: _FlutedTexturePainter(highlight, shadow),
    child: const SizedBox.expand(),
  );
}

class _FlutedTexturePainter extends CustomPainter {
  const _FlutedTexturePainter(this.highlight, this.shadow);

  final Color highlight;
  final Color shadow;

  @override
  void paint(Canvas canvas, Size size) {
    final light = Paint()..color = highlight;
    final shade = Paint()..color = shadow;
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    for (var x = 0.0; x < size.width; x += 9) {
      canvas.drawRect(Rect.fromLTWH(x, 0, 3, size.height), light);
      canvas.drawRect(Rect.fromLTWH(x + 3, 0, 3, size.height), shade);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_FlutedTexturePainter oldDelegate) =>
      highlight != oldDelegate.highlight || shadow != oldDelegate.shadow;
}
