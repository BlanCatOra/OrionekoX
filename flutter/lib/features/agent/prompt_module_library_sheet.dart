import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

enum OxPromptModuleSource { blank, file, operit, copy, template }

typedef OxPromptModuleChoice = ({
  OxPromptModuleSource source,
  OxPromptModule? template,
});

const _templates = [
  OxPromptModule(
    id: '',
    title: '回复风格',
    category: '人设',
    description: '语气、长度和结构',
    content: '用自然、清楚的句子回答。简短的问题直接回答，复杂的问题分段说明，给出必要的例子。',
  ),
  OxPromptModule(
    id: '',
    title: '资料整理',
    category: '自定义',
    description: '摘要、引用和待核实事项',
    content: '先概括资料要点，保留原始出处。整理事实时区分原文、摘要和待核实的判断。',
  ),
  OxPromptModule(
    id: '',
    title: '工作约定',
    category: '自定义',
    description: '任务拆解和交付',
    content: '开始任务时确认交付内容和验收条件。分步执行，交付时列出已完成事项和需要用户决定的事项。',
  ),
];

Future<OxPromptModuleChoice?> showOxPromptModuleLibrary(
  BuildContext context, {
  required bool canImportFile,
  required bool canImportOperit,
  required bool canCopy,
}) {
  final sp = OxThemeScope.of(context).spacing;
  final sources = [
    (OxPromptModuleSource.blank, '新建空白模块', Icons.edit_note_rounded),
    if (canImportFile)
      (
        OxPromptModuleSource.file,
        '导入文本文件',
        Icons.upload_file_outlined,
      ),
    if (canImportOperit)
      (
        OxPromptModuleSource.operit,
        '从 Operit 标签导入',
        Icons.label_outline_rounded,
      ),
    if (canCopy)
      (OxPromptModuleSource.copy, '从其他 Agent 复制', Icons.copy_outlined),
  ];
  return OxSheet.show<OxPromptModuleChoice>(
    context,
    title: '添加模块',
    child: Builder(
      builder: (sheet) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          OxCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (final (index, (source, title, icon)) in sources.indexed)
                  OxListTile(
                    title: title,
                    leading: Icon(icon, size: 19),
                    showDivider: index + 1 < sources.length,
                    showChevron: true,
                    onTap: () =>
                        Navigator.pop(sheet, (source: source, template: null)),
                  ),
              ],
            ),
          ),
          SizedBox(height: sp.lg),
          const OxSectionHeader(title: '模板'),
          OxCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (final (index, template) in _templates.indexed)
                  OxListTile(
                    title: template.title,
                    subtitle: template.description,
                    subtitleMaxLines: 2,
                    leading: const Icon(Icons.article_outlined, size: 19),
                    showDivider: index + 1 < _templates.length,
                    showChevron: true,
                    onTap: () => Navigator.pop(sheet, (
                      source: OxPromptModuleSource.template,
                      template: template,
                    )),
                  ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

Future<void> showOxPromptModuleOrder(
  BuildContext context,
  List<OxPromptModule> modules,
  Future<bool> Function(List<String>) save,
) async {
  final ordered = List.of(modules);
  var saving = false;
  await OxSheet.show<void>(
    context,
    title: '调整模块顺序',
    bodyHandlesScroll: true,
    child: StatefulBuilder(
      builder: (sheet, setSheetState) {
        final t = OxThemeScope.of(sheet);
        final changed = ordered.indexed.any(
          (entry) => entry.$2.id != modules[entry.$1].id,
        );
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Flexible(
              child: ReorderableListView.builder(
                shrinkWrap: true,
                padding: EdgeInsets.zero,
                buildDefaultDragHandles: false,
                itemCount: ordered.length,
                onReorderItem: (from, to) {
                  if (saving || from == to) return;
                  setSheetState(
                    () => ordered.insert(to, ordered.removeAt(from)),
                  );
                },
                itemBuilder: (context, index) {
                  final module = ordered[index];
                  return Padding(
                    key: ValueKey(module.id),
                    padding: EdgeInsets.only(bottom: t.spacing.xs),
                    child: OxCard(
                      padding: EdgeInsets.zero,
                      child: OxListTile(
                        title: module.title,
                        showDivider: false,
                        trailing: ReorderableDragStartListener(
                          index: index,
                          enabled: !saving,
                          child: Tooltip(
                            message: '拖动排序',
                            child: SizedBox.square(
                              dimension: 44,
                              child: Icon(
                                Icons.drag_indicator_rounded,
                                color: t.colors.contentSecondary,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            SizedBox(height: t.spacing.sm),
            OxButton(
              label: '保存顺序',
              expanded: true,
              onPressed: saving || !changed
                  ? null
                  : () async {
                      setSheetState(() => saving = true);
                      final ok = await save(ordered.map((m) => m.id).toList());
                      if (!sheet.mounted ||
                          ModalRoute.isCurrentOf(sheet) == false) {
                        return;
                      }
                      if (ok) {
                        Navigator.pop(sheet);
                      } else {
                        setSheetState(() => saving = false);
                        OxToast.show(sheet, '未保存顺序，请核对模块后重试');
                      }
                    },
            ),
          ],
        );
      },
    ),
  );
}
