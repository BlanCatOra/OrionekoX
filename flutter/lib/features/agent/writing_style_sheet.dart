import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_provider_models.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/agents/ox_writing_style.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

Future<void> showOxWritingStyles(
  BuildContext context, {
  required List<OxPromptModule> globalModules,
  List<OxPromptModule>? agentModules,
  String? agentName,
  required Future<bool> Function(Map<OxWritingStyle, OxStyleLevel?> changes)
  save,
}) {
  final global = OxPromptModule.writingLevels(globalModules);
  final isAgent = agentModules != null;
  final initial = isAgent ? OxPromptModule.writingLevels(agentModules) : global;
  final draft = Map.of(initial);
  var saving = false;
  return OxSheet.show<void>(
    context,
    title: isAgent ? '${agentName ?? 'Agent'} 的写作风格' : '全局写作风格',
    child: StatefulBuilder(
      builder: (sheet, setState) {
        final t = OxThemeScope.of(sheet);
        final result = OxWritingStyle.resolve(isAgent ? global : {}, draft);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final style in OxWritingStyle.values) ...[
              Text(style.label, style: t.typography.label),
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
                    } else {
                      draft[style] = value;
                    }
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
                          if (changes.isEmpty) {
                            Navigator.of(sheet).pop();
                            return;
                          }
                          setState(() => saving = true);
                          final saved = await save(changes);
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
