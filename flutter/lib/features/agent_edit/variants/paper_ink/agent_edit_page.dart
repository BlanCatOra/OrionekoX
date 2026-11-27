import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/features/agent/prompt_preview_sheet.dart';
import 'package:orionekox/features/agent/writing_style_sheet.dart';
import 'package:orionekox/core/services/memory/ox_memory_record.dart';
import 'package:orionekox/core/services/tools/ox_tool_registry.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/core/services/ox_avatar_photo.dart';
import 'package:orionekox/features/agent/personality_quiz_page.dart';

class PaperInkAgentEditPage extends StatefulWidget {
  const PaperInkAgentEditPage({
    super.key,
    this.initialName = '智能体',
    this.initialAvatar = '',
    this.initialRole = '',
    this.initialPrompt = '',
    this.initialModel = '',
    this.availableModels = const <String>[],
    this.providers,
    this.sourceAvailable,
    this.agent,
    this.agentId,
    this.onSave,
    this.onCancel,
  });

  final String initialName;
  final String initialAvatar;
  final String initialRole;
  final String initialPrompt;
  final String initialModel;
  final List<String> availableModels;
  final OxAppProviders? providers;
  final bool Function(OxMemoryRecord)? sourceAvailable;
  final OxAgentSummary? agent;
  final String? agentId;
  final void Function(Map<String, dynamic> draft)? onSave;
  final VoidCallback? onCancel;

  @override
  State<PaperInkAgentEditPage> createState() => _PaperInkAgentEditPageState();
}

class _PaperInkAgentEditPageState extends State<PaperInkAgentEditPage> {
  late final TextEditingController _nameController;
  late final TextEditingController _promptController;
  late OxAvatarChoice _avatar;
  late String _selectedModel;
  late final List<OxPromptModule> _plugins;
  late final Set<String> _disabledTools;
  bool _saving = false;

  static const _pluginPresets = [
    (title: '性格特质', content: '冷静地分析问题，措辞克制。'),
    (title: '表达风格', content: '先给出结论，再列出必要的步骤。'),
    (title: '行为边界', content: '对不确定的事实说明依据和疑点。'),
    (title: '陪伴语气', content: '用自然、温和的语气交流，尊重对方的边界。'),
  ];

  @override
  void initState() {
    super.initState();
    final agent = widget.agent;
    _nameController = TextEditingController(
      text: agent?.name ?? widget.initialName,
    );
    _avatar = OxAvatarChoice(agent?.avatar ?? widget.initialAvatar);
    _selectedModel = agent?.model ?? widget.initialModel;
    _promptController = TextEditingController(
      text: agent?.systemPrompt ?? widget.initialPrompt,
    );
    _plugins = List<OxPromptModule>.of(agent?.promptModules ?? const []);
    _disabledTools = Set<String>.of(agent?.disabledTools ?? const {});
  }

  @override
  void dispose() {
    _nameController.dispose();
    _promptController.dispose();
    super.dispose();
  }

  List<String> get _resolvedModels {
    final out = <String>{'', if (_selectedModel.isNotEmpty) _selectedModel};
    for (final m in widget.availableModels) {
      if (m.trim().isNotEmpty) out.add(m.trim());
    }
    final pv = widget.providers;
    if (pv != null) {
      for (final p in pv.providers.where(
        (p) =>
            p.isConfigured &&
            (p.id != 'ollama_local' || pv.activeProviderId == 'ollama_local'),
      )) {
        for (final m in p.models) {
          if (m.trim().isNotEmpty) out.add(m.trim());
        }
      }
    }
    return out.toList();
  }

