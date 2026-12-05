import 'dart:async' show unawaited;

import 'package:orionekox/features/agent/casual_dictionary_sheet.dart';
import 'package:orionekox/features/agent/prompt_scope_sheet.dart';
import 'package:orionekox/features/agent/operit_tag_picker.dart';
import 'package:orionekox/features/agent/prompt_module_library_sheet.dart';
import 'package:orionekox/core/services/attachments/ox_workspace_documents.dart';
import 'package:orionekox/core/services/backup/ox_operit_role_importer.dart';
import 'package:orionekox/features/agent/prompt_profiles_page.dart';
import 'package:orionekox/features/agent/prompt_preview_sheet.dart';
import 'package:orionekox/features/agent/writing_style_sheet.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/agents/ox_prompt_block.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/memory/ox_memory_record.dart';
import 'package:orionekox/core/services/tools/ox_tool_guides.dart';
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
  /// 随包内置的 6 份工具指南：界面上全部列出，点开即读全文。
  static const _guideTitles = <String, String>{
    OxToolGuides.tools: '工具指南',
    OxToolGuides.memory: '记忆指南',
    OxToolGuides.app: '应用与作品指南',
    'ox-container.md': '本机容器指南',
    'ox-devices.md': '设备与副屏指南',
    'netease-cloud-music.md': '网易云音乐指南',
  };

  late List<OxPromptModule> _fallbackModules;
  final _pendingModuleSwitches = <(String?, String)>{};
  bool _shared = true;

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
    OxPromptModule? expected,
    bool add = false,
  }) async {
    final p = widget.providers;
    if (p != null) {
      return add
          ? p.addPromptModules([module], agentId: agentId)
          : p.savePromptModule(
              module,
              agentId: agentId,
              remove: remove,
              expected: expected,
            );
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

  List<(OxAgentSummary, OxPromptModule)> _copySources(OxAgentSummary? target) {
    final providers = widget.providers;
    if (target == null || providers == null) return const [];
    final installed = target.promptModules.map((module) => module.id).toSet();
    return [
      for (final agent in providers.agents)
        if (!agent.archived && agent.id != target.id)
          for (final module in agent.promptModules)
            if (module.canReorder && !installed.contains(module.id))
              (agent, module),
    ];
  }

  Future<void> _addModule(OxAgentSummary? target) async {
    final agentId = target?.id;
    final providers = widget.providers;
    final route = ModalRoute.of(context);
    final canImport = OxWorkspaceDocuments.supported;
    final sources = _copySources(target);
    bool isCurrent() =>
        mounted &&
        route?.isCurrent != false &&
        identical(providers, widget.providers) &&
        (agentId == null || _targetAgent?.id == agentId);

    final choice = await showOxPromptModuleLibrary(
      context,
      canImportFile: canImport,
      canImportOperit: canImport && agentId != null && providers != null,
      canCopy: sources.isNotEmpty,
    );
    if (!mounted || choice == null || !isCurrent()) return;
    try {
      OxPromptModule? initial;
      switch (choice.source) {
        case OxPromptModuleSource.blank:
          break;
        case OxPromptModuleSource.template:
          initial = choice.template;
        case OxPromptModuleSource.file:
          final doc = await OxWorkspaceDocuments.open(
            extensions: ['md', 'txt', 'markdown'],
          );
          if (doc == null || !isCurrent()) return;
          final name = OxWorkspaceDocuments.displayName(doc) ?? '资料';
          initial = OxPromptModule(
            id: '',
            title: name.replaceFirst(
              RegExp(r'\.(md|txt|markdown)$', caseSensitive: false),
              '',
            ),
            category: agentId == null ? '自定义' : '人设',
            content: doc.content,
          );
        case OxPromptModuleSource.operit:
          final selection = await pickOperitTags(context, providers!, agentId!);
          if (!mounted || selection == null || !isCurrent()) return;
          if (selection.savedCount > 0) {
            return;
          }
          initial = selection.tag;
        case OxPromptModuleSource.copy:
          final selected = await showOxSearchPicker(
            context,
            title: '从其他 Agent 复制',
            choices: {
              for (final (i, (agent, module)) in sources.indexed)
                '$i': '${module.title} · ${agent.name}',
            },
            selectedId: '',
            searchHint: sources.length > 5 ? '搜索模块' : null,
            showIdentifiers: false,
            emptyLabel: '没有匹配的模块',
          );
          if (!mounted || selected == null || !isCurrent()) return;
          final (source, module) = sources[int.parse(selected)];
          if (providers!
                  .activeAgentById(source.id)
                  ?.promptModules
                  .contains(module) !=
              true) {
            OxToast.show(context, '源模块已更新，请重新选择');
            return;
          }
          initial = module;
      }
      if (mounted && isCurrent()) {
        await _openModuleEditor(agentId: agentId, initial: initial);
      }
    } on Exception catch (error) {
      if (mounted && isCurrent()) {
        OxToast.show(
          context,
          error is FormatException ? error.message : '未能读取资料',
        );
      }
    }
  }

  Future<void> _openModuleEditor({
    OxPromptModule? existing,
    OxPromptModule? initial,
    String? agentId,
  }) async {
    final draft = existing ?? initial;
    final categories = <String>{
      if (agentId != null) '人设',
      '工具',
      '记忆',
      '应用',
      '运行环境',
      '自定义',
      ?draft?.category,
    };
    final agent = agentId == null
        ? _targetAgent
        : widget.providers?.activeAgentById(agentId);
    if (agentId != null && agent == null) {
      OxToast.show(context, '此 Agent 已归档或移除');
      return;
    }
    final values = agent == null
        ? const {'{{assistant_name}}': '助手', '{{user_nickname}}': '用户'}
        : widget.providers!.promptVariablesForAgent(agent);
    var category = draft?.category ?? (agentId == null ? '自定义' : '人设');
    var agentIds = draft?.agentIds;
    var environment = draft?.environment ?? OxPromptEnvironment.any;
    var saving = false, picking = false, enableOnSave = draft?.enabled ?? true;
    var showAdvanced = false;
    final draftId = switch (draft?.id) {
      final String id when id.isNotEmpty => id,
      _ => 'mod_custom_${DateTime.now().microsecondsSinceEpoch}',
    };
    String? importedId;
    await OxSheet.show<void>(
      context,
      title: existing != null
          ? '编辑模块 · ${existing.title}'
          : (agentId == null ? '新增共享模块' : '新增模块 · ${agent!.name}'),
      child: OxModalControllers(
        create: () => <TextEditingController>[
          TextEditingController(text: draft?.title ?? ''),
          TextEditingController(text: draft?.content ?? ''),
          TextEditingController(text: draft?.description ?? ''),
          TextEditingController(
            text: (draft?.tokenBudget ?? 0) > 0
                ? draft!.tokenBudget.toString()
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
              final usesRoleVariables = OxOperitRoleImporter.isImportedModule(
                importedId ?? draftId,
              );
              final availableVariables = usesRoleVariables
                  ? const ['{{char}}', '{{user}}']
                  : values.keys;
              Future<void> submit(
                OxPromptModule module, {
                bool remove = false,
              }) async {
                if (saving || picking) return;
                setSheetState(() => saving = true);
                final saved = await _writeModule(
                  module,
                  agentId: agentId,
                  remove: remove,
                  expected: existing,
                  add: existing == null,
                );
                if (!ctx.mounted || ModalRoute.isCurrentOf(ctx) == false) {
                  return;
                }
                if (!saved) {
                  setSheetState(() => saving = false);
                  final exists =
                      existing == null &&
                      agentId != null &&
                      widget.providers
                              ?.activeAgentById(agentId)
                              ?.promptModules
                              .any((m) => m.id == module.id) ==
                          true;
                  OxToast.show(ctx, exists ? '此模块已添加' : '未保存更改，请核对模块后重试');
                  return;
                }
                Navigator.of(ctx).pop();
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
                  final hasDraft = ctrls.any((c) => c.text.isNotEmpty);
                  if (selection.savedCount > 0) {
                    if (hasDraft) {
                      OxToast.show(ctx, '已导入 ${selection.savedCount} 个标签');
                    } else {
                      Navigator.of(ctx).pop();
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
                    enableOnSave = tag.enabled;
                    categories.add(tag.category);
                    category = tag.category;
                    environment = tag.environment;
                    titleCtrl.text = tag.title;
                    contentCtrl.text = tag.content;
                    descriptionCtrl.text = tag.description;
                    budgetCtrl.text = tag.tokenBudget > 0
                        ? tag.tokenBudget.toString()
                        : '';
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

              int? readBudget() {
                final raw = budgetCtrl.text.trim();
                final budget = raw.isEmpty ? 0 : int.tryParse(raw);
                if (budget == null || budget < 0) {
                  OxToast.show(ctx, '请输入非负整数预算');
                  return null;
                }
                return budget;
              }

              void previewDraft() {
                final budget = readBudget();
                if (budget == null) return;
                final title = titleCtrl.text.trim();
                final expanded = OxPromptBlock.expand(
                  title: title.isEmpty ? '当前模块' : title,
                  source: contentCtrl.text,
                  values: {
                    ...values,
                    '{{char}}': agent?.name ?? '助手',
                    '{{user}}': switch (values['{{user_nickname}}']) {
                      final String name when name.isNotEmpty => name,
                      _ => '用户',
                    },
                    if (values['{{current_date}}'] case final String date)
                      '{{date}}': date,
                  },
                  tokenBudget: budget,
                  syntax: usesRoleVariables
                      ? OxPromptSyntax.roleCard
                      : OxPromptSyntax.module,
                );
                showOxPromptDocument(
                  ctx,
                  title: '模块预览',
                  text: expanded.text,
                  empty: '模块正文为空',
                  searchLabel: '查找正文',
                  copyLabel: '复制正文',
                  copied: '已复制正文',
                  notes: expanded.notes,
                );
              }

              final guide = switch (existing?.id) {
                'mod_tools' when existing!.builtIn => OxToolGuides.tools,
                'mod_memory' when existing!.builtIn => OxToolGuides.memory,
                _ => null,
              };
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (agentId == null && widget.providers != null) ...[
                    OxListTile(
                      title: '适用范围',
                      subtitle: promptScopeLabel(widget.providers!, agentIds),
                      horizontalPadding: 0,
                      showChevron: true,
                      onTap: saving || picking
                          ? null
                          : () async {
                              final selection = await showPromptScope(
                                ctx,
                                widget.providers!,
                                agentIds,
                              );
                              if (selection != null && ctx.mounted) {
                                setSheetState(
                                  () => agentIds = selection.agentIds,
                                );
                              }
                            },
                    ),
                    SizedBox(height: sp.sm),
                  ],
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
                  Wrap(
                    spacing: sp.sm,
                    runSpacing: sp.xs,
                    children: [
                      ValueListenableBuilder<TextEditingValue>(
                        valueListenable: contentCtrl,
                        builder: (_, value, _) => OxButton(
                          label: '预览正文',
                          icon: Icons.visibility_outlined,
                          tone: OxButtonTone.ghost,
                          size: OxButtonSize.compact,
                          onPressed:
                              saving || picking || value.text.trim().isEmpty
                              ? null
                              : previewDraft,
                        ),
                      ),
                      if (guide != null)
                        OxButton(
                          label: '查看 $guide',
                          tone: OxButtonTone.ghost,
                          size: OxButtonSize.compact,
                          onPressed: () => _openGuide(ctx, guide),
                        ),
                      if (existing == null &&
                          agentId != null &&
                          widget.providers != null &&
                          OxWorkspaceDocuments.supported)
                        OxButton(
                          label: '从 Operit 标签导入',
                          icon: Icons.label_outline_rounded,
                          tone: OxButtonTone.ghost,
                          size: OxButtonSize.compact,
                          onPressed: picking || saving ? null : importTag,
                        ),
                    ],
                  ),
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
                      label: '运行环境',
                      options: {
                        for (final item in OxPromptEnvironment.values)
                          item.name: item.label,
                      },
                      value: environment.name,
                      onChanged: picking || saving
                          ? null
                          : (value) => setSheetState(() {
                              environment = OxPromptEnvironment.parse(value)!;
                            }),
                    ),
                    SizedBox(height: sp.md),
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
                          if (start > 0 &&
                              value.text[start - 1].trim().isNotEmpty)
                            ' ',
                          token,
                          if (end < value.text.length &&
                              value.text[end].trim().isNotEmpty)
                            ' ',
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
                  if (existing == null)
                    OxListTile(
                      title: '保存后启用',
                      showChevron: false,
                      trailing: OxSwitch(
                        value: enableOnSave,
                        semanticLabel: '保存后启用',
                        onChanged: (value) =>
                            setSheetState(() => enableOnSave = value),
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
                              : () async {
                                  final accepted = await OxDialog.confirm(
                                    ctx,
                                    title: '删除「${existing.title}」？',
                                    message: agentId == null
                                        ? '从共享资料中移除这个模块。'
                                        : '从 ${agent!.name} 的资料中移除这个模块。',
                                    confirmLabel: '删除模块',
                                    destructive: true,
                                  );
                                  if (accepted &&
                                      ctx.mounted &&
                                      ModalRoute.isCurrentOf(ctx) != false) {
                                    await submit(existing, remove: true);
                                  }
                                },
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
                                  final limit = readBudget();
                                  if (limit == null) return;
                                  final module =
                                      existing ??
                                      OxPromptModule(
                                        id: importedId ?? draftId,
                                        title: title,
                                        category: category,
                                        content: contentCtrl.text,
                                        enabled: enableOnSave,
                                      );
                                  unawaited(
                                    submit(
                                      module.copyWith(
                                        agentIds: agentIds,
                                        allAgents: agentIds == null,
                                        tokenBudget: limit,
                                        title: title,
                                        category: category,
                                        environment: environment,
                                        content: contentCtrl.text,
                                        description: descriptionCtrl.text,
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
    final detail = [
      if (agentId == null && widget.providers != null)
        promptScopeLabel(widget.providers!, module.agentIds),
      if (module.environment != OxPromptEnvironment.any)
        module.environment.label,
      if (module.description.trim().isNotEmpty) module.description.trim(),
    ].join(' · ');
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
      subtitle: detail.isEmpty ? null : detail,
      subtitleMaxLines: 1,
      leading: Icon(
        protocol
            ? Icons.code_rounded
            : switch (module.category) {
                '人设' => Icons.person_outline_rounded,
                '工具' => Icons.build_outlined,
                '记忆' => Icons.inventory_2_outlined,
                '运行环境' => Icons.terminal_rounded,
                _ => Icons.article_outlined,
              },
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

  Future<void> _openGuide(BuildContext context, String name) async {
    final route = ModalRoute.of(context);
    try {
      final guide = await OxToolGuides.read(name, includeChatEffect: false);
      if (!context.mounted || route?.isCurrent == false || guide == null) {
        return;
      }
      await showOxPromptDocument(
        context,
        title: name,
        text: guide.body,
        empty: '文档为空',
        searchLabel: '查找文档',
        copyLabel: '复制文档',
        copied: '已复制文档',
      );
    } on Exception {
      if (context.mounted && route?.isCurrent != false) {
        OxToast.show(context, '无法读取文档');
      }
    }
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

  Future<void> _orderModules(
    OxAppProviders providers,
    String? agentId,
    List<OxPromptModule> modules,
  ) {
    final original = modules.map((module) => module.id).toList();
    return showOxPromptModuleOrder(
      context,
      modules,
      (order) => providers.reorderPromptModules(
        originalOrder: original,
        order: order,
        agentId: agentId,
      ),
    );
  }

  Future<void> _editPersonaText(OxAppProviders app, OxAgentSummary agent) {
    var saving = false;
    return OxSheet.show<void>(
      context,
      title: '人物设定',
      child: OxModalControllers(
        create: () => [TextEditingController(text: agent.systemPrompt)],
        builder: (_, controllers) => StatefulBuilder(
          builder: (sheet, update) {
            final t = OxThemeScope.of(sheet);
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                OxTextField(
                  label: '正文',
                  controller: controllers.single,
                  minLines: 4,
                  maxLines: 8,
                  enabled: !saving,
                ),
                SizedBox(height: t.spacing.md),
                OxButton(
                  label: '保存',
                  expanded: true,
                  onPressed: saving
                      ? null
                      : () async {
                          update(() => saving = true);
                          final saved = await app.saveAgentPersonaText(
                            agent.id,
                            controllers.single.text,
                            previous: agent.systemPrompt,
                          );
                          if (!sheet.mounted) return;
                          if (saved) {
                            Navigator.of(sheet).pop();
                          } else {
                            update(() => saving = false);
                            OxToast.show(sheet, '人物设定未保存，请重新打开后重试');
                          }
                        },
                ),
              ],
            );
          },
        ),
      ),
    );
  }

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
    final owner = widget.agentId == null && _shared ? null : agent;
    final scoped = owner?.promptModules ?? modules;
    final entries = scoped.where((module) => module.canReorder).toList();
    final hasPersona = owner?.systemPrompt.trim().isNotEmpty == true;
    final hasEntries = hasPersona || entries.isNotEmpty;
    final haveOrder =
        providers != null &&
        entries.length > 1 &&
        entries.map((module) => module.id).toSet().length == entries.length;
    final protocol = modules.where((module) => module.isOxMd).firstOrNull;
    final system = scoped
        .where(
          (module) =>
              module.builtIn &&
              module.writingStyle == null &&
              !module.isLegacyDefaultPersona,
        )
        .toList();

    final casual = <OxPromptModule>[
      ...?owner?.promptModules,
      ...modules,
      ...?providers?.promptModules,
    ].where((m) => m.id == OxPromptModule.casualChat.id).firstOrNull;
    if (owner == null && casual != null) system.remove(casual);

    return OxPageScaffold(
      title: widget.agentId == null && providers != null ? '提示词插件' : '人设与资料',
      trailing: OxButton(
        label: '预览',
        tone: OxButtonTone.ghost,
        size: OxButtonSize.compact,
        onPressed: _openPreviewSheet,
      ),
      bottom: Padding(
        padding: EdgeInsets.fromLTRB(
          sp.pageHorizontal,
          sp.xs,
          sp.pageHorizontal,
          sp.sm,
        ),
        child: OxButton(
          label: '添加模块',
          icon: Icons.add_rounded,
          tone: OxButtonTone.tintedCapsule,
          expanded: true,
          onPressed: () => _addModule(owner),
        ),
      ),
      children: [
        if (widget.agentId == null && agent != null) ...[
          OxSegmentedControl<bool>(
            items: const [
              OxSegmentItem(value: true, label: '共享资料'),
              OxSegmentItem(value: false, label: '人设与资料'),
            ],
            selectedValue: _shared,
            onChanged: (value) => setState(() => _shared = value),
          ),
          SizedBox(height: sp.md),
        ],
        if (owner == null && (system.isNotEmpty || providers != null)) ...[
          if (agent != null) ...[
            Text(
              '每项可指定适用的 Agent。预览显示「${agent.name}」的提示词。',
              style: t.typography.bodyMuted,
            ),
            SizedBox(height: sp.sm),
          ],
          const OxSectionHeader(title: '内置插件'),
          OxCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                if (providers != null)
                  OxListTile(
                    title: '写作风格',
                    leading: const Icon(Icons.edit_note_rounded, size: 19),
                    showChevron: true,
                    showDivider: casual != null || system.isNotEmpty,
                    onTap: () => showOxWritingStyles(
                      context,
                      providers: providers,
                      globalModules: providers.promptModules,
                      save: (changes, texts) =>
                          providers.saveWritingStyles(changes, texts: texts),
                    ),
                  ),
                if (providers != null) ...[
                  if (casual != null) _moduleRow(context, casual),
                  OxListTile(
                    title: '日常聊天词库',
                    leading: const Icon(Icons.menu_book_rounded, size: 19),
                    showDivider: system.isNotEmpty,
                    showChevron: true,
                    onTap: () => showCasualDictionary(context, providers),
                  ),
                ],
                for (final (index, module) in system.indexed)
                  _moduleRow(
                    context,
                    module,
                    showDivider: index + 1 < system.length,
                  ),
              ],
            ),
          ),
          SizedBox(height: sp.lg),
        ],
        OxSectionHeader(
          title: owner?.name ?? '共享模块',
          trailing: !haveOrder
              ? null
              : OxButton(
                  label: '排序',
                  icon: Icons.sort_rounded,
                  tone: OxButtonTone.ghost,
                  size: OxButtonSize.compact,
                  onPressed: () => _orderModules(providers, owner?.id, entries),
                ),
        ),
        OxCard(
          padding: hasEntries ? EdgeInsets.zero : null,
          child: !hasEntries
              ? Text(
                  owner == null ? '暂无共享模块' : '暂无专属模块',
                  style: t.typography.bodyMuted,
                )
              : Column(
                  children: [
                    if (hasPersona && providers != null)
                      OxListTile(
                        title: '人物设定',
                        leading: const Icon(
                          Icons.person_outline_rounded,
                          size: 19,
                        ),
                        showDivider: entries.isNotEmpty,
                        showChevron: true,
                        onTap: () => _editPersonaText(providers, owner!),
                      ),
                    for (final (index, module) in entries.indexed)
                      _moduleRow(
                        context,
                        module,
                        agentId: owner?.id,
                        showDivider: index + 1 < entries.length,
                      ),
                  ],
                ),
        ),
        if (owner != null) ...[
          SizedBox(height: sp.lg),
          OxCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                if (providers != null)
                  OxListTile(
                    title: '写作风格',
                    leading: const Icon(Icons.edit_note_rounded, size: 19),
                    showChevron: true,
                    onTap: () => showOxWritingStyles(
                      context,
                      globalModules: providers.promptModules
                          .where((m) => m.appliesTo(owner.id))
                          .toList(),
                      agentName: owner.name,
                      agentModules: owner.promptModules,
                      save: (changes, texts) => providers.saveWritingStyles(
                        changes,
                        agentId: owner.id,
                        texts: texts,
                      ),
                    ),
                  ),
                if (protocol != null)
                  OxListTile(
                    title: 'OX.md',
                    leading: const Icon(Icons.code_rounded, size: 19),
                    showChevron: true,
                    showDivider: providers != null || system.isNotEmpty,
                    onTap: _openOxMdSheet,
                  ),
                for (final (index, module) in system.indexed)
                  _moduleRow(
                    context,
                    module,
                    agentId: owner.id,
                    showDivider: providers != null || index + 1 < system.length,
                  ),
                if (providers != null)
                  OxListTile(
                    title: '高级提示词配置',
                    leading: const Icon(Icons.tune_rounded, size: 19),
                    showDivider: false,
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
              ],
            ),
          ),
        ],
        const OxSectionHeader(title: '内置工具指南'),
        OxCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              for (final (index, entry) in _guideTitles.entries.indexed)
                OxListTile(
                  title: entry.value,
                  subtitle: () {
                    final doc = OxToolGuides.catalog[entry.key];
                    return doc == null
                        ? null
                        : '${doc.description} · v${doc.version}';
                  }(),
                  leading: const Icon(Icons.menu_book_rounded, size: 19),
                  showChevron: true,
                  showDivider: index + 1 < _guideTitles.length,
                  onTap: () => _openGuide(context, entry.key),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
