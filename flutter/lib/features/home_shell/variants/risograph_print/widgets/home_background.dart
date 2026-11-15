import 'package:material_ui/material_ui.dart';

class RisographBackground extends StatelessWidget {
  const RisographBackground({
    super.key,
    required this.child,
  });

  final Widget child;

  static const Color indigoStock = Color(0xFF14161E);

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: indigoStock,
      child: child,
    );
  }
}
