import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/services.dart' show PlatformException, rootBundle;
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/widgets/ox_document_comparison.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/attachments/ox_workspace_documents.dart';
import 'package:orionekox/core/services/attachments/ox_workspace_store.dart';
import 'package:orionekox/core/services/tools/ox_skill_document.dart';
import 'package:orionekox/core/services/tools/ox_skill_store.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/core/widgets/ox_text_passage.dart';

part 'skill_catalog.dart';
part 'skill_update_preview.dart';

enum _SkillAction { install, export, remove }

class SkillsManagePage extends StatefulWidget {
  const SkillsManagePage({super.key, this.providers});

  final OxAppProviders? providers;

  @override
  State<SkillsManagePage> createState() => _SkillsManagePageState();
}

class _SkillsManagePageState extends State<SkillsManagePage> {
  bool _busy = false;

  bool _here(OxAppProviders app) =>
      identical(widget.providers, app) &&
      ModalRoute.of(context)?.isCurrent != false;

  Future<void> _perform(Future<void> Function(OxAppProviders) action) async {
    final app = widget.providers;
    if (app == null || _busy) return;
    setState(() => _busy = true);
    try {
      await action(app);
    } on Exception catch (error) {
      if (!mounted || !_here(app)) return;
      final message = switch (error) {
        FormatException e => e.message,
        PlatformException e => e.message ?? '文件操作失败，请检查所选位置',
        _ => '技能资料操作失败，请检查文件和存储空间后重试',
      };
      OxToast.show(context, message, tone: OxToastTone.error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _import(OxAppProviders app) async {
    final doc = await OxWorkspaceDocuments.open(extensions: const ['md']);
    if (doc == null || !mounted || !_here(app)) return;
    final skill = doc.content.length > 65536
        ? await compute(OxSkillDocument.parse, doc)
        : OxSkillDocument.parse(doc);
    if (!mounted || !_here(app)) return;
    final previous = app.skillStore.byName(skill.name);
    if (previous != null &&
        previous.frontmatter.isNotEmpty &&
        previous.frontmatter == skill.frontmatter &&
        previous.body == skill.body &&
        previous.utf8Bom == skill.utf8Bom) {
      OxToast.show(context, '与本机的 SKILL.md 一致');
      return;
    }
    final enabled = previous?.enabled ?? true;
    final accepted = await OxSheet.show<_SkillAction>(
      context,
      title: previous == null ? '导入技能' : '更新技能',
      bodyHandlesScroll: true,
      child: previous == null
          ? _SkillPreview(
              skill: skill,
              action: '确认添加',
              message: '将保存到本机并启用此技能。',
            )
          : _SkillUpdatePreview(app: app, previous: previous, incoming: skill),
    );
    if (accepted != _SkillAction.install || !mounted || !_here(app)) return;
    await app.replaceSkill(previous, skill.copyWith(enabled: enabled));
    if (mounted && _here(app)) {
      OxToast.show(context, previous == null ? '已添加技能' : '已更新技能');
    }
  }

  Future<void> _enableSkill(OxAppProviders app, _SkillCatalogEntry item) async {
    final previous = app.skillStore.byName(item.name);
    if (previous?.enabled == true && previous!.hasBody) return;
    final skill = previous?.hasBody == true
        ? previous!.copyWith(enabled: true)
        : OxSkillDocument.parse(
            OxWorkspaceFile(
              path: 'SKILL.md',
              kind: OxWorkspaceFileKind.code,
              content: await rootBundle.loadString('assets/skills/${item.name}/SKILL.md'),
            ),
          ).copyWith(source: OxSkillSource.official);
    if (!mounted || !_here(app)) return;
    await app.replaceSkill(previous, skill);
    if (mounted && _here(app)) OxToast.show(context, '已启用${item.title}');
  }

  Future<void> _details(OxAppProviders app, OxSkillEntry skill) async {
    final action = await OxSheet.show<_SkillAction>(
      context,
      title: '技能详情',
      bodyHandlesScroll: true,
      child: _SkillPreview(skill: skill, action: '删除技能', deleting: true),
    );
    if (action == null || !mounted || !_here(app)) return;
    if (action == _SkillAction.export) {
      if (!identical(app.skillStore.byName(skill.name), skill)) {
        throw const FormatException('技能已更新，请重新打开详情');
      }
      final saved = await OxWorkspaceDocuments.save(
        'SKILL.md',
        OxSkillDocument.exportText(skill),
        bom: skill.utf8Bom,
      );
      if (saved && mounted && _here(app)) {
        OxToast.show(
          context,
          skill.frontmatter.isEmpty ? '已用现存字段和正文导出 SKILL.md' : '已导出 SKILL.md',
        );
      }
      return;
    }
    if (action != _SkillAction.remove) return;
    final confirmed = await OxDialog.confirm(
      context,
      title: '删除技能',
      message: '从本机移除「${skill.name}」的技能记录。',
      confirmLabel: '删除',
      destructive: true,
    );
    if (confirmed && mounted && _here(app)) await app.replaceSkill(skill, null);
  }

  Widget _list(List<OxSkillEntry> entries) {
    final t = OxThemeScope.of(context);
    return OxCard(
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          for (final (index, skill) in entries.indexed)
            OxListTile(
              title: skill.name,
              subtitle: [
                if (skill.matchesLegacyExample) '与旧版示例资料一致',
                if (!skill.hasBody) '尚无正文',
                if (skill.version.isNotEmpty) skill.version,
                if (skill.description.isNotEmpty) skill.description,
              ].join(' · '),
              leading: Icon(
                skill.hasBody ? Icons.description_outlined : Icons.history,
                size: 20,
                color: skill.hasBody && skill.enabled
                    ? t.colors.accent
                    : t.colors.contentSecondary,
              ),
              showDivider: index + 1 < entries.length,
              onTap: _busy
                  ? null
                  : () => _perform((app) => _details(app, skill)),
              trailing: skill.hasBody
                  ? OxSwitch(
                      value: skill.enabled,
                      semanticLabel: '启用 ${skill.name}',
                      onChanged: _busy
                          ? null
                          : (enabled) => _perform(
                              (app) => app.replaceSkill(
                                skill,
                                skill.copyWith(enabled: enabled),
                              ),
                            ),
                    )
                  : null,
              showChevron: !skill.hasBody,
            ),
        ],
      ),
    );
  }

  Widget _page(OxSkillStore? store) {
    final t = OxThemeScope.of(context);
    final skills = store?.skills ?? const <OxSkillEntry>[];
    final documents = skills.where((skill) => skill.hasBody).toList();
    final legacy = skills.where((skill) => !skill.hasBody).toList();
    final canImport = store != null && OxWorkspaceDocuments.supported;
    return OxPageScaffold(
      title: 'Skills 管理',
      children: [
        if (documents.isEmpty)
          OxCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('尚未导入技能', style: t.typography.cardTitle),
                SizedBox(height: t.spacing.xs),
                Text(
                  canImport ? '选择 SKILL.md，预览名称、说明和正文后添加。' : '当前环境无法打开技能文件。',
                  style: t.typography.bodyMuted,
                ),
                if (canImport) ...[
                  SizedBox(height: t.spacing.md),
                  OxButton(
                    label: '导入 SKILL.md',
                    icon: Icons.file_open_outlined,
                    onPressed: _busy ? null : () => _perform(_import),
                  ),
                ],
              ],
            ),
          )
        else ...[
          Padding(
            padding: EdgeInsets.only(bottom: t.spacing.xs),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: t.spacing.sm,
              runSpacing: t.spacing.xs,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('已导入技能', style: t.typography.label),
                    Text(
                      '已启用 ${store!.enabledDocuments.length} / ${documents.length}',
                      style: t.typography.bodyMuted,
                    ),
                  ],
                ),
                if (canImport)
                  OxButton(
                    label: '导入 SKILL.md',
                    size: OxButtonSize.compact,
                    tone: OxButtonTone.secondary,
                    onPressed: _busy ? null : () => _perform(_import),
                  ),
              ],
            ),
          ),
          _list(documents),
        ],
        if (legacy.isNotEmpty) ...[
          OxSectionHeader(
            title: '旧版登记',
            topPadding: t.spacing.md,
          ),
          _list(legacy),
        ],
        if (store != null) ...[
          OxSectionHeader(title: '技能库', topPadding: t.spacing.lg),
          OxCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (final (index, item) in _skillCatalog.indexed)
                  OxListTile(
                    title: item.title,
                    subtitle: item.description,
                    leading: const Icon(Icons.auto_stories_outlined),
                    showDivider: index + 1 < _skillCatalog.length,
                    trailing: store.byName(item.name)?.enabled == true &&
                            store.byName(item.name)?.hasBody == true
                        ? const Icon(Icons.check_rounded)
                        : OxButton(
                            label: '启用',
                            semanticLabel: '启用${item.title}',
                            size: OxButtonSize.compact,
                            tone: OxButtonTone.tintedCapsule,
                            onPressed: _busy
                                ? null
                                : () => _perform((app) => _enableSkill(app, item)),
                          ),
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final app = widget.providers;
    return app == null
        ? _page(null)
        : ListenableBuilder(
            listenable: app,
            builder: (context, _) => _page(app.skillStore),
          );
  }
}

