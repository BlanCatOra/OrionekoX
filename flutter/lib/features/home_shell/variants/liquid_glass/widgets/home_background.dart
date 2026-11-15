import 'package:material_ui/material_ui.dart';

class LiquidGlassBackground extends StatelessWidget {
  const LiquidGlassBackground({
    super.key,
    required this.child,
  });

  final Widget child;

  static const Color deepAbyss = Color(0xFF0B1219);
  static const Color mistGlow = Color(0xFF1A2E3B);

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: <Widget>[
        const Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: <Color>[mistGlow, deepAbyss],
                stops: <double>[0.0, 0.62],
              ),
            ),
          ),
        ),
        Positioned.fill(child: child),
      ],
    );
  }
}
