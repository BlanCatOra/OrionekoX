import 'package:flutter/widgets.dart';

/// 指针跟随径向柔光表面。
///
/// 在深色玻璃与棉纸卡片按下或划过时，沿触点投射一束克制的低饱和径向光晕，
/// 松手后平稳淡出，强化玻璃表面的光学折射反馈；关闭 [enabled] 时完全零开销。
class OxSpotlightSurface extends StatefulWidget {
  const OxSpotlightSurface({
    super.key,
    required this.child,
    this.glowColor = const Color(0x22FFFFFF),
    this.radius = 160.0,
    this.borderRadius = const BorderRadius.all(Radius.circular(16)),
    this.enabled = true,
  });

  final Widget child;
  final Color glowColor;
  final double radius;
  final BorderRadius borderRadius;
  final bool enabled;

  @override
  State<OxSpotlightSurface> createState() => _OxSpotlightSurfaceState();
}

class _OxSpotlightSurfaceState extends State<OxSpotlightSurface> {
  Offset? _pointer;

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return widget.child;
    return ClipRRect(
      borderRadius: widget.borderRadius,
      child: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (e) => setState(() => _pointer = e.localPosition),
        onPointerMove: (e) => setState(() => _pointer = e.localPosition),
        onPointerUp: (_) => setState(() => _pointer = null),
        onPointerCancel: (_) => setState(() => _pointer = null),
        child: Stack(
          children: <Widget>[
            widget.child,
            Positioned.fill(
              child: IgnorePointer(
                child: AnimatedOpacity(
                  opacity: _pointer == null ? 0.0 : 1.0,
                  duration: const Duration(milliseconds: 180),
                  curve: Curves.easeOutCubic,
                  child: CustomPaint(
                    painter: _SpotlightPainter(
                      center: _pointer,
                      radius: widget.radius,
                      color: widget.glowColor,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SpotlightPainter extends CustomPainter {
  const _SpotlightPainter({
    required this.center,
    required this.radius,
    required this.color,
  });

  final Offset? center;
  final double radius;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final pt = center;
    if (pt == null || size.isEmpty) return;
    final rect = Rect.fromCircle(center: pt, radius: radius);
    final paint = Paint()
      ..shader = RadialGradient(
        colors: <Color>[color, color.withValues(alpha: 0.0)],
        stops: const <double>[0.0, 1.0],
      ).createShader(rect);
    canvas.drawCircle(pt, radius, paint);
  }

  @override
  bool shouldRepaint(_SpotlightPainter oldDelegate) =>
      oldDelegate.center != center ||
      oldDelegate.radius != radius ||
      oldDelegate.color != color;
}
