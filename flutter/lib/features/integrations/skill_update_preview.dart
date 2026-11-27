part of 'skills_manage_page.dart';

class _SkillUpdatePreview extends StatelessWidget {
  const _SkillUpdatePreview({
    required this.app,
    required this.previous,
    required this.incoming,
  });

  final OxAppProviders app;
  final OxSkillEntry previous, incoming;

  String _transition(String before, String after) =>
      before == after ? before : '$before → $after';

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    Widget compare(String label, String oldText, String newText) => OxListTile(
      title: '对照 $label',
      showChevron: true,
      onTap: () => OxSheet.show<void>(
        context,
        title: '对照 $label',
        bodyHandlesScroll: true,
        child: OxDocumentComparison(
          section: label,
          before: oldText,
          after: newText,
        ),
      ),
    );
    String version(OxSkillEntry skill) =>
        skill.version.isEmpty ? '未填写' : skill.version;
    final oldBom = previous.utf8Bom
        ? '有'
        : previous.frontmatter.isEmpty
        ? '未记录'
        : '无';
    final changedHeader = previous.frontmatter != incoming.frontmatter;
    final changedBody = previous.body != incoming.body;
    return ListenableBuilder(
      listenable: app,
      builder: (context, _) {
        final current = identical(
          app.skillStore.byName(incoming.name),
          previous,
        );
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Flexible(
              child: ListView(
                padding: EdgeInsets.zero,
                shrinkWrap: true,
                children: [
                  SelectableText(incoming.name, style: t.typography.cardTitle),
                  SizedBox(height: t.spacing.sm),
                  Text(
                    '版本  ${_transition(version(previous), version(incoming))}',
                  ),
                  Text(
                    'UTF-8 BOM  ${_transition(oldBom, incoming.utf8Bom ? '有' : '无')}',
                  ),
                  if (previous.source != incoming.source)
                    Text(
                      '来源  ${_transition(previous.source.label, incoming.source.label)}',
                    ),
                  if (previous.description != incoming.description) ...[
                    if (previous.description.isNotEmpty)
                      Text('本机说明  ${previous.description}'),
                    Text('导入说明  ${incoming.description}'),
                  ],
                  if (previous.frontmatter.isEmpty)
                    Text('本机未保存原始 YAML 文件头。', style: t.typography.bodyMuted),
                  SizedBox(height: t.spacing.sm),
                  if (changedHeader)
                    compare(
                      'YAML 文件头',
                      previous.frontmatter,
                      incoming.frontmatter,
                    ),
                  if (changedBody)
                    compare('Markdown 正文', previous.body, incoming.body),
                  if (!changedHeader && !changedBody)
                    Text('YAML 文件头与正文一致', style: t.typography.bodyMuted),
                  SizedBox(height: t.spacing.sm),
                  if (current)
                    Text(
                      '更新同名技能，保留当前${previous.enabled ? '启用' : '停用'}状态。',
                      style: t.typography.bodyMuted,
                    )
                  else
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        '本机技能已变更，请重新导入。',
                        style: t.typography.bodyMuted,
                      ),
                    ),
                ],
              ),
            ),
            SizedBox(height: t.spacing.sm),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: t.spacing.sm,
              runSpacing: t.spacing.xs,
              children: [
                OxButton(
                  label: '取消',
                  tone: OxButtonTone.ghost,
                  onPressed: () => Navigator.pop(context),
                ),
                OxButton(
                  label: '确认更新',
                  onPressed: current
                      ? () => Navigator.pop(context, _SkillAction.install)
                      : null,
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}
