import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';

class GalleryHeader extends StatelessWidget {
  const GalleryHeader(this.title, {super.key});

  final String title;

  @override
  Widget build(BuildContext context) {
    final theme = OxThemeScope.of(context);
    return Container(
      constraints: BoxConstraints(minHeight: theme.spacing.topBarHeight),
      padding: EdgeInsets.symmetric(horizontal: theme.spacing.pageHorizontal),
      decoration: BoxDecoration(
        color: theme.colors.actionSurface,
        border: Border(bottom: BorderSide(color: theme.colors.borderDefault)),
      ),
      child: Row(
        children: [
          const OxTopBarBackAction(),
          Expanded(
            child: Semantics(
              header: true,
              child: Padding(
                padding: EdgeInsets.symmetric(vertical: theme.spacing.xs),
                child: Text(title, style: theme.typography.topBarTitle),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
