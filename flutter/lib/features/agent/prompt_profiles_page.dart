import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/agents/ox_prompt_profiles.dart';
import 'package:orionekox/core/services/attachments/ox_workspace_documents.dart';
import 'package:orionekox/core/services/memory/ox_memory_record.dart';
import 'package:orionekox/core/services/ox_file_picker_service.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/agent/prompt_preview_sheet.dart';
import 'package:orionekox/features/agent/prompt_profile_import_sheet.dart';
import 'package:orionekox/features/agent/prompt_profile_blocks_sheet.dart';
import 'package:orionekox/features/agent/prompt_profile_match_preview.dart';

enum _ProfileAction {
  addRule('添加匹配'),
  duplicate('复制配置'),
  editJson('编辑 JSON'),
  fallback('设为后备'),
  remove('移除');

  const _ProfileAction(this.label);
  final String label;
}

class OxPromptProfilesPage extends StatefulWidget {
  const OxPromptProfilesPage({
    super.key,
    required this.providers,
    required this.agentId,
    this.sourceAvailable,
  });
  final OxAppProviders providers;
  final String agentId;
  final bool Function(OxMemoryRecord)? sourceAvailable;
  @override
  State<OxPromptProfilesPage> createState() => _OxPromptProfilesPageState();
}

class _OxPromptProfilesPageState extends State<OxPromptProfilesPage> {
  late OxPromptProfiles initial, draft;
  static const pretty = JsonEncoder.withIndent('  ');
  bool saving = false, exporting = false;
  @override
  void initState() {
    super.initState();
    initial =
        widget.providers.activeAgentById(widget.agentId)?.promptProfiles ??
        const OxPromptProfiles();
    draft = initial;
    widget.providers.addListener(_refresh);
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    widget.providers.removeListener(_refresh);
    super.dispose();
  }

  Future<void> _save() async {
    if (saving) return;
    setState(() => saving = true);
    final ok = await widget.providers.savePromptProfiles(
      widget.agentId,
      initial,
      draft,
    );
    if (!mounted) return;
    setState(() => saving = false);
    if (ModalRoute.of(context)?.isCurrent != true) return;
    if (ok) {
      Navigator.pop(context);
      return;
    }
    OxToast.show(
      context,
      '保存失败。请检查存储，若配置已在其他页面更改，请重新打开。',
      tone: OxToastTone.error,
    );
  }

  Future<void> _export() async {
    if (exporting || draft.unreadable != null || draft.isEmpty) return;
    setState(() => exporting = true);
    try {
      final saved = await OxWorkspaceDocuments.save(
        'orionekox-prompt-profiles.json',
        jsonEncode(draft.toJson()),
        bom: false,
      );
      if (mounted && saved && ModalRoute.of(context)?.isCurrent == true) {
        OxToast.show(context, '已导出当前草稿');
      }
    } on Exception catch (error) {
      if (mounted && ModalRoute.of(context)?.isCurrent == true) {
        OxToast.show(
          context,
          error is FormatException ? error.message : '导出失败，请重新选择保存位置',
          tone: OxToastTone.error,
        );
      }
    } finally {
      if (mounted) setState(() => exporting = false);
    }
  }

  String _newProfileId() {
    final used = {for (final profile in draft.profiles) profile.id};
    var next = DateTime.now().microsecondsSinceEpoch;
    while (used.contains('profile_$next')) {
      next++;
    }
    return 'profile_$next';
  }

