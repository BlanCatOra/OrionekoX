import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

class OxChatReactionPicker extends StatefulWidget {
  const OxChatReactionPicker({super.key, required this.selected, this.recent});

  final String? selected;
  final String? recent;

  @override
  State<OxChatReactionPicker> createState() => _ReactionPickerState();
}

class _ReactionPickerState extends State<OxChatReactionPicker> {
  bool _more = false;
  static const _emojiFonts = [
    'Noto Color Emoji',
    'Apple Color Emoji',
    'Segoe UI Emoji',
  ];
  String _query = '';

  void _toggle() => setState(() {
    _more = !_more;
    _query = '';
  });

  void _pick(String emoji) => Navigator.of(context).pop(emoji);

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final selected = widget.selected;
    if (!_more) {
      final quick = {...oxChatReactionGroups['常用']!}
        ..remove('👏')
        ..remove('🎉');
      final recent = widget.recent;
      final extra = selected != null && !quick.containsKey(selected)
          ? selected
          : recent != null && !quick.containsKey(recent) && oxIsChatReaction(recent)
          ? recent
          : '🎉';
      quick[extra] = oxChatReactionChoices[extra] ?? '最近';
      quick[''] = '更多';
      return SingleChildScrollView(child: _grid(quick));
    }

    final groups = oxChatReactionGroups.entries.toList();
    final query = _query.trim();
    final hits = {
      if (oxIsChatReaction(query)) query: oxChatReactionChoices[query] ?? '使用',
      for (final entry in oxChatReactionGroups.entries)
        for (final item in entry.value.entries)
          if (query.isNotEmpty &&
              (item.value.contains(query) || entry.key == query))
            item.key: item.value,
    };
    return OxSheetBackStep(
      onBack: _toggle,
      child: ListView.builder(
        padding: EdgeInsets.zero,
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        itemCount: query.isEmpty ? groups.length + 1 : 2,
        itemBuilder: (context, index) {
          if (index == 0) {
            return Row(
              children: [
                IconButton(
                  tooltip: '返回常用表情',
                  icon: const Icon(Icons.arrow_back),
                  onPressed: _toggle,
                ),
                Expanded(
                  child: OxTextField(
                    initialValue: _query,
                    hint: '输入表情或名称',
                    semanticLabel: '输入单个表情或搜索名称',
                    showClearButton: true,
                    onChanged: (text) => setState(() => _query = text),
                  ),
                ),
              ],
            );
          }
          if (query.isNotEmpty) {
            return hits.isEmpty
                ? Padding(
                    padding: EdgeInsets.symmetric(vertical: t.spacing.md),
                    child: Text(
                      '没有匹配项，请输入单个表情或换个名称。',
                      style: t.typography.bodyMuted,
                    ),
                  )
                : _grid(hits);
          }
          final group = groups[index - 1];
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: EdgeInsets.only(
                  top: t.spacing.md,
                  bottom: t.spacing.xs,
                ),
                child: Text(group.key, style: t.typography.label),
              ),
              _grid(group.value),
            ],
          );
        },
      ),
    );
  }

  Widget _grid(Map<String, String> choices) {
    final t = OxThemeScope.of(context);
    final scaled = MediaQuery.textScalerOf(context).scale(13);
    final minWidth = (3 * scaled + 16).clamp(60.0, 120.0);
    final glyph = MediaQuery.textScalerOf(context).scale(26).clamp(26.0, 38.0);
    return LayoutBuilder(
      builder: (context, box) {
        final columns = [
          6,
          4,
          3,
          2,
          1,
        ].firstWhere((count) => count == 1 || box.maxWidth / count >= minWidth);
        final width = box.maxWidth / columns;
        return Wrap(
          children: [
            for (final item in choices.entries)
              SizedBox(
                width: width,
                child: Padding(
                  padding: const EdgeInsets.all(2),
                  child: Semantics(
                    button: true,
                    label: item.key.isEmpty ? '更多表情'
                        : item.value == '使用' ? item.key : item.value,
                    hint: item.key == widget.selected ? '撤回回应' : null,
                    selected: item.key == widget.selected,
                    child: Material(
                      color: item.key == widget.selected
                          ? t.colors.selectionBg
                          : Colors.transparent,
                      shape: RoundedRectangleBorder(
                        borderRadius: t.radius.controlBorderRadius,
                        side: item.key == widget.selected
                            ? BorderSide(color: t.colors.accentInk, width: 1.5)
                            : BorderSide.none,
                      ),
                      child: InkWell(
                        borderRadius: t.radius.controlBorderRadius,
                        onTap: item.key.isEmpty ? _toggle : () => _pick(item.key),
                        child: ExcludeSemantics(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 6),
                            child: Column(
                              children: [
                                SizedBox(
                                  height: glyph * 1.35,
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: item.key.isEmpty
                                        ? Icon(Icons.add_rounded,
                                            size: glyph, color: t.colors.contentPrimary)
                                        : Text(
                                      item.key,
                                      textScaler: TextScaler.noScaling,
                                      style: TextStyle(
                                        fontFamilyFallback: _emojiFonts,
                                        fontSize: glyph,
                                        color: t.colors.contentPrimary,
                                      ),
                                    ),
                                  ),
                                ),
                                Text(
                                  item.key == widget.selected ? '撤回' : item.value,
                                  textAlign: TextAlign.center,
                                  style: t.typography.body.copyWith(
                                    fontSize: 13,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class OxReplyReaction extends StatelessWidget {
  const OxReplyReaction({super.key, required this.emoji, required this.onTap});

  final String emoji;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    return Semantics(
      button: true,
      label: '更改表情回应 ${oxChatReactionChoices[emoji] ?? emoji}',
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox.square(
            dimension: 48,
            child: Center(
              child: Container(
                width: 34,
                height: 34,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: c.surfaceElevated.withAlpha(255),
                  border: Border.all(color: c.borderSubtle),
                ),
                child: ExcludeSemantics(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      emoji,
                      textScaler: TextScaler.noScaling,
                      style: TextStyle(
                        fontFamilyFallback: _ReactionPickerState._emojiFonts,
                        fontSize: 20,
                        height: 1.2,
                        color: c.contentPrimary,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
