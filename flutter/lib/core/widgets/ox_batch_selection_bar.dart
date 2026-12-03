import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';

class OxBatchSelectionBar extends StatelessWidget {
  const OxBatchSelectionBar({
    super.key,
    required this.selectionLabel,
    required this.actions,
    this.labelPadding = EdgeInsets.zero,
  });

  final String selectionLabel;
  final List<Widget> actions;
  final EdgeInsetsGeometry labelPadding;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: sp.sm,
      runSpacing: sp.xs,
      children: [
        Padding(
          padding: labelPadding,
          child: Semantics(
            container: true,
            liveRegion: true,
            child: Text(
              selectionLabel,
              style: t.typography.label.copyWith(color: t.colors.contentPrimary),
            ),
          ),
        ),
        Wrap(spacing: sp.xs, runSpacing: sp.xs, children: actions),
      ],
    );
  }
}
