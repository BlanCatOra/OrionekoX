import 'dart:async' show unawaited;

import 'package:orionekox/features/agent/operit_tag_picker.dart';
import 'package:orionekox/core/services/attachments/ox_workspace_documents.dart';
import 'package:orionekox/core/services/backup/ox_operit_role_importer.dart';
import 'package:orionekox/features/agent/prompt_profiles_page.dart';
import 'package:orionekox/features/agent/prompt_preview_sheet.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/agents/ox_prompt_block.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/memory/ox_memory_record.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

/// 编辑全局与 Agent 专用提示词模块，预览发送时的系统提示词。
class PersonaEditorPage extends StatefulWidget {
  const PersonaEditorPage({
    super.key,
    this.providers,
    this.agentId,
    this.sourceAvailable,
  });

  final OxAppProviders? providers;
  final String? agentId;
  final bool Function(OxMemoryRecord)? sourceAvailable;

  @override
  State<PersonaEditorPage> createState() => _PersonaEditorPageState();
}

class _PersonaEditorPageState extends State<PersonaEditorPage> {
  late List<OxPromptModule> _fallbackModules;
  final _pendingModuleSwitches = <(String?, String)>{};
  bool _shared = false;

  @override
  void initState() {
    super.initState();
    _fallbackModules = List<OxPromptModule>.of(OxPromptModule.defaultModules());
    widget.providers?.addListener(_onChanged);
  }

