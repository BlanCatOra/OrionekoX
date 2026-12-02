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
  Map<String, String> subtitles = const {},
  bool showIdentifiers = true,
  BuildContext? trigger,
}) {
  return OxSheet.show<String>(
    context,
    title: title,
    trigger: trigger,
    bodyHandlesScroll: true,
    child: _OxPickerBody(
      choices: choices,
      selectedId: selectedId,
      searchHint: searchHint,
      emptyLabel: emptyLabel,
      subtitles: subtitles,
      showIdentifiers: showIdentifiers,
    ),
  );
}

class _OxPickerBody extends StatefulWidget {
  const _OxPickerBody({
    required this.choices,
    required this.selectedId,
    required this.searchHint,
    required this.emptyLabel,
    required this.subtitles,
    required this.showIdentifiers,
  });

  final Map<String, String> choices;
  final String selectedId;
  final String? searchHint;
  final String emptyLabel;
  final Map<String, String> subtitles;
  final bool showIdentifiers;

  @override
  State<_OxPickerBody> createState() => _OxPickerBodyState();
}

class _OxPickerBodyState extends State<_OxPickerBody> {
  String _query = '';
  late List<MapEntry<String, String>> _matches = widget.choices.entries
      .toList();

  void _search(String value) {
    final query = value.trim().toLowerCase();
    if (query == _query) return;
    setState(() {
      _query = query;
      _matches = widget.choices.entries.where((entry) {
        return entry.value.toLowerCase().contains(query) ||
            (widget.showIdentifiers && entry.key.toLowerCase().contains(query));
      }).toList();
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final longCatalog = widget.choices.length > 8;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.searchHint case final hint?) ...[
          OxTextField(
            hint: hint,
            prefixIcon: Icons.search_rounded,
            showClearButton: true,
            textInputAction: TextInputAction.search,
            onChanged: _search,
          ),
          SizedBox(height: t.spacing.sm),
        ],
        Flexible(
          fit: longCatalog ? FlexFit.tight : FlexFit.loose,
          child: _matches.isEmpty
              ? Semantics(
                  liveRegion: true,
                  child: Padding(
                    padding: EdgeInsets.symmetric(vertical: t.spacing.md),
                    child: Text(
                      widget.emptyLabel,
                      style: t.typography.bodyMuted,
                    ),
                  ),
                )
              : ListView.builder(
                  key: ValueKey(_query),
                  padding: EdgeInsets.zero,
                  shrinkWrap: !longCatalog,
                  primary: false,
                  itemCount: _matches.length,
                  itemBuilder: (context, index) {
                    final item = _matches[index];
                    final selected = item.key == widget.selectedId;
                    final row = OxListTile(
                      title: item.value,
                      wrapTitle: true,
                      matchQuery: _query,
                      subtitle: widget.subtitles[item.key] ??
                          (widget.showIdentifiers &&
                              item.key.isNotEmpty &&
                              item.key != item.value
                          ? item.key
                          : null),
                      horizontalPadding: t.spacing.sm,
                      showDivider:
                          index < _matches.length - 1 &&
                          !selected &&
                          _matches[index + 1].key != widget.selectedId,
                      selected: selected,
                      trailing: SizedBox(
                        width: t.components.iconMd,
                        child: selected
                            ? Icon(
                                Icons.check_rounded,
                                size: t.components.iconMd,
                                color: t.colors.accentInk,
                              )
                            : null,
                      ),
                      onTap: () => Navigator.of(context).pop(item.key),
                    );
                    return selected
                        ? ClipRRect(
                            borderRadius: t.radius.controlBorderRadius,
                            child: row,
                          )
                        : row;
                  },
                ),
        ),
      ],
    );
  }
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
    this.optionSubtitles = const {},
    this.showIdentifiers = false,
    this.emptyLabel = '没有匹配的选项',
    this.asListRow = false,
    this.showDivider = true,
  });

  final String label;
  final Map<String, String> options;
  final String? value;
  final ValueChanged<String>? onChanged;
  final String placeholder;
  final String? searchHint;
  final Map<String, String> optionSubtitles;
  final bool showIdentifiers;
  final String emptyLabel;
  final bool asListRow;
  final bool showDivider;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final enabled = onChanged != null && options.isNotEmpty;
    final selected = options[value] ?? value;
    final hasValue = selected != null && selected.isNotEmpty;
    final display = hasValue ? selected : placeholder;

    Future<void> open(BuildContext field) async {
      final owner = ModalRoute.of(field);
      final next = await showOxSearchPicker(
        field,
        title: label,
        choices: options,
        selectedId: value ?? '',
        searchHint: searchHint,
        emptyLabel: emptyLabel,
        subtitles: optionSubtitles,
        showIdentifiers: showIdentifiers,
        trigger: field,
      );
      if (next != null &&
          next != value &&
          field.mounted &&
          owner?.isCurrent != false) {
        onChanged?.call(next);
      }
    }

    final field = Builder(
      builder: (context) {
        final action = enabled ? () => open(context) : null;
        return Semantics(
          container: true,
          excludeSemantics: true,
          label: label,
          value: display,
          button: true,
          enabled: enabled,
          onTap: action,
          child: OxListTile(
            title: asListRow ? label : display,
            subtitle: asListRow ? display : null,
            titleColor: enabled
                ? (hasValue || asListRow ? null : t.colors.contentSecondary)
                : t.colors.disabledInk,
            horizontalPadding: asListRow ? 0 : t.spacing.md,
            showDivider: asListRow && showDivider,
            trailing: Icon(
              Icons.keyboard_arrow_down_rounded,
              size: t.components.iconSm,
              color: enabled ? t.colors.contentSecondary : t.colors.disabledInk,
            ),
            onTap: action,
          ),
        );
      },
    );
    if (asListRow) return field;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(label, style: t.typography.label),
        SizedBox(height: t.spacing.xs),
        ClipRRect(
          borderRadius: t.radius.controlBorderRadius,
          child: ColoredBox(
            color: t.colors.surfaceSubtle,
            child: DecoratedBox(
              position: DecorationPosition.foreground,
              decoration: BoxDecoration(
                borderRadius: t.radius.controlBorderRadius,
                border: Border.all(
                  color: t.colors.borderDefault,
                  width: t.components.borderThin,
                ),
              ),
              child: field,
            ),
          ),
        ),
      ],
    );
  }
}
