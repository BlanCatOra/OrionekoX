import 'dart:async' show unawaited;

import 'package:orionekox/features/agent/writing_style_sheet.dart';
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
  const PersonaEditorPage({super.key, this.providers, this.agentId, this.sourceAvailable});

  final OxAppProviders? providers;
  final String? agentId;
  final bool Function(OxMemoryRecord)? sourceAvailable;

  @override
  State<PersonaEditorPage> createState() => _PersonaEditorPageState();
}

class _PersonaEditorPageState extends State<PersonaEditorPage> {
  late List<OxPromptModule> _fallbackModules;
  final _pendingModuleSwitches = <(String?, String)>{};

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
      '人设',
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
    var category = existing?.category ?? '自定义';
    var saving = false, picking = false, enableImported = true;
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

              return ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 460),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (existing == null &&
                          agentId != null &&
                          widget.providers != null &&
                          OxWorkspaceDocuments.supported)
                        Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: OxButton(
                            label: '从 Operit 标签导入',
                            tone: OxButtonTone.ghost,
                            size: OxButtonSize.compact,
                            onPressed: picking || saving ? null : importTag,
                          ),
                        ),
                      OxTextField(
                        label: '模块名称',
                        hint: '例如：代码评审规范、写作风格资料',
                        controller: titleCtrl,
                      ),
                      SizedBox(height: sp.sm),
                      Text('模块分类', style: t.typography.label),
                      SizedBox(height: sp.xs),
                      OxChoiceChipGroup<String>(
                        scrollable: false,
                        compact: true,
                        items: categories
                            .map((cat) => OxSegmentItem(value: cat, label: cat))
                            .toList(),
                        selectedValue: category,
                        onChanged: (cat) => setSheetState(() => category = cat),
                      ),
                      SizedBox(height: sp.sm),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: availableVariables
                            .map(
                              (token) => OxButton(
                                label: '+ $token',
                                tone: OxButtonTone.ghost,
                                size: OxButtonSize.compact,
                                onPressed: () {
                                  final cur = contentCtrl.text;
                                  contentCtrl.text = cur.isEmpty
                                      ? token
                                      : '$cur $token';
                                  setSheetState(() {});
                                },
                              ),
                            )
                            .toList(),
                      ),
                      SizedBox(height: sp.xs),
                      OxTextField(
                        label: '提示词内容',
                        hint: '编写注入给 Agent 的人设、规则或参考资料…',
                        controller: contentCtrl,
                        maxLines: 5,
                      ),
                      SizedBox(height: sp.xs),
                      OxTextField(label: '模块说明', controller: descriptionCtrl),
                      SizedBox(height: sp.xs),
                      OxTextField(
                        label: '模块正文预算',
                        hint: '估算 token 数，留空时使用全文',
                        controller: budgetCtrl,
                        keyboardType: TextInputType.number,
                      ),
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
                                                existing?.enabled ??
                                                enableImported,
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
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }

  Widget _moduleCard(
    BuildContext context,
    OxPromptModule module, {
    String? agentId,
  }) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;
    final switchKey = (agentId, module.id);
    final saving = _pendingModuleSwitches.contains(switchKey);
    return OxCard(
      onTap: saving
          ? null
          : () => _openModuleEditor(existing: module, agentId: agentId),
      padding: EdgeInsets.all(sp.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Row(
                  children: [
                    Flexible(
                      child: Text(
                        module.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: t.typography.cardTitle,
                      ),
                    ),
                    SizedBox(width: sp.xs),
                    OxBadge(
                      label: module.category,
                      tone: module.enabled
                          ? OxBadgeTone.accent
                          : OxBadgeTone.neutral,
                    ),
                  ],
                ),
              ),
              OxSwitch(
                value: module.enabled,
                semanticLabel: '启用 ${module.title}',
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
              ),
            ],
          ),
          SizedBox(height: sp.xs),
          Text(
            module.description.isEmpty ? module.content : module.description,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: t.typography.bodyMuted,
          ),
        ],
      ),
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

  void _openPreviewSheet() => showOxPromptPreview(context, _preview, name: _targetAgent?.name);

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final sp = t.spacing;
    final modules = _modules;
    final agent = _targetAgent;
    if (widget.agentId != null && agent == null) {
      return const OxPageScaffold(
        title: '人设与资料',
        children: [Text('此 Agent 已归档或移除')],
      );
    }
    final groups = <OxAgentSummary?>[
      if (widget.agentId != null && agent != null) agent,
      null,
      if (widget.agentId == null && agent != null) agent,
    ];

    return OxPageScaffold(
      title: '人设与资料',
      trailing: OxButton(
        label: '预览',
        tone: OxButtonTone.ghost,
        size: OxButtonSize.compact,
        onPressed: _openPreviewSheet,
      ),
      children: [
        OxCard(
          onTap: _openOxMdSheet,
          padding: EdgeInsets.all(sp.md),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: c.brandPrimary.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                alignment: Alignment.center,
                child: Icon(
                  Icons.description_outlined,
                  size: 19,
                  color: c.accentInk,
                ),
              ),
              SizedBox(width: sp.sm),
              Expanded(
                child: Text('OX.md 实时协议文档', style: t.typography.cardTitle),
              ),
              Icon(
                Icons.chevron_right_rounded,
                size: 20,
                color: c.contentSecondary,
              ),
            ],
          ),
        ),
        SizedBox(height: sp.md),
        for (final owner in groups) ...[
          OxSectionHeader(
            title: owner == null ? '全局模块' : '${owner.name} 的模块',
            trailing: OxButton(
              label: owner == null ? '新增' : '添加模块',
              tone: OxButtonTone.ghost,
              size: OxButtonSize.compact,
              onPressed: () => _openModuleEditor(agentId: owner?.id),
            ),
          ),
          if (owner != null && widget.providers != null)
            OxListTile(
              title: '高级提示词配置',
              onTap: () => Navigator.of(context).push(
                OxPageRoute<void>(
                  builder: (_) => OxPromptProfilesPage(
                    providers: widget.providers!,
                    agentId: owner.id,
                    sourceAvailable: widget.sourceAvailable,
                  ),
                ),
              ),
            ),
          if (widget.providers case final providers?)
            OxListTile(
              title: owner == null ? '全局写作风格' : '此 Agent 的写作风格',
              onTap: () => showOxWritingStyles(
                context,
                globalModules: providers.promptModules,
                agentModules: owner?.promptModules,
                agentName: owner?.name,
                save: (changes) => providers.saveWritingStyles(changes, agentId: owner?.id),
              ),
            ),
          for (final module in (owner?.promptModules ?? modules).where((m) => m.writingStyle == null)) ...[
            _moduleCard(context, module, agentId: owner?.id),
            SizedBox(height: sp.sm),
          ],
        ],
      ],
    );
  }
}
