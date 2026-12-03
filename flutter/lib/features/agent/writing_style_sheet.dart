import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'prompt_scope_sheet.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/agents/ox_writing_style.dart';
import 'package:orionekox/core/widgets/ox_text_passage.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

Future<void> showOxWritingStyles(
  BuildContext context, {
  required List<OxPromptModule> globalModules,
  List<OxPromptModule>? agentModules,
  String? agentName,
  OxAppProviders? providers,
  required Future<bool> Function(
    Map<OxWritingStyle, OxStyleLevel?> changes,
    Map<OxWritingStyle, String?> texts,
  ) save,
}) {
  final global = OxPromptModule.writingLevels(globalModules);
  final isAgent = agentModules != null;
  final initial = isAgent ? OxPromptModule.writingLevels(agentModules) : global;
  final draft = Map.of(initial);
  final globalTexts = OxPromptModule.writingTexts(globalModules);
  final initialTexts = isAgent
      ? OxPromptModule.writingTexts(agentModules)
      : globalTexts;
  final texts = Map.of(initialTexts);
  final scopes = <OxWritingStyle, List<String>?>{
    for (final module in globalModules)
      if (module.writingStyle case final style?) style: module.agentIds,
  };
  final scopeChanges = <OxWritingStyle, List<String>?>{};
  var saving = false;
  return OxSheet.show<void>(
    context,
    title: isAgent ? '${agentName ?? 'Agent'} 的写作风格' : '全局写作风格',
    child: StatefulBuilder(
      builder: (sheet, setState) {
        final t = OxThemeScope.of(sheet);
        final result = OxWritingStyle.resolve(
          isAgent ? global : {},
          draft,
          globalTexts: isAgent ? globalTexts : {},
          localTexts: texts,
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final style in OxWritingStyle.values) ...[
              Row(
                children: [
                  Expanded(child: Text(style.label, style: t.typography.label)),
                  if ((draft[style] ?? (isAgent ? global[style] : null) ??
                          OxStyleLevel.off) != OxStyleLevel.off)
                    OxButton(
                      label: '编辑指令',
                      tone: OxButtonTone.ghost,
                      size: OxButtonSize.compact,
                      onPressed: saving ? null : () async {
                        final level = draft[style] ?? global[style]!;
                        final initialText = texts[style] ??
                            (isAgent && !draft.containsKey(style)
                                ? globalTexts[style] : null) ??
                            style.instruction(level);
                        final changed = await _editInstruction(
                          sheet, style, initialText,
                        );
                        if (!sheet.mounted || changed == null) return;
                        setState(() {
                          draft[style] = level;
                          if (changed.isEmpty) {
                            texts.remove(style);
                          } else {
                            texts[style] = changed;
                          }
                        });
                      },
                    ),
                ],
              ),
              SizedBox(height: t.spacing.xs),
              OxChoiceChipGroup<OxStyleLevel?>(
                key: ValueKey(style.key),
                compact: true,
                selectedValue:
                    draft[style] ?? (isAgent ? null : OxStyleLevel.off),
                items: [
                  if (isAgent)
                    OxSegmentItem(
                      value: null,
                      label:
                          '跟随全局（${(global[style] ?? OxStyleLevel.off).label}）',
                    ),
                  for (final value in OxStyleLevel.values)
                    OxSegmentItem(value: value, label: value.label),
                ],
                onChanged: (value) {
                  if (saving) return;
                  setState(() {
                    if (value == null) {
                      draft.remove(style);
                      texts.remove(style);
                    } else {
                      draft[style] = value;
                    }
                  });
                },
              ),
              if (!isAgent && providers != null &&
                  (draft[style] ?? OxStyleLevel.off) != OxStyleLevel.off)
                OxListTile(
                  key: ValueKey('style-scope-${style.key}'),
                  horizontalPadding: 0,
                  title: promptScopeLabel(providers, scopes[style]),
                  leading: const Icon(Icons.people_outline, size: 18),
                  showChevron: true,
                  showDivider: false,
                  onTap: saving ? null : () async {
                    final result = await showPromptScope(sheet, providers, scopes[style]);
                    if (result == null || !sheet.mounted) return;
                    setState(() {
                      scopes[style] = result.agentIds;
                      scopeChanges[style] = result.agentIds;
                    });
                  },
                ),
              SizedBox(height: t.spacing.md),
            ],
            for (final note in result.notes)
              Padding(
                padding: EdgeInsets.only(bottom: t.spacing.sm),
                child: Text(note, style: t.typography.bodyMuted),
              ),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: t.spacing.sm,
              runSpacing: t.spacing.xs,
              children: [
                if (result.text.isNotEmpty)
                  OxButton(
                    label: '预览指令',
                    tone: OxButtonTone.secondary,
                    onPressed: () => OxSheet.show<void>(
                      sheet,
                      title: '写作指令',
                      bodyHandlesScroll: true,
                      child: OxExcerptReader(
                        text: result.text.replaceFirst('## 写作风格\n', ''),
                        style: t.typography.body,
                        searchLabel: '查找指令',
                      ),
                    ),
                  ),
                OxButton(
                  label: '取消',
                  tone: OxButtonTone.ghost,
                  onPressed: saving ? null : () => Navigator.of(sheet).pop(),
                ),
                OxButton(
                  label: '保存风格',
                  onPressed: saving
                      ? null
                      : () async {
                          final changes = {
                            for (final style in OxWritingStyle.values)
                              if (initial[style] != draft[style])
                                style: draft[style],
                          };
                          final textChanges = {
                            for (final style in OxWritingStyle.values)
                              if (initialTexts[style] != texts[style])
                                style: texts[style],
                          };
                          if (changes.isEmpty && textChanges.isEmpty && scopeChanges.isEmpty) {
                            Navigator.of(sheet).pop();
                            return;
                          }
                          setState(() => saving = true);
                          final saved = providers != null && !isAgent
                              ? await providers.saveWritingStyles(
                                  changes, texts: textChanges, scopes: scopeChanges,
                                )
                              : await save(changes, textChanges);
                          if (!sheet.mounted || ModalRoute.of(sheet)?.isCurrent != true) {
                            return;
                          }
                          if (saved) {
                            Navigator.of(sheet).pop();
                          } else {
                            setState(() => saving = false);
                            OxToast.show(
                              sheet,
                              '写作风格保存失败，请重试',
                              tone: OxToastTone.error,
                            );
                          }
                        },
                ),
              ],
            ),
          ],
        );
      },
    ),
  );
}

Future<String?> _editInstruction(
  BuildContext context,
  OxWritingStyle style,
  String initial,
) => OxSheet.show<String>(
  context,
  title: style.label,
  child: OxModalControllers(
    create: () => [TextEditingController(text: initial)],
    builder: (sheet, controllers) {
      final controller = controllers.single;
      final sp = OxThemeScope.of(sheet).spacing;
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          OxTextField(
            label: '指令',
            controller: controller,
            minLines: 3,
            maxLines: 10,
          ),
          SizedBox(height: sp.md),
          Wrap(
            alignment: WrapAlignment.end,
            spacing: sp.sm,
            children: [
              OxButton(
                label: '使用预设',
                tone: OxButtonTone.secondary,
                onPressed: () => Navigator.of(sheet).pop(''),
              ),
              OxButton(
                label: '应用',
                onPressed: () => Navigator.of(sheet).pop(controller.text.trim()),
              ),
            ],
          ),
        ],
      );
    },
  ),
);
