import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';

class OxStaggeredList extends StatelessWidget {
  const OxStaggeredList({
    super.key,
    required this.children,
    this.padding = EdgeInsets.zero,
  });

  final List<Widget> children;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final motion = OxMotionScope.of(context);
    return ListView.builder(
      padding: padding,
      itemCount: children.length,
      itemBuilder: (context, index) {
        if (!motion.enabled || motion.reduceMotion) {
          return children[index];
        }
        return OxFadeSlideIn(
          delayMs: (index * 30).clamp(0, 180),
          child: children[index],
        );
      },
    );
  }
}
