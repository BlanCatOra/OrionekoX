import 'package:material_ui/material_ui.dart';

class OxBrandIcon extends StatelessWidget {
  const OxBrandIcon({super.key, this.size = 48});

  final double size;

  @override
  Widget build(BuildContext context) => Image.asset(
    'assets/orionekox.png',
    width: size,
    height: size,
    excludeFromSemantics: true,
  );
}