class _SkillPreview extends StatelessWidget {
  const _SkillPreview({
    required this.skill,
    required this.action,
    this.message,
    this.deleting = false,
  });

  final OxSkillEntry skill;
  final String action;
  final String? message;
  final bool deleting;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Flexible(
          child: ListView(
            padding: EdgeInsets.zero,
            shrinkWrap: true,
            children: [
              SelectableText(skill.name, style: t.typography.cardTitle),
              if (skill.version.isNotEmpty)
                Text(
                  skill.version,
                  style: t.typography.label,
                ),
              if (skill.description.isNotEmpty) ...[
                SizedBox(height: t.spacing.xs),
                SelectableText(skill.description, style: t.typography.body),
              ],
              if (message != null) ...[
                SizedBox(height: t.spacing.sm),
                Text(message!, style: t.typography.bodyMuted),
              ],
              SizedBox(height: t.spacing.md),
              Text(
                skill.hasBody ? '技能正文' : '旧版记录尚无正文，可导入同名 SKILL.md。',
                style: t.typography.label,
              ),
              if (skill.hasBody) ...[
                SizedBox(height: t.spacing.xs),
                OxExcerptReader(
                  text: skill.body,
                  style: t.typography.body,
                  searchLabel: '查找技能正文',
                ),
              ],
            ],
          ),
        ),
        SizedBox(height: t.spacing.sm),
        Wrap(
          alignment: WrapAlignment.end,
          spacing: t.spacing.sm,
          runSpacing: t.spacing.xs,
          children: [
            if (!deleting)
              OxButton(
                label: '取消',
                tone: OxButtonTone.ghost,
                onPressed: () => Navigator.pop(context),
              ),
            if (deleting && skill.hasBody && OxWorkspaceDocuments.supported)
              OxButton(
                label: '导出 SKILL.md',
                icon: Icons.file_download_outlined,
                tone: OxButtonTone.secondary,
                onPressed: () => Navigator.pop(context, _SkillAction.export),
              ),
            OxButton(
              label: action,
              tone: deleting ? OxButtonTone.danger : OxButtonTone.primary,
              onPressed: () => Navigator.pop(
                context,
                deleting ? _SkillAction.remove : _SkillAction.install,
              ),
            ),
          ],
        ),
      ],
    );
  }
}
