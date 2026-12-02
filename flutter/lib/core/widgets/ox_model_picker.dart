import 'dart:math' as math;

import 'package:flutter/rendering.dart' show RenderAbstractViewport;
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';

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
  return OxSheet.showWithHeader<String>(
    context,
    title: title,
    trigger: trigger,
    bodyBuilder: (header) => _OxPickerBody(
      header: header,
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
    required this.header,
    required this.choices,
    required this.selectedId,
    required this.searchHint,
    required this.emptyLabel,
    required this.subtitles,
    required this.showIdentifiers,
  });

  final Widget header;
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
  final _prefixKey = GlobalKey();
  final _searchKey = GlobalKey();
  final _searchFocus = FocusNode();
  final _searchText = TextEditingController();
  final _scroll = ScrollController();
  BoxConstraints? _bodyConstraints;
  double _prefixHeight = 0;
  double? _resultOffsetForLayout;
  bool _scrollPrefix = false;
  bool _positionPending = false;
  bool _resetResults = false;
  bool _revealAfterLayout = false;
  String _query = '';
  late List<MapEntry<String, String>> _matches = widget.choices.entries
      .toList();

  @override
  void dispose() {
    _searchFocus.dispose();
    _searchText.dispose();
    _scroll.dispose();
    super.dispose();
  }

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
    _positionResults(reset: true);
  }

  void _positionResults({bool reset = false, bool revealSearch = false}) {
    _resetResults |= reset;
    _revealAfterLayout |= revealSearch;
    if (_positionPending) return;
    _positionPending = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _positionPending = false;
      final resetResults = _resetResults;
      final reveal = _revealAfterLayout || resetResults;
      final previousResultOffset = _resultOffsetForLayout;
      _resetResults = false;
      _revealAfterLayout = false;
      _resultOffsetForLayout = null;
      if (!mounted || !_scroll.hasClients) return;

      final prefix = _prefixKey.currentContext?.findRenderObject();
      if (prefix is RenderBox && prefix.hasSize) {
        _prefixHeight = prefix.size.height;
      }
      if (reveal && _scrollPrefix && _searchFocus.hasFocus) {
        _revealSearch();
      } else if (resetResults) {
        _moveListTo(0);
      } else if (previousResultOffset != null) {
        // 固定区移入或移出视口时维持同一段候选的阅读位置。
        final prefixOffset = _scrollPrefix && previousResultOffset > 0
            ? _prefixHeight
            : 0.0;
        _moveListTo(previousResultOffset + prefixOffset);
      }
    });
  }

  void _moveListTo(double pixels) {
    final position = _scroll.position;
    if (!position.hasContentDimensions) return;
    final next = pixels.clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    if ((position.pixels - next).abs() > 0.01) position.jumpTo(next.toDouble());
  }

  void _revealSearch() {
    final target = _searchKey.currentContext?.findRenderObject();
    final position = _scroll.position;
    if (target is! RenderBox ||
        !target.hasSize ||
        !position.hasContentDimensions) {
      return;
    }
    final t = OxThemeScope.of(context);
    // 键盘升降时只滚动必要距离，并留出首个候选的上缘。
    final bounds = target.paintBounds;
    final previewSpace = math.min(
      t.components.buttonMinHeight / 2 + t.spacing.sm,
      math.max(0.0, position.viewportDimension - bounds.height),
    );
    final reveal = bounds.expandToInclude(bounds.translate(0, previewSpace));
    final viewport = RenderAbstractViewport.of(target);
    final start = viewport.getOffsetToReveal(target, 0, rect: reveal).offset;
    final end = viewport.getOffsetToReveal(target, 1, rect: reveal).offset;
    _moveListTo(position.pixels.clamp(math.min(start, end), start).toDouble());
  }

  double _fixedPrefixMinimum(OxThemeTokens t, TextScaler scaler) {
    double lineHeight(TextStyle style) =>
        scaler.scale(style.fontSize ?? 16) * (style.height ?? 1.35);
    final controlHeight = t.components.buttonMinHeight;
    final title = math.max(
      controlHeight,
      2 * lineHeight(t.typography.sectionTitle),
    );
    final search = widget.searchHint == null
        ? 0
        : math.max(controlHeight, lineHeight(t.typography.body) + 28) +
              t.spacing.sm;
    // 固定标题前先确保结果区容得下折行的候选。
    final result = math.max(
      t.components.rowMinHeight,
      2 * lineHeight(t.typography.body) +
          lineHeight(t.typography.bodyMuted) +
          t.spacing.md +
          t.spacing.sm,
    );
    return title + 16.5 + t.spacing.md + search + result;
  }

  Widget _result(OxThemeTokens t, int index) {
    if (_matches.isEmpty) {
      return Semantics(
        liveRegion: true,
        child: Padding(
          padding: EdgeInsets.symmetric(vertical: t.spacing.md),
          child: Text(widget.emptyLabel, style: t.typography.bodyMuted),
        ),
      );
    }

    final item = _matches[index];
    final selected = item.key == widget.selectedId;
    final row = OxListTile(
      title: item.value,
      wrapTitle: true,
      matchQuery: _query,
      subtitle:
          widget.subtitles[item.key] ??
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
    return KeyedSubtree(
      key: ValueKey(item.key),
      child: selected
          ? ClipRRect(borderRadius: t.radius.controlBorderRadius, child: row)
          : row,
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final longCatalog = widget.choices.length > 8;
    final fixedMinimum = _fixedPrefixMinimum(
      t,
      MediaQuery.textScalerOf(context),
    );
    final prefix = Column(
      key: _prefixKey,
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        widget.header,
        if (widget.searchHint case final hint?) ...[
          OxTextField(
            key: _searchKey,
            hint: hint,
            controller: _searchText,
            focusNode: _searchFocus,
            prefixIcon: Icons.search_rounded,
            showClearButton: true,
            textInputAction: TextInputAction.search,
            onChanged: _search,
          ),
          SizedBox(height: t.spacing.sm),
        ],
      ],
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final scrollPrefix = constraints.maxHeight < fixedMinimum;
        if (_bodyConstraints != constraints || _scrollPrefix != scrollPrefix) {
          final shrank =
              constraints.maxHeight <=
              (_bodyConstraints?.maxHeight ?? double.infinity);
          if (_scrollPrefix != scrollPrefix && _scroll.hasClients) {
            _resultOffsetForLayout ??= math.max(
              0.0,
              _scroll.offset - (_scrollPrefix ? _prefixHeight : 0.0),
            );
          }
          _bodyConstraints = constraints;
          _scrollPrefix = scrollPrefix;
          _positionResults(revealSearch: shrank);
        }
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!scrollPrefix) prefix,
            Flexible(
              key: const ValueKey('picker-results'),
              fit: longCatalog ? FlexFit.tight : FlexFit.loose,
              child: CustomScrollView(
                controller: _scroll,
                primary: false,
                shrinkWrap: !longCatalog,
                semanticChildCount: _matches.length,
                slivers: [
                  if (scrollPrefix) SliverToBoxAdapter(child: prefix),
                  SliverList(
                    delegate: SliverChildBuilderDelegate(
                      (_, index) => _result(t, index),
                      childCount: math.max(1, _matches.length),
                      addSemanticIndexes: _matches.isNotEmpty,
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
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
