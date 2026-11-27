import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

Future<String?> showCardGreetings(
  BuildContext context, {
  required List<String> greetings,
  String? selected,
}) {
  final t = OxThemeScope.of(context);
  return OxSheet.show<String>(
    context,
    title: selected == null ? '候选开场白' : '选择开场白',
    child: ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.55,
      ),
      child: Material(
        type: MaterialType.transparency,
        child: ListView.separated(
          primary: false,
          padding: EdgeInsets.zero,
          shrinkWrap: true,
          itemCount: greetings.length,
          separatorBuilder: (_, _) =>
              Divider(height: 1, color: t.colors.borderSubtle),
          itemBuilder: (sheet, index) {
            final text = greetings[index];
            final body = Text(text, style: t.typography.body);
            if (selected == null) {
              return Padding(
                padding: EdgeInsets.symmetric(vertical: t.spacing.md),
                child: body,
              );
            }
            final current = selected == text;
            return Semantics(
              selected: current,
              inMutuallyExclusiveGroup: true,
              child: ListTile(
                minTileHeight: 48,
                contentPadding: EdgeInsets.symmetric(
                  horizontal: t.spacing.sm,
                  vertical: t.spacing.xs,
                ),
                title: body,
                trailing: current
                    ? Icon(Icons.check_rounded, color: t.colors.brandPrimary)
                    : null,
                onTap: () => Navigator.of(sheet).pop(text),
              ),
            );
          },
        ),
      ),
    ),
  );
}