  Future<void> _newProfile() async {
    final created = await OxSheet.show<OxPromptProfile>(
      context,
      title: '新建提示词配置',
      child: OxModalControllers(
        create: () => [TextEditingController(), TextEditingController()],
        builder: (sheet, c) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            OxTextField(label: '配置名称', controller: c[0]),
            OxTextField(
              label: '系统指令',
              controller: c[1],
              minLines: 2,
              maxLines: 6,
            ),
            OxButton(
              label: '添加到草稿',
              onPressed: () {
                final name = c[0].text.trim();
                if (name.isEmpty) {
                  OxToast.show(sheet, '请输入配置名称');
                  return;
                }
                Navigator.pop(
                  sheet,
                  OxPromptProfile(
                    id: _newProfileId(),
                    name: name,
                    blocks: [
                      if (c[1].text.trim().isNotEmpty)
                        OxProfileBlock(key: 'system', content: c[1].text),
                    ],
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
    if (mounted && created != null) {
      setState(() => draft = draft.importText(jsonEncode(created.toJson())));
    }
  }

  Future<void> _editBlocks(OxPromptProfile profile) async {
    final edited = await showOxProfileBlocks(context, profile);
    if (mounted && edited != null) {
      setState(
        () => draft = draft.mergeBundle(OxPromptProfiles(profiles: [edited])),
      );
    }
  }

  Future<void> _copyProfile(OxPromptProfile profile) async {
    final name = await OxDialog.prompt(
      context,
      title: '复制配置',
      label: '配置名称',
      initialValue: '${profile.name} 副本',
      confirmLabel: '添加',
    );
    if (!mounted || name == null) return;
    if (name.isEmpty) {
      OxToast.show(context, '请输入配置名称');
      return;
    }
    final copy = profile.duplicate(id: _newProfileId(), name: name);
    setState(() => draft = draft.change(profiles: [...draft.profiles, copy]));
  }

  Future<void> _profileActions(
    BuildContext anchor,
    OxPromptProfile profile,
  ) async {
    final selected = await OxSheet.show<_ProfileAction>(
      context,
      title: profile.name,
      trigger: anchor,
      child: Builder(
        builder: (sheet) => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final action in _ProfileAction.values)
              OxListTile(
                title: action.label,
                destructive: action == _ProfileAction.remove,
                showDivider: action != _ProfileAction.remove,
                onTap: () => Navigator.pop(sheet, action),
              ),
          ],
        ),
      ),
    );
    if (!mounted || !anchor.mounted || selected == null) return;
    switch (selected) {
      case _ProfileAction.addRule:
        await _rule(profile);
      case _ProfileAction.duplicate:
        await _copyProfile(profile);
      case _ProfileAction.editJson:
        await _editText(profile: profile);
      case _ProfileAction.fallback:
        setState(() => draft = draft.setFallback(profile.id));
      case _ProfileAction.remove:
        setState(() => draft = draft.remove(profile.id));
    }
  }

  Future<void> _rule(OxPromptProfile profile, {OxProfileRule? existing}) async {
    var source = existing?.source ?? '';
    var fallback = existing?.providerDefault ?? false;
    final picked = await OxSheet.show<OxProfileRule>(
      context,
      title: '匹配「${profile.name}」',
      child: OxModalControllers(
        create: () => [
          TextEditingController(text: existing?.provider ?? ''),
          TextEditingController(text: existing?.model ?? ''),
          TextEditingController(text: existing?.reasoning ?? ''),
          TextEditingController(text: (existing?.priority ?? 100).toString()),
        ],
        builder: (sheet, c) => StatefulBuilder(
          builder: (ctx, refresh) {
            final t = OxThemeScope.of(ctx);
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                OxTextField(
                  label: '服务商 ID',
                  hint: '留空匹配所有服务商',
                  controller: c[0],
                ),
                OxListTile(
                  title: '用作服务商默认',
                  trailing: OxSwitch(
                    value: fallback,
                    semanticLabel: '用作服务商默认',
                    onChanged: (v) => refresh(() => fallback = v),
                  ),
                ),
                if (!fallback) ...[
                  OxTextField(
                    label: '模型模式',
                    hint: '支持 * 通配符',
                    controller: c[1],
                  ),
                  OxTextField(
                    label: '思考等级',
                    hint: '如 xhigh，留空匹配任意等级',
                    controller: c[2],
                  ),
                  SizedBox(height: t.spacing.sm),
                  Text('来源', style: t.typography.label),
                  OxChoiceChipGroup<String>(
                    compact: true,
                    items: [
                      for (final e in const {
                        '': '任意',
                        'chat': '对话',
                        'tool': '工具轮',
                        'voice': '语音',
                        'workflow': '工作流',
                      }.entries)
                        OxSegmentItem(value: e.key, label: e.value),
                    ],
                    selectedValue: source,
                    onChanged: (v) => refresh(() => source = v),
                  ),
                ],
                OxTextField(
                  label: '优先级',
                  hint: '数字越小越优先',
                  controller: c[3],
                  keyboardType: TextInputType.number,
                ),
                OxButton(
                  label: '应用匹配',
                  onPressed: () {
                    final priority = int.tryParse(c[3].text.trim());
                    if (priority == null) {
                      OxToast.show(ctx, '优先级需要整数');
                      return;
                    }
                    Navigator.pop(
                      ctx,
                      OxProfileRule(
                        profileId: profile.id,
                        provider: c[0].text.trim(),
                        model: c[1].text.trim(),
                        reasoning: c[2].text.trim(),
                        source: source,
                        priority: priority,
                        providerDefault: fallback,
                      ),
                    );
                  },
                ),
              ],
            );
          },
        ),
      ),
    );
    if (!mounted || picked == null) return;
    final next = List.of(draft.rules);
    if (existing == null) {
      next.add(picked);
    } else {
      next[next.indexOf(existing)] = picked;
    }
    setState(() => draft = draft.change(rules: next));
  }

  Future<void> _selectFile(
    BuildContext sheet,
    TextEditingController ctrl,
  ) async {
    final picked = await OxFilePickerService().pickFiles(allowMultiple: false);
    if (!sheet.mounted ||
        ModalRoute.of(sheet)?.isCurrent != true ||
        picked.outcome == OxPickOutcome.cancelled) {
      return;
    }
    if (picked.outcome != OxPickOutcome.selected || picked.files.isEmpty) {
      OxToast.show(
        sheet,
        picked.message ?? '无法读取所选文件',
        tone: OxToastTone.error,
      );
      return;
    }
    final String text;
    try {
      text = await picked.files.single.readUtf8();
    } on Exception {
      if (sheet.mounted && ModalRoute.of(sheet)?.isCurrent == true) {
        OxToast.show(
          sheet,
          '请选择不超过 16 MiB 的 UTF-8 JSON 文件',
          tone: OxToastTone.error,
        );
      }
      return;
    }
    if (!sheet.mounted || ModalRoute.of(sheet)?.isCurrent != true) return;
    try {
      if (!await _previewBundle(sheet, jsonDecode(text.trim())) &&
          sheet.mounted) {
        ctrl.text = text;
      }
    } on FormatException catch (error) {
      if (!sheet.mounted) return;
      ctrl.text = text;
      OxToast.show(sheet, error.message, tone: OxToastTone.error);
    }
  }

  Future<bool> _previewBundle(BuildContext sheet, Object? data) async {
    if (data is! Map<String, dynamic> ||
        data['format_version'] != 1 ||
        data['profiles'] is! List ||
        data['enabled'] is! bool ||
        data['rules'] is! List) {
      return false;
    }
    final bundle = OxPromptProfiles.fromJson(data);
    final agent = widget.providers.activeAgentById(widget.agentId);
    if (agent == null) {
      OxToast.show(sheet, '此 Agent 已归档或移除', tone: OxToastTone.error);
      return true;
    }
    FocusScope.of(sheet).unfocus();
    final applied = await showOxPromptProfileImport(
      sheet,
      agentName: agent.name,
      draft: draft,
      bundle: bundle,
      matchContext: widget.providers.promptProfileContext(agent),
    );
    if (sheet.mounted &&
        ModalRoute.of(sheet)?.isCurrent == true &&
        applied != null) {
      Navigator.pop(sheet, applied);
    }
    return true;
  }

  Future<void> _editText({OxPromptProfile? profile, bool rules = false}) async {
    var importing = false;
    final text = rules
        ? pretty.convert(draft.rules.map((r) => r.toJson()).toList())
        : profile == null
        ? ''
        : pretty.convert(profile.toJson());
    final next = await OxSheet.show<OxPromptProfiles>(
      context,
      title: rules
          ? '编辑匹配规则'
          : profile == null
          ? '导入提示词配置'
          : '编辑「${profile.name}」',
      child: OxModalControllers(
        create: () => [TextEditingController(text: text)],
        builder: (sheet, controllers) {
          final t = OxThemeScope.of(sheet);
          final ctrl = controllers.single;
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              OxTextField(
                label: rules ? '规则 JSON' : '配置 JSON',
                hint: rules ? '服务商、模型、思考等级、来源' : '粘贴旧版配置或配置集',
                controller: ctrl,
                minLines: 4,
                maxLines: 9,
              ),
              SizedBox(height: t.spacing.sm),
              if (profile != null)
                Text('修改内容后提高 version，再应用到草稿。', style: t.typography.bodyMuted),
              Wrap(
                spacing: t.spacing.xs,
                runSpacing: t.spacing.xs,
                alignment: WrapAlignment.end,
                children: [
                  if (profile == null && !rules)
                    OxButton(
                      label: '选择文件',
                      tone: OxButtonTone.secondary,
                      onPressed: () async {
                        if (importing) return;
                        importing = true;
                        try {
                          await _selectFile(sheet, ctrl);
                        } finally {
                          importing = false;
                        }
                      },
                    ),
                  OxButton(
                    label: '取消',
                    tone: OxButtonTone.ghost,
                    onPressed: () => Navigator.pop(sheet),
                  ),
                  OxButton(
                    label: '应用到草稿',
                    onPressed: () async {
                      if (importing) return;
                      importing = true;
                      try {
                        final text = ctrl.text.trim();
                        final value = jsonDecode(text);
                        if (profile == null &&
                            !rules &&
                            await _previewBundle(sheet, value)) {
                          return;
                        }
                        if (!sheet.mounted ||
                            ModalRoute.of(sheet)?.isCurrent != true) {
                          return;
                        }
                        if (rules && value is! List) {
                          throw const FormatException('匹配规则需要 JSON 列表');
                        }
                        if (profile != null &&
                            (value is! Map || value['id'] != profile.id)) {
                          throw const FormatException('编辑现有配置时请保留 ID');
                        }
                        final next = rules
                            ? draft.change(rules: const []).importText(text)
                            : draft.importText(text);
                        Navigator.pop(sheet, next);
                      } on FormatException catch (error) {
                        if (!sheet.mounted) return;
                        OxToast.show(
                          sheet,
                          error.message,
                          tone: OxToastTone.error,
                        );
                      } finally {
                        importing = false;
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
    if (mounted && next != null) setState(() => draft = next);
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final agent = widget.providers.activeAgentById(widget.agentId);
    if (agent == null) {
      return const OxPageScaffold(
        title: '高级提示词配置',
        children: [Text('此 Agent 已归档或移除')],
      );
    }
    final current = widget.providers.promptProfileContext(agent);
    final saved = agent.promptProfiles;
    final savedMatch = oxProfileMatchSummary(saved, saved.select(current));
    final draftSelection = draft.selectRule(current);
    final draftMatch = oxProfileMatchSummary(draft, draftSelection?.match);
    final hasDraft = !identical(draft, saved);
    return OxPageScaffold(
      title: '高级提示词配置',
      trailing: OxButton(
        label: '保存',
        size: OxButtonSize.compact,
        onPressed: saving ? null : _save,
      ),
      children: [
        OxListTile(
          title: '使用匹配规则',
          subtitle: [
            '已保存 · $savedMatch',
            if (hasDraft) '草稿 · $draftMatch',
          ].join('\n'),
          trailing: OxSwitch(
            value: draft.enabled,
            semanticLabel: '使用匹配规则',
            onChanged: draft.profiles.isEmpty
                ? null
                : (v) => setState(() => draft = draft.change(enabled: v)),
          ),
        ),
        if (draft.unreadable != null)
          Text(
            '已保存的配置格式暂不支持。可复制原文，新建或导入后保存会替换原配置。',
            style: t.typography.bodyMuted,
          ),
        if (draft.profiles.any(
          (p) =>
              p.memoryBinding == 'query' &&
              p.blocks.any((b) => b.key == 'memory_top' && b.enabled),
        ))
          OxListTile(
            title: '允许请求附带召回摘要',
            subtitle: '使用当前问题在此 Agent 获准分享的记忆中检索。',
            trailing: OxSwitch(
              value: draft.includeRecall,
              semanticLabel: '允许请求附带召回摘要',
              onChanged: (v) =>
                  setState(() => draft = draft.change(includeRecall: v)),
            ),
          ),
        SizedBox(height: t.spacing.md),
        for (final profile in draft.profiles)
          OxCard(
            key: ValueKey(profile.id),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(profile.name, style: t.typography.cardTitle),
                          Text(
                            'v${profile.version} · ${profile.blocks.length} 个块',
                            style: t.typography.bodyMuted,
                          ),
                        ],
                      ),
                    ),
                    Builder(
                      builder: (anchor) => OxIconButton(
                        icon: Icons.more_horiz_rounded,
                        semanticLabel: '${profile.name}的配置操作',
                        tooltip: '配置操作',
                        onPressed: saving
                            ? null
                            : () => _profileActions(anchor, profile),
                      ),
                    ),
                  ],
                ),
                for (final r in draft.rules.where(
                  (r) => r.profileId == profile.id,
                ))
                  OxListTile(
                    title: oxProfileRuleLabel(r),
                    subtitle: [
                      if (r.providerDefault || !r.globalDefault)
                        '优先级 ${r.priority}',
                      if (identical(r, draftSelection?.rule))
                        hasDraft ? '草稿命中' : '已保存命中',
                    ].join(' · '),
                    onTap: () => _rule(profile, existing: r),
                  ),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: OxButton(
                    label: '编辑提示词',
                    tone: OxButtonTone.secondary,
                    size: OxButtonSize.compact,
                    onPressed: saving ? null : () => _editBlocks(profile),
                  ),
                ),
              ],
            ),
          ),
        SizedBox(height: t.spacing.md),
        Wrap(
          spacing: t.spacing.sm,
          runSpacing: t.spacing.sm,
          children: [
            OxButton(label: '新建配置', onPressed: _newProfile),
            OxButton(
              label: '导入配置',
              tone: OxButtonTone.secondary,
              onPressed: () => _editText(),
            ),
            if (draft.profiles.isNotEmpty)
              OxButton(
                label: '编辑匹配规则',
                tone: OxButtonTone.secondary,
                onPressed: () => _editText(rules: true),
              ),
            OxButton(
              label: '预览匹配与请求',
              tone: OxButtonTone.secondary,
              onPressed: () => showOxPromptMatchPreview(
                context,
                providers: widget.providers,
                agentId: agent.id,
                draft: draft,
                sourceAvailable: widget.sourceAvailable,
              ),
            ),
            if (!draft.isEmpty &&
                draft.unreadable == null &&
                OxWorkspaceDocuments.supported)
              OxButton(
                label: '导出 JSON',
                tone: OxButtonTone.secondary,
                onPressed: exporting ? null : _export,
              ),
            if (!draft.isEmpty || draft.unreadable != null)
              OxButton(
                label: '复制配置集',
                tone: OxButtonTone.ghost,
                onPressed: () => copyOxPromptText(
                  context,
                  pretty.convert(draft.stored),
                  '已复制配置集',
                ),
              ),
          ],
        ),
        if (!draft.isEmpty &&
            draft.unreadable == null &&
            OxWorkspaceDocuments.supported)
          Padding(
            padding: EdgeInsets.only(top: t.spacing.sm),
            child: Text('导出此页的配置草稿，包含尚未保存的修改。', style: t.typography.bodyMuted),
          ),
      ],
    );
  }
}
