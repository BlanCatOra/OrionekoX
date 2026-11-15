import 'package:material_ui/material_ui.dart';

class InstrumentBackground extends StatelessWidget {
  const InstrumentBackground({
    super.key,
    required this.child,
  });

  final Widget child;

  static const Color chassisBlack = Color(0xFF0F1114);
  static const Color hairline = Color(0xFF23272E);

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: chassisBlack,
      child: child,
    );
  }
}
