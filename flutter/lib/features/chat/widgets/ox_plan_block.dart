import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_button.dart';
import 'package:orionekox/core/widgets/ox_card.dart';

class OxPlanBlock extends StatelessWidget {
  const OxPlanBlock(this.body, {super.key, this.onStart});

  final Widget body;
  final VoidCallback? onStart;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    return OxCard(
      leftAccentColor: t.colors.brandPrimary,
      padding: EdgeInsets.all(t.spacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.assignment_outlined,
                size: t.components.iconMd,
                color: t.colors.brandPrimary,
              ),
              SizedBox(width: t.spacing.sm),
              Flexible(
                child: Semantics(
                  header: true,
                  child: Text(
                    '实施计划',
                    style: t.typography.label.copyWith(
                      color: t.colors.contentPrimary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ],
          ),
          SizedBox(height: t.spacing.md),
          body,
          if (onStart != null) ...[
            SizedBox(height: t.spacing.sm),
            OxButton(
              label: '开始实施',
              tone: OxButtonTone.secondary,
              size: OxButtonSize.compact,
              onPressed: onStart,
            ),
          ],
        ],
      ),
    );
  }
}
