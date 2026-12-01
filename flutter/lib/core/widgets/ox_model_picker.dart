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
  required String? searchHint,
  required String emptyLabel,
  bool showIdentifiers = true,
  BuildContext? trigger,
}) {
  return OxSheet.show<String>(
    context,
    title: title,
    trigger: trigger,
    bodyHandlesScroll: true,
    child: OxModalControllers(
      create: () => [TextEditingController()],
      builder: (ctx, controllers) {
        final t = OxThemeScope.of(ctx);
        final search = controllers.single;
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (searchHint != null) ...[
              OxTextField(
                hint: searchHint,
                controller: search,
                prefixIcon: Icons.search_rounded,
                showClearButton: true,
                textInputAction: TextInputAction.search,
              ),
              SizedBox(height: t.spacing.sm),
            ],
            Flexible(
              child: ValueListenableBuilder<TextEditingValue>(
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
                  return ListView.builder(
                    key: ValueKey(query),
                    padding: EdgeInsets.zero,
                    shrinkWrap: true,
                    primary: false,
                    itemCount: matches.length,
                    itemBuilder: (context, index) {
                      final item = matches[index];
                      final selected = item.key == selectedId;
                      final row = OxListTile(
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
                      return selected
                          ? ClipRRect(
                              borderRadius: t.radius.controlBorderRadius,
                              child: row,
                            )
                          : row;
                    },
                  );
                },
              ),
            ),
          ],
        );
      },
    ),
  );
}

/// 单选字段。选项较多时，在同一面板内搜索。
class OxSelectField extends StatelessWidget {
  const OxSelectField({
    super.key,
    required this.label,
    required this.options,
    required this.value,
    required this.onChanged,
    this.placeholder = '请选择',
    this.searchHint,
    this.showIdentifiers = false,
    this.emptyLabel = '没有匹配的选项',
  });

  final String label;
  final Map<String, String> options;
  final String? value;
  final ValueChanged<String>? onChanged;
  final String placeholder;
  final String? searchHint;
  final bool showIdentifiers;
  final String emptyLabel;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final enabled = onChanged != null && options.isNotEmpty;
    final selected = options[value] ?? value;
    final display = selected == null || selected.isEmpty ? placeholder : selected;
    Future<void> open() async {
      final owner = ModalRoute.of(context);
      final next = await showOxSearchPicker(
        context,
        title: label,
        choices: options,
        selectedId: value ?? '',
        searchHint: searchHint,
        emptyLabel: emptyLabel,
        showIdentifiers: showIdentifiers,
        trigger: context,
      );
      if (next != null && next != value && (owner?.isCurrent ?? context.mounted)) {
        onChanged?.call(next);
      }
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(label, style: t.typography.label),
        SizedBox(height: t.spacing.xs),
        DecoratedBox(
          decoration: BoxDecoration(
            color: t.colors.surfaceSubtle,
            borderRadius: t.radius.controlBorderRadius,
            border: Border.all(
              color: t.colors.borderDefault,
              width: t.components.borderThin,
            ),
          ),
          child: Semantics(
            container: true,
            excludeSemantics: true,
            label: label,
            value: display,
            button: true,
            enabled: enabled,
            onTap: enabled ? open : null,
            child: OxListTile(
              title: display,
              horizontalPadding: t.spacing.md,
              showDivider: false,
              trailing: Icon(
                Icons.unfold_more_rounded,
                size: t.components.iconSm,
                color: enabled ? t.colors.contentSecondary : t.colors.disabledInk,
              ),
              onTap: enabled ? open : null,
            ),
          ),
        ),
      ],
    );
  }
}
