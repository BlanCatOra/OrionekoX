import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';

import 'ox_dialog.dart';
import 'ox_list_tile.dart';
import 'ox_text_field.dart';

Future<String?> showOxModelPicker(
  BuildContext context, {
  required String title,
  required Map<String, String> models,
  required String selectedId,
}) => showOxSearchPicker(
  context,
  title: title,
  choices: models,
  selectedId: selectedId,
  searchHint: '搜索模型',
  emptyLabel: '没有匹配的模型',
);

Future<String?> showOxSearchPicker(
  BuildContext context, {
  required String title,
  required Map<String, String> choices,
  required String selectedId,
  required String searchHint,
  required String emptyLabel,
  bool showIdentifiers = true,
}) {
  return OxSheet.show<String>(
    context,
    title: title,
    child: OxModalControllers(
      create: () => [TextEditingController()],
      builder: (ctx, controllers) {
        final t = OxThemeScope.of(ctx);
        final search = controllers.single;
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            OxTextField(
              hint: searchHint,
              controller: search,
              prefixIcon: Icons.search_rounded,
              showClearButton: true,
              textInputAction: TextInputAction.search,
            ),
            SizedBox(height: t.spacing.sm),
            ValueListenableBuilder<TextEditingValue>(
              valueListenable: search,
              builder: (context, value, _) {
                final query = value.text.trim().toLowerCase();
                final matches = choices.entries
                    .where(
                      (entry) =>
                          (showIdentifiers &&
                              entry.key.toLowerCase().contains(query)) ||
                          entry.value.toLowerCase().contains(query),
                    )
                    .toList();
                if (matches.isEmpty) {
                  return Semantics(
                    liveRegion: true,
                    child: Padding(
                      padding: EdgeInsets.symmetric(vertical: t.spacing.md),
                      child: Text(emptyLabel, style: t.typography.bodyMuted),
                    ),
                  );
                }
                return ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: (MediaQuery.sizeOf(context).height * .42).clamp(
                      96.0,
                      360.0,
                    ),
                  ),
                  child: ListView.builder(
                    key: ValueKey(query),
                    padding: EdgeInsets.zero,
                    shrinkWrap: true,
                    primary: false,
                    itemCount: matches.length,
                    itemBuilder: (context, index) {
                      final item = matches[index];
                      final selected = item.key == selectedId;
                      return OxListTile(
                        title: item.value,
                        wrapTitle: true,
                        subtitle:
                            showIdentifiers &&
                                item.key.isNotEmpty &&
                                item.key != item.value
                            ? item.key
                            : null,
                        horizontalPadding: t.spacing.sm,
                        showDivider: index < matches.length - 1,
                        selected: selected,
                        trailing: selected
                            ? Icon(
                                Icons.check_rounded,
                                color: t.colors.accentInk,
                              )
                            : null,
                        onTap: () => Navigator.of(context).pop(item.key),
                      );
                    },
                  ),
                );
              },
            ),
          ],
        );
      },
    ),
  );
}
