import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_keyboard_action.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';

class OxQuestionChoice extends StatelessWidget {
  const OxQuestionChoice({
    super.key,
    required this.label,
    required this.selected,
    required this.onSelected,
    this.description = '',
    this.multiSelect = false,
  });

  final String label;
  final String description;
  final bool selected;
  final VoidCallback? onSelected;
  final bool multiSelect;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final motion = OxMotionScope.of(context);
    final indicator = switch ((multiSelect, selected)) {
      (true, true) => Icons.check_box_rounded,
      (true, false) => Icons.check_box_outline_blank_rounded,
      (false, true) => Icons.radio_button_checked_rounded,
      (false, false) => Icons.radio_button_unchecked_rounded,
    };
    return OxKeyboardAction(
      onActivate: onSelected,
      child: Semantics(
        label: description.isEmpty ? label : '$label，$description',
        enabled: onSelected != null,
        checked: selected,
        inMutuallyExclusiveGroup: !multiSelect,
        onTap: onSelected,
        excludeSemantics: true,
        child: OxSpringPress(
          onTap: onSelected,
          pressedScale: 0.985,
          haptic: OxHapticKind.select,
          triggerHaptic: true,
          child: AnimatedContainer(
            duration: motion.microDuration,
            curve: OxMotionSpec.microCurve,
            constraints: const BoxConstraints(minHeight: 44),
            padding: EdgeInsets.symmetric(
              horizontal: t.spacing.sm,
              vertical: t.spacing.xs,
            ),
            decoration: BoxDecoration(
              color: selected ? c.surfaceTinted : c.surfaceSubtle,
              borderRadius: t.radius.controlBorderRadius,
              border: Border.all(
                color: selected ? c.brandPrimary : c.borderSubtle,
              ),
            ),
            child: Row(
              children: [
                Icon(
                  indicator,
                  color: selected ? c.brandPrimary : c.contentSecondary,
                  size: t.components.iconMd,
                  applyTextScaling: false,
                ),
                SizedBox(width: t.spacing.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        label,
                        style: t.typography.resolvedBodyReading.copyWith(
                          color: c.contentPrimary,
                        ),
                      ),
                      if (description.isNotEmpty)
                        Text(description, style: t.typography.bodyMuted),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