  @override
  void dispose() {
    widget.providers?.removeListener(_onChanged);
    super.dispose();
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  List<OxPromptModule> get _modules =>
      widget.providers?.promptModules ?? _fallbackModules;

  OxAgentSummary? get _targetAgent {
    final p = widget.providers;
    return p?.activeAgentById(widget.agentId ?? p.currentAgentId);
  }

  OxPromptPreview get _preview {
    final p = widget.providers;
    final agent = _targetAgent;
    if (p != null && agent != null) {
      return p.previewSystemPrompt(
        agent,
        sourceAvailable: widget.sourceAvailable,
      );
    }
    return (
      text: _fallbackModules
          .where((m) => m.enabled && m.content.trim().isNotEmpty)
          .map((m) => '## ${m.title}\n${m.content.trim()}')
          .join('\n\n'),
      notes: const [],
    );
  }

  Future<bool> _writeModule(
    OxPromptModule module, {
    String? agentId,
    bool remove = false,
  }) async {
    final p = widget.providers;
    if (p != null) {
      return agentId == null
          ? p.savePromptModule(module, remove: remove)
          : p.saveAgentPromptModule(agentId, module, remove: remove);
    }
    if (agentId != null) return false;
    final idx = _fallbackModules.indexWhere((m) => m.id == module.id);
    if (remove) {
      _fallbackModules.removeWhere(
        (entry) => entry.id == module.id && !entry.builtIn,
      );
    } else if (idx >= 0) {
      _fallbackModules[idx] = module;
    } else {
      _fallbackModules.add(module);
    }
    setState(() {});
    return true;
  }

  Future<void> _openModuleEditor({
    OxPromptModule? existing,
    String? agentId,
  }) async {
    final categories = <String>{
      if (agentId != null) '人设',
      '工具',
      '记忆',
      '应用',
      '自定义',
      ?existing?.category,
    };
    final agent = agentId == null
        ? _targetAgent
        : widget.providers?.activeAgentById(agentId);
    if (agentId != null && agent == null) {
      OxToast.show(context, '此 Agent 已归档或移除');
      return;
    }
    final variables = agent == null
        ? const <String>['{{assistant_name}}', '{{user_nickname}}']
        : widget.providers!.promptVariablesForAgent(agent).keys;
    var category = existing?.category ?? (agentId == null ? '自定义' : '人设');
    var saving = false, picking = false, enableImported = true;
    var showAdvanced = false;
    String? importedId;
    await OxSheet.show<void>(
      context,
      title: existing != null
          ? '编辑模块 · ${existing.title}'
          : (agentId == null ? '新增全局模块' : '新增模块 · ${agent!.name}'),
      child: OxModalControllers(
        create: () => <TextEditingController>[
          TextEditingController(text: existing?.title ?? ''),
          TextEditingController(text: existing?.content ?? ''),
          TextEditingController(text: existing?.description ?? ''),
          TextEditingController(
            text: (existing?.tokenBudget ?? 0) > 0
                ? existing!.tokenBudget.toString()
                : '',
          ),
        ],
        builder: (ctx, ctrls) {
          final titleCtrl = ctrls[0];
          final contentCtrl = ctrls[1];
          final descriptionCtrl = ctrls[2];
          final budgetCtrl = ctrls[3];
          return StatefulBuilder(
            builder: (ctx, setSheetState) {
              final t = OxThemeScope.of(ctx);
              final sp = t.spacing;
              final usesRoleVariables =
                  importedId != null ||
                  (existing != null &&
                      OxOperitRoleImporter.isImportedModule(existing.id));
              final availableVariables = usesRoleVariables
                  ? const ['{{char}}', '{{user}}']
                  : variables;
              Future<void> submit(
                OxPromptModule module, {
                bool remove = false,
              }) async {
                if (saving || picking) return;
                setSheetState(() => saving = true);
                final saved = importedId != null && agentId != null
                    ? await widget.providers!.addAgentPromptModule(
                        agentId,
                        module,
                      )
                    : await _writeModule(
                        module,
                        agentId: agentId,
                        remove: remove,
                      );
                if (!ctx.mounted) return;
                if (!saved) {
                  setSheetState(() => saving = false);
                  final exists =
                      importedId != null &&
                      widget.providers
                              ?.activeAgentById(agentId!)
                              ?.promptModules
                              .any((m) => m.id == importedId) ==
                          true;
                  OxToast.show(
                    ctx,
                    exists ? '此标签已添加，已有模块已保留' : '无法保存提示词模块，请重试',
                  );
                  return;
                }
                Navigator.of(ctx).pop();
                if (!remove && mounted) {
                  OxToast.show(
                    context,
                    '已保存「${module.title}」',
                    tone: OxToastTone.success,
                  );
                }
              }

              Future<void> importTag() async {
                final p = widget.providers;
                if (p == null || agentId == null || picking || saving) return;
                setSheetState(() => picking = true);
                try {
                  final selection = await pickOperitTags(ctx, p, agentId);
                  if (selection == null ||
                      !ctx.mounted ||
                      ModalRoute.isCurrentOf(ctx) == false) {
                    return;
                  }
                  final hasDraft =
                      ctrls.any((c) => c.text.isNotEmpty) || category != '自定义';
                  if (selection.savedCount > 0) {
                    if (!hasDraft) Navigator.of(ctx).pop();
                    if (mounted) {
                      OxToast.show(context, '已导入 ${selection.savedCount} 个标签');
                    }
                    return;
                  }
                  final tag = selection.tag!;
                  if (hasDraft) {
                    final accepted = await OxDialog.confirm(
                      ctx,
                      title: '替换当前模块草稿？',
                      message: '所选标签将填入编辑器。',
                      confirmLabel: '替换草稿',
                    );
                    if (!accepted ||
                        !ctx.mounted ||
                        ModalRoute.isCurrentOf(ctx) == false) {
                      return;
                    }
                  }
                  setSheetState(() {
                    importedId = tag.id;
                    enableImported = true;
                    categories.add(tag.category);
                    category = tag.category;
                    titleCtrl.text = tag.title;
                    contentCtrl.text = tag.content;
                    descriptionCtrl.text = tag.description;
                    budgetCtrl.clear();
                  });
                } on Exception catch (error) {
                  if (ctx.mounted && ModalRoute.isCurrentOf(ctx) != false) {
                    OxToast.show(
                      ctx,
                      error is FormatException ? error.message : '无法读取标签文件',
                    );
                  }
                } finally {
                  if (ctx.mounted) setSheetState(() => picking = false);
                }
              }

              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (existing == null &&
                      agentId != null &&
                      widget.providers != null &&
                      OxWorkspaceDocuments.supported)
                    OxListTile(
                      title: '从 Operit 标签导入',
                      leading: const Icon(Icons.file_upload_outlined, size: 19),
                      horizontalPadding: 0,
                      onTap: picking || saving ? null : importTag,
                    ),
                  OxTextField(label: '模块名称', controller: titleCtrl),
                  SizedBox(height: sp.md),
                  OxSelectField(
                    label: '模块分类',
                    options: {for (final value in categories) value: value},
                    value: category,
                    onChanged: picking || saving
                        ? null
                        : (value) => setSheetState(() => category = value),
                  ),
                  SizedBox(height: sp.md),
                  OxTextField(
                    label: '提示词内容',
                    controller: contentCtrl,
                    minLines: 4,
                    maxLines: 8,
                  ),
                  SizedBox(height: sp.sm),
                  OxListTile(
                    title: '模块选项',
                    horizontalPadding: 0,
                    showDivider: false,
                    trailing: Icon(
                      showAdvanced
                          ? Icons.expand_less_rounded
                          : Icons.expand_more_rounded,
                    ),
                    onTap: () =>
                        setSheetState(() => showAdvanced = !showAdvanced),
                  ),
                  if (showAdvanced) ...[
                    OxSelectField(
                      label: '插入变量',
                      options: {
                        for (final token in availableVariables) token: token,
                      },
                      value: null,
                      placeholder: '选择变量',
                      onChanged: (token) {
                        final value = contentCtrl.value;
                        final selection = value.selection;
                        final start = selection.isValid
                            ? selection.start
                            : value.text.length;
                        final end = selection.isValid
                            ? selection.end
                            : value.text.length;
                      final insert = [
                        if (start > 0 && value.text[start - 1].trim().isNotEmpty) ' ',
                        token,
                        if (end < value.text.length && value.text[end].trim().isNotEmpty) ' ',
                      ].join();
                        contentCtrl.value = TextEditingValue(
                        text: value.text.replaceRange(start, end, insert),
                          selection: TextSelection.collapsed(
                          offset: start + insert.length,
                          ),
                        );
                      },
                    ),
                    SizedBox(height: sp.md),
                    OxTextField(label: '模块说明', controller: descriptionCtrl),
                    SizedBox(height: sp.md),
                    OxTextField(
                      label: '正文 token 预算',
                      hint: '留空时使用全文',
                      controller: budgetCtrl,
                      keyboardType: TextInputType.number,
                    ),
                  ],
                  if (importedId != null)
                    OxListTile(
                      title: '保存后启用',
                      showChevron: false,
                      trailing: OxSwitch(
                        value: enableImported,
                        semanticLabel: '保存后启用',
                        onChanged: (value) =>
                            setSheetState(() => enableImported = value),
                      ),
                    ),
                  SizedBox(height: sp.md),
                  Row(
                    children: [
                      if (existing != null && !existing.builtIn) ...[
                        OxButton(
                          label: '删除',
                          tone: OxButtonTone.danger,
                          size: OxButtonSize.compact,
                          onPressed: saving
                              ? null
                              : () => submit(existing, remove: true),
                        ),
                        const SizedBox(width: 10),
                      ],
                      Expanded(
                        child: OxButton(
                          label: '保存模块',
                          expanded: true,
                          onPressed: saving || picking
                              ? null
                              : () {
                                  final title = titleCtrl.text.trim();
                                  final content = contentCtrl.text.trim();
                                  if (title.isEmpty || content.isEmpty) {
                                    OxToast.show(ctx, '请填写模块名称与内容');
                                    return;
                                  }
                                  final rawBudget = budgetCtrl.text.trim();
                                  final limit = rawBudget.isEmpty
                                      ? 0
                                      : int.tryParse(rawBudget);
                                  if (limit == null || limit < 0) {
                                    OxToast.show(ctx, '请输入非负整数预算');
                                    return;
                                  }
                                  unawaited(
                                    submit(
                                      OxPromptModule(
                                        tokenBudget: limit,
                                        id:
                                            importedId ??
                                            existing?.id ??
                                            'mod_custom_${DateTime.now().millisecondsSinceEpoch}',
                                        title: title,
                                        category: category,
                                        content: importedId == null
                                            ? content
                                            : contentCtrl.text,
                                        description: importedId == null
                                            ? descriptionCtrl.text.trim()
                                            : descriptionCtrl.text,
                                        enabled:
                                            existing?.enabled ?? enableImported,
                                        builtIn: existing?.builtIn ?? false,
                                      ),
                                    ),
                                  );
                                },
                        ),
                      ),
                    ],
                  ),
                ],
              );
            },
          );
        },
      ),
    );
  }

  Widget _moduleRow(
    BuildContext context,
    OxPromptModule module, {
    String? agentId,
    bool showDivider = true,
  }) {
    final t = OxThemeScope.of(context);
    final switchKey = (agentId, module.id);
    final saving = _pendingModuleSwitches.contains(switchKey);
    final protocol = module.isOxMd;
    final title = protocol ? 'OX.md' : module.title;
    final toggle = OxSwitch(
      value: module.enabled,
      semanticLabel: '启用 $title',
      onChanged: saving
          ? null
          : (enabled) async {
              setState(() => _pendingModuleSwitches.add(switchKey));
              final p = widget.providers;
              final saved = p == null
                  ? await _writeModule(
                      module.copyWith(enabled: enabled),
                      agentId: agentId,
                    )
                  : await p.setPromptModuleEnabled(
                      module.id,
                      enabled,
                      agentId: agentId,
                    );
              if (!mounted) return;
              setState(() => _pendingModuleSwitches.remove(switchKey));
              if (!saved) {
                OxToast.show(this.context, '无法保存提示词模块，请重试');
              }
            },
    );
    return OxListTile(
      title: title,
      leading: Icon(
        protocol ? Icons.code_rounded : Icons.extension_outlined,
        size: 19,
        color: t.colors.contentSecondary,
      ),
      showDivider: showDivider,
      onTap: saving
          ? null
          : protocol
          ? _openOxMdSheet
          : () => _openModuleEditor(existing: module, agentId: agentId),
      showChevron: true,
      trailing: protocol
          ? Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                OxButton(
                  label: '编辑',
                  size: OxButtonSize.compact,
                  tone: OxButtonTone.ghost,
                  onPressed: saving
                      ? null
                      : () => _openModuleEditor(
                          existing: module,
                          agentId: agentId,
                        ),
                ),
                toggle,
              ],
            )
          : toggle,
    );
  }

  Future<void> _openOxMdSheet() async {
    final t = OxThemeScope.of(context);
    final agent = _targetAgent;
    final providers = widget.providers;
    final harness = agent != null && providers?.agentUsesHarness(agent) == true;
    final oxMd = agent == null
        ? ''
        : providers!.buildAgentOxMdContext(agent, includeWorkspaceCounts: true);
    final empty = agent == null
        ? '尚未选择 Agent'
        : (harness ? '此会话的工具由 Harness 提供' : '此 Agent 当前没有可用的本机工具');
    await showOxPromptDocument(
      context,
      title: 'OX.md',
      text: oxMd,
      empty: empty,
      searchLabel: '查找 OX.md',
      copyLabel: '复制 OX.md',
      copied: '已复制 OX.md',
      style: t.typography.mono.copyWith(
        fontSize: t.typography.sp(11.8, max: 16.0),
        height: 1.5,
      ),
    );
  }

  void _openPreviewSheet() =>
      showOxPromptPreview(context, _preview, name: _targetAgent?.name);

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;
    final modules = _modules;
    final agent = _targetAgent;
    if (widget.agentId != null && agent == null) {
      return const OxPageScaffold(
        title: '人设与资料',
        children: [Text('此 Agent 已归档或移除')],
      );
    }
    final providers = widget.providers;

    Widget group(OxAgentSummary? owner) {
      final entries = (owner?.promptModules ?? modules)
          .where((entry) => entry.writingStyle == null && !entry.isOxMd)
          .toList(growable: false);
      final rows = [
        if (owner != null && providers != null)
          OxListTile(
            title: '高级提示词配置',
            leading: const Icon(Icons.tune_rounded, size: 19),
            showChevron: true,
            onTap: () => Navigator.of(context).push(
              OxPageRoute<void>(
                builder: (_) => OxPromptProfilesPage(
                  providers: providers,
                  agentId: owner.id,
                  sourceAvailable: widget.sourceAvailable,
                ),
              ),
            ),
          ),
        for (final (index, module) in entries.indexed)
          _moduleRow(
            context,
            module,
            agentId: owner?.id,
            showDivider: index + 1 < entries.length,
          ),
      ];
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          OxSectionHeader(
            title: owner == null ? '共享模块' : owner.name,
            trailing: OxButton(
              label: '添加模块',
              icon: Icons.add_rounded,
              tone: OxButtonTone.tintedCapsule,
              size: OxButtonSize.compact,
              onPressed: () => _openModuleEditor(agentId: owner?.id),
            ),
          ),
          if (rows.isNotEmpty)
            OxCard(
              padding: EdgeInsets.zero,
              child: Column(children: rows),
            ),
        ],
      );
    }

    return OxPageScaffold(
      title: '人设与资料',
      trailing: OxButton(
        label: '预览',
        tone: OxButtonTone.ghost,
        size: OxButtonSize.compact,
        onPressed: _openPreviewSheet,
      ),
      children: [
        if (widget.agentId == null && agent != null) ...[
          OxSegmentedControl<bool>(
            items: const [
              OxSegmentItem(value: false, label: '当前 Agent'),
              OxSegmentItem(value: true, label: '共享资料'),
            ],
            selectedValue: _shared,
            onChanged: (value) => setState(() => _shared = value),
          ),
          SizedBox(height: sp.md),
        ],
        if (modules.where((module) => module.isOxMd).firstOrNull
            case final protocol?) ...[
          OxCard(
            padding: EdgeInsets.zero,
            child: _moduleRow(context, protocol, showDivider: false),
          ),
          SizedBox(height: sp.md),
        ],
        group(_shared ? null : agent),
      ],
    );
  }
}
