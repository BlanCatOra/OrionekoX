import 'package:material_ui/material_ui.dart';

class PaperInkBackground extends StatelessWidget {
  const PaperInkBackground({
    super.key,
    required this.child,
  });

  final Widget child;

  static const Color nightPaper = Color(0xFF161513);
  static const Color lampEdge = Color(0xFF1C1A17);

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: RadialGradient(
          center: Alignment(-0.6, -0.8),
          radius: 1.4,
          colors: <Color>[lampEdge, nightPaper],
          stops: <double>[0.0, 0.85],
        ),
      ),
      child: child,
    );
  }
}