  Future<void> _openModelPicker() async {
    final models = _resolvedModels;
    final model = await OxSheet.show<String>(
      context,
      title: '选择默认模型',
      child: OxModalControllers(
        create: () => [TextEditingController()],
        builder: (ctx, controllers) {
          final t = OxThemeScope.of(ctx);
          final search = controllers.single;
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              OxTextField(
                hint: '搜索模型',
                controller: search,
                prefixIcon: Icons.search_rounded,
                showClearButton: true,
                textInputAction: TextInputAction.search,
              ),
              SizedBox(height: t.spacing.sm),
              ValueListenableBuilder<TextEditingValue>(
                valueListenable: search,
                builder: (context, value, _) {
                  final query = value.text.trim().toLowerCase();
                  final matches = models.where((m) {
                    final label = m.isEmpty ? '跟随默认' : m;
                    return label.toLowerCase().contains(query);
                  }).toList();
                  if (matches.isEmpty) {
                    return Semantics(
                      liveRegion: true,
                      child: Padding(
                        padding: EdgeInsets.symmetric(vertical: t.spacing.md),
                        child: Text('没有匹配的模型', style: t.typography.bodyMuted),
                      ),
                    );
                  }
                  return ConstrainedBox(
                    constraints: BoxConstraints(
                      maxHeight: (MediaQuery.sizeOf(context).height * .42)
                          .clamp(96.0, 360.0),
                    ),
                    child: Material(
                      type: MaterialType.transparency,
                      child: ListView.builder(
                        key: ValueKey(query),
                        padding: EdgeInsets.zero,
                        shrinkWrap: true,
                        primary: false,
                        itemCount: matches.length,
                        itemBuilder: (context, index) {
                          final item = matches[index];
                          final selected = item == _selectedModel;
                          return ListTile(
                            contentPadding: EdgeInsets.symmetric(
                              horizontal: t.spacing.sm,
                            ),
                            selected: selected,
                            selectedColor: t.colors.accentInk,
                            selectedTileColor: t.colors.surfaceTinted,
                            title: Text(item.isEmpty ? '跟随默认' : item),
                            trailing: selected
                                ? const Icon(Icons.check_rounded)
                                : null,
                            onTap: () => Navigator.of(context).pop(item),
                          );
                        },
                      ),
                    ),
                  );
                },
              ),
            ],
          );
        },
      ),
    );
    if (mounted && model != null) setState(() => _selectedModel = model);
  }

  Future<void> _openPluginEditor({OxPromptModule? existing}) async {
    var titleEdited = false;
    var contentEdited = false;
    await OxSheet.show<void>(
      context,
      title: existing == null ? '添加人设插件' : '编辑人设插件',
      child: OxModalControllers(
        create: () => <TextEditingController>[
          TextEditingController(text: existing?.title ?? ''),
          TextEditingController(text: existing?.content ?? ''),
          TextEditingController(
            text: (existing?.tokenBudget ?? 0) > 0
                ? existing!.tokenBudget.toString()
                : '',
          ),
        ],
        builder: (ctx, ctrls) {
          final titleCtrl = ctrls[0];
          final contentCtrl = ctrls[1];
          final budgetCtrl = ctrls[2];
          final t = OxThemeScope.of(ctx);
          final sp = t.spacing;
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (existing == null) ...[
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: _pluginPresets.map((preset) {
                    return OxButton(
                      label: preset.title,
                      tone: OxButtonTone.secondary,
                      size: OxButtonSize.compact,
                      onPressed: () {
                        if (!titleEdited) titleCtrl.text = preset.title;
                        if (!contentEdited) contentCtrl.text = preset.content;
                      },
                    );
                  }).toList(),
                ),
                SizedBox(height: sp.sm),
              ],
              OxTextField(
                label: '模块名称',
                hint: '如：性格特质 / 语言风格',
                controller: titleCtrl,
                onChanged: (_) => titleEdited = true,
              ),
              SizedBox(height: sp.sm),
              OxTextField(
                label: '模块内容',
                hint: '输入该人设模块的具体规则或性格设定',
                controller: contentCtrl,
                onChanged: (_) => contentEdited = true,
                maxLines: 4,
              ),
              SizedBox(height: sp.sm),
              OxTextField(
                label: '模块正文预算',
                hint: '估算 token 数，留空时使用全文',
                controller: budgetCtrl,
                keyboardType: TextInputType.number,
              ),
              SizedBox(height: sp.md),
              Row(
                children: [
                  if (existing != null && !existing.builtIn)
                    OxButton(
                      label: '删除',
                      tone: OxButtonTone.danger,
                      size: OxButtonSize.compact,
                      onPressed: () {
                        setState(() {
                          _plugins.removeWhere((p) => p.id == existing.id);
                        });
                        Navigator.of(ctx).pop();
                      },
                    ),
                  const Spacer(),
                  OxButton(
                    label: '保存模块',
                    tone: OxButtonTone.primary,
                    size: OxButtonSize.compact,
                    onPressed: () {
                      final title = titleCtrl.text.trim();
                      final content = contentCtrl.text.trim();
                      if (title.isEmpty && content.isEmpty) {
                        Navigator.of(ctx).pop();
                        return;
                      }
                      final rawBudget = budgetCtrl.text.trim();
                      final budget = rawBudget.isEmpty
                          ? 0
                          : int.tryParse(rawBudget);
                      if (budget == null || budget < 0) {
                        OxToast.show(ctx, '请输入非负整数预算');
                        return;
                      }
                      setState(() {
                        if (existing != null) {
                          final index = _plugins.indexOf(existing);
                          _plugins[index] = existing.copyWith(
                            title: title.isEmpty ? '自定义模块' : title,
                            content: content,
                            tokenBudget: budget,
                          );
                        } else {
                          _plugins.add(
                            OxPromptModule.persona(
                              title: title.isEmpty ? '自定义模块' : title,
                              content: content,
                              tokenBudget: budget,
                            ),
                          );
                        }
                      });
                      Navigator.of(ctx).pop();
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

  void _editWritingStyles() {
    showOxWritingStyles(
      context,
      globalModules: widget.providers?.promptModules ?? const [],
      agentName: _nameController.text.trim(),
      agentModules: _plugins,
      save: (changes) async {
        if (!mounted) return false;
        final next = OxPromptModule.withWritingLevels(_plugins, changes);
        setState(() {
          _plugins
            ..clear()
            ..addAll(next);
        });
        return true;
      },
    );
  }

  void _previewDraft() {
    final providers = widget.providers;
    final agent = widget.agent;
    if (providers == null || agent == null) return;
    final draft = agent.copyWith(
      name: _nameController.text.trim().isEmpty
          ? agent.name
          : _nameController.text.trim(),
      systemPrompt: _promptController.text,
      model: _selectedModel,
      promptModules: _plugins,
      disabledTools: _disabledTools,
    );
    showOxPromptPreview(
      context,
      providers.previewSystemPrompt(
        draft,
        sourceAvailable: widget.sourceAvailable,
      ),
      name: draft.name,
    );
  }

  void _openQuizForThisAgent() {
    Navigator.of(context).push(
      OxPageRoute<void>(
        builder: (_) => PersonalityQuizPage(
          providers: widget.providers,
          agentId: widget.agent?.id ?? widget.agentId,
          onResultGenerated: (res) {
            if (!mounted) return;
            setState(() {
              _plugins.add(
                OxPromptModule.persona(
                  title: res.title,
                  content: res.body,
                ),
              );
            });
            OxToast.show(context, '已添加测评人设模块：${res.title}');
          },
        ),
      ),
    );
  }

  Future<void> _handleSave() async {
    if (_saving) return;
    final name = _nameController.text.trim();
    final modules = List<OxPromptModule>.unmodifiable(_plugins);
    final disabledTools = Set<String>.unmodifiable(_disabledTools);
    final agent = widget.agent;
    final providers = widget.providers;
    setState(() => _saving = true);
    try {
      final saved = await _avatar.commit(providers?.persistence?.filePath, (
        spec,
      ) {
        if (!mounted || ModalRoute.of(context)?.isCurrent == false) {
          return false;
        }
        if (agent != null && providers != null) {
          return providers.saveAgentProfile(
            agent,
            agent.copyWith(
              name: name.isEmpty ? null : name,
              avatar: spec,
              model: _selectedModel,
              systemPrompt: _promptController.text,
              promptModules: modules,
              disabledTools: disabledTools,
            ),
          );
        }
        widget.onSave?.call(<String, dynamic>{
          'name': name,
          'avatar': spec,
          'role': widget.initialRole,
          'prompt': _promptController.text,
          'promptModules': modules,
          'disabledTools': disabledTools,
          'model': _selectedModel,
        });
        return true;
      });
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
      if (!saved) {
        OxToast.show(context, '无法保存 Agent 资料，请重试');
      } else if (agent != null && providers != null) {
        Navigator.of(context).pop();
      }
    } on FileSystemException {
      if (mounted) OxToast.show(context, '头像未保存，请检查存储空间。');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _pickAvatar() async {
    final next = await OxAvatarPickerSheet.edit(
      context,
      title: '设置智能体头像',
      displayName: _nameController.text.trim().isEmpty
          ? '智能体'
          : _nameController.text.trim(),
      current: _avatar,
      isAssistant: true,
    );
    if (next != null && mounted) {
      setState(() => _avatar = next);
    }
  }

  Widget _toolRow(
    OxToolSpec tool, {
    required bool harnessMemory,
    required bool showDivider,
  }) {
    final lockReason = switch ((tool.enabled, tool.policy)) {
      (false, _) => '全局已停用',
      (_, OxToolPolicy.deny) => '全局策略禁止使用',
      _ when widget.agent?.allowsAppToolCalls == false => '此 Agent 已设为「从不调用」',
      (_, OxToolPolicy.ask) when harnessMemory => '全局要求逐次确认，无法自动共享记忆',
      _ => null,
    };
    final status = lockReason ??
        (tool.policy == OxToolPolicy.ask ? '调用前需确认' : null);
    final subtitle = [
      if (tool.packageName.isNotEmpty) tool.packageName,
      ?status,
      if (tool.description.isNotEmpty) tool.description,
    ].join(' · ');
    return OxListTile(
      title: tool.displayName,
      subtitle: subtitle,
      showDivider: showDivider,
      trailing: OxSwitch(
        value: lockReason == null && !tool.disabledFor(_disabledTools),
        semanticLabel: tool.packageName.isEmpty
            ? tool.displayName
            : '${tool.packageName} · ${tool.displayName}',
        onChanged: lockReason == null
            ? (enabled) => setState(() {
                if (enabled) {
                  _disabledTools
                    ..remove(tool.name)
                    ..remove(tool.agentPreferenceKey);
                } else {
                  _disabledTools.add(tool.agentPreferenceKey);
                }
              })
            : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;
    final modelLabel = _selectedModel.isEmpty ? '跟随默认' : _selectedModel;
    final providers = widget.providers;
    final agent = widget.agent;
    final harness = agent != null && providers?.agentUsesHarness(agent) == true;
    final registered = providers?.registeredForAgent(agent?.id ?? '').toList() ?? const <OxToolSpec>[];
    final tools = harness
        ? registered.where((tool) => tool.name == 'memory_search').toList()
        : registered;

    final page = OxPageScaffold(
      title: '编辑智能体',
      onBack: widget.onCancel,
      trailing: OxButton(
        label: '保存',
        tone: OxButtonTone.primary,
        size: OxButtonSize.compact,
        onPressed: _saving ? null : _handleSave,
      ),
      children: [
        OxCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  SizedBox.square(
                    dimension: 56,
                    child: Semantics(
                      label: '更换头像',
                      button: true,
                      onTap: _pickAvatar,
                      excludeSemantics: true,
                      child: IconButton(
                        tooltip: '更换头像',
                        onPressed: _pickAvatar,
                        iconSize: 52,
                        padding: EdgeInsets.zero,
                        icon: Stack(
                          children: [
                            OxAvatar(
                              name: _nameController.text.trim().isEmpty
                                  ? '智能体'
                                  : _nameController.text.trim(),
                              avatarSpec: _avatar.spec,
                              previewBytes: _avatar.png,
                              size: 52,
                              isAssistant: true,
                            ),
                            PositionedDirectional(
                              end: 0,
                              bottom: 0,
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: t.colors.surfaceElevated,
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: t.colors.borderDefault,
                                  ),
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.all(3),
                                  child: Icon(
                                    Icons.edit_rounded,
                                    size: 13,
                                    color: t.colors.contentPrimary,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  SizedBox(width: sp.md),
                  Expanded(
                    child: OxTextField(
                      label: '名称',
                      hint: '输入智能体名称',
                      controller: _nameController,
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                ],
              ),
              SizedBox(height: sp.sm),
              Semantics(
                label: '默认模型',
                value: modelLabel,
                button: true,
                onTap: _openModelPicker,
                excludeSemantics: true,
                child: OxListTile(
                  title: '默认模型',
                  subtitle: modelLabel,
                  horizontalPadding: 0,
                  showDivider: false,
                  showChevron: true,
                  onTap: _openModelPicker,
                ),
              ),
            ],
          ),
        ),
        SizedBox(height: sp.md),
        OxCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text('基础系统提示词', style: t.typography.sectionTitle),
                  ),
                  if (_promptController.text.isNotEmpty)
                    OxButton(
                      label: '清空',
                      tone: OxButtonTone.ghost,
                      size: OxButtonSize.compact,
                      onPressed: () =>
                          setState(() => _promptController.clear()),
                    ),
                ],
              ),
              SizedBox(height: sp.xs),
              Semantics(
                label: '基础系统提示词',
                child: OxTextField(
                  hint: '输入角色设定或回复要求',
                  controller: _promptController,
                  minLines: 2,
                  maxLines: 6,
                  onChanged: (_) => setState(() {}),
                ),
              ),
            ],
          ),
        ),
        SizedBox(height: sp.md),
        OxCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: sp.sm,
                runSpacing: sp.xs,
                children: [
                  Text('人设插件', style: t.typography.sectionTitle),
                  Wrap(
                    spacing: sp.xs,
                    children: [
                      if (widget.providers != null && widget.agent != null)
                        OxButton(
                          label: '预览',
                          tone: OxButtonTone.ghost,
                          size: OxButtonSize.compact,
                          onPressed: _previewDraft,
                        ),
                      OxButton(
                        label: '性格测评',
                        tone: OxButtonTone.secondary,
                        size: OxButtonSize.compact,
                        onPressed: _openQuizForThisAgent,
                      ),
                      OxButton(
                        label: '添加',
                        tone: OxButtonTone.primary,
                        size: OxButtonSize.compact,
                        onPressed: () => _openPluginEditor(),
                      ),
                    ],
                  ),
                ],
              ),
              OxListTile(title: '写作风格', onTap: _editWritingStyles),
              if (_plugins.any((module) => module.writingStyle == null)) ...[
                SizedBox(height: sp.sm),
                for (var i = 0; i < _plugins.length; i++)
                  if (_plugins[i].writingStyle == null)
                    OxListTile(
                      title: _plugins[i].title,
                      subtitle: _plugins[i].content,
                      showDivider: i < _plugins.length - 1,
                      trailing: OxSwitch(
                        value: _plugins[i].enabled,
                        semanticLabel: _plugins[i].title,
                        onChanged: (v) => setState(() {
                          _plugins[i] = _plugins[i].copyWith(enabled: v);
                        }),
                      ),
                      onTap: () => _openPluginEditor(existing: _plugins[i]),
                    ),
              ],
            ],
          ),
        ),
        if (tools.isNotEmpty) ...[
          SizedBox(height: sp.md),
          OxCard(
            padding: EdgeInsets.zero,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    sp.cardPadding,
                    sp.cardPadding,
                    sp.cardPadding,
                    sp.xs,
                  ),
                  child: Text(
                    harness ? 'Harness 本机记忆工具' : '此 Agent 的工具',
                    style: t.typography.sectionTitle,
                  ),
                ),
                for (var i = 0; i < tools.length; i++)
                  _toolRow(
                    tools[i],
                    harnessMemory: harness,
                    showDivider: i < tools.length - 1,
                  ),
              ],
            ),
          ),
        ],
      ],
    );
    return AbsorbPointer(absorbing: _saving, child: page);
  }
}
