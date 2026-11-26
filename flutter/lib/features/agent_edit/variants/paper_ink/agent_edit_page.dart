import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/tools/ox_tool_registry.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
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
  late String _avatarSpec;
  late String _selectedModel;
  late final List<OxPromptModule> _plugins;
  bool _saving = false;

  static const List<({String title, String placeholder})> _pluginPresets =
      <({String title, String placeholder})>[
    (title: '性格特质', placeholder: '例如：冷静理性、说话克制、不浮夸'),
    (title: '表达风格', placeholder: '例如：先给结论，代码与步骤简洁清晰'),
    (title: '行为边界', placeholder: '例如：不确定时直接说明，不臆造事实'),
    (title: '陪伴语气', placeholder: '例如：自然熟稔、温和体贴、尊重边界'),
  ];

  @override
  void initState() {
    super.initState();
    final agent = widget.agent;
    _nameController = TextEditingController(
      text: agent?.name ?? widget.initialName,
    );
    _avatarSpec = agent?.avatar ?? widget.initialAvatar;
    _selectedModel = agent?.model ?? widget.initialModel;
    _promptController = TextEditingController(
      text: agent?.systemPrompt ?? widget.initialPrompt,
    );
    _plugins = List<OxPromptModule>.of(agent?.promptModules ?? const []);
  }

  @override
  void dispose() {
    _nameController.dispose();
    _promptController.dispose();
    super.dispose();
  }

  List<String> get _resolvedModels {
    final out = <String>{};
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
    if (_selectedModel.trim().isNotEmpty) {
      out.add(_selectedModel.trim());
    }
    return out.toList();
  }

  Future<void> _openPluginEditor({OxPromptModule? existing}) async {
    await OxSheet.show<void>(
      context,
      title: existing == null ? '添加人设插件' : '编辑人设插件',
      child: OxModalControllers(
        create: () => <TextEditingController>[
          TextEditingController(text: existing?.title ?? ''),
          TextEditingController(text: existing?.content ?? ''),
        ],
        builder: (ctx, ctrls) {
          final titleCtrl = ctrls[0];
          final contentCtrl = ctrls[1];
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
                        titleCtrl.text = preset.title;
                        if (contentCtrl.text.trim().isEmpty) {
                          contentCtrl.text = preset.placeholder;
                        }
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
              ),
              SizedBox(height: sp.sm),
              OxTextField(
                label: '模块内容',
                hint: '输入该人设模块的具体规则或性格设定',
                controller: contentCtrl,
                maxLines: 4,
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
                      setState(() {
                        if (existing != null) {
                          final index = _plugins.indexOf(existing);
                          _plugins[index] = existing.copyWith(
                            title: title.isEmpty ? '自定义模块' : title,
                            content: content,
                          );
                        } else {
                          _plugins.add(
                            OxPromptModule.persona(
                              title: title.isEmpty ? '自定义模块' : title,
                              content: content,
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
    final agent = widget.agent;
    final providers = widget.providers;
    if (agent != null && providers != null) {
      setState(() => _saving = true);
      final saved = await providers.saveAgentProfile(
        agent,
        agent.copyWith(
          name: name.isEmpty ? null : name,
          avatar: _avatarSpec,
          model: _selectedModel,
          systemPrompt: _promptController.text,
          promptModules: modules,
        ),
      );
      if (!mounted) return;
      setState(() => _saving = false);
      if (ModalRoute.of(context)?.isCurrent != true) return;
      if (!saved) {
        OxToast.show(context, '无法保存 Agent 资料，请重试');
        return;
      }
      Navigator.of(context).pop();
      return;
    }
    widget.onSave?.call(<String, dynamic>{
      'name': name,
      'avatar': _avatarSpec,
      'role': widget.initialRole,
      'prompt': _promptController.text,
      'promptModules': modules,
      'model': _selectedModel,
    });
  }

  Future<void> _pickAvatar() async {
    final next = await OxAvatarPickerSheet.show(
      context,
      title: '设置智能体头像',
      displayName: _nameController.text.trim().isEmpty
          ? '智能体'
          : _nameController.text.trim(),
      currentSpec: _avatarSpec,
      isAssistant: true,
    );
    if (next != null && mounted) {
      setState(() => _avatarSpec = next);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;
    final modelChoices = <String>['', ..._resolvedModels];
    final reg = widget.providers?.toolRegistry;
    final tools = reg?.tools ?? const <OxToolSpec>[];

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
                  OxAvatar(
                    name: _nameController.text.trim().isEmpty
                        ? '智能体'
                        : _nameController.text.trim(),
                    avatarSpec: _avatarSpec,
                    size: 56,
                    isAssistant: true,
                    showActiveRing: true,
                    onTap: _pickAvatar,
                    semanticLabel: '更换智能体头像',
                  ),
                  SizedBox(width: sp.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('形象与头像', style: t.typography.cardTitle),
                        const SizedBox(height: 2),
                        Text(
                          '支持相册照片、表情符号或首字配色，将同步显示在对话流与抽屉中',
                          style: t.typography.topBarSubtitle,
                        ),
                        SizedBox(height: sp.xs),
                        OxButton(
                          label: '更换头像',
                          icon: Icons.face_retouching_natural_outlined,
                          tone: OxButtonTone.secondary,
                          size: OxButtonSize.compact,
                          onPressed: _pickAvatar,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              SizedBox(height: sp.md),
              OxTextField(
                label: '名称',
                hint: '输入智能体名称',
                controller: _nameController,
                onChanged: (_) => setState(() {}),
              ),
              SizedBox(height: sp.md),
              Text('默认模型', style: t.typography.label),
              SizedBox(height: sp.xs),
              OxChoiceChipGroup<String>(
                scrollable: false,
                compact: true,
                items: modelChoices
                    .map(
                      (m) => OxSegmentItem<String>(
                        value: m,
                        label: m.isEmpty ? '跟随默认' : m,
                      ),
                    )
                    .toList(),
                selectedValue: _selectedModel,
                onChanged: (m) => setState(() => _selectedModel = m),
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
              OxTextField(
                hint: '可留空，不强制注入任何默认提示词',
                controller: _promptController,
                maxLines: 4,
                onChanged: (_) => setState(() {}),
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
                    child: Text('人设插件', style: t.typography.sectionTitle),
                  ),
                  OxButton(
                    label: '性格测评',
                    tone: OxButtonTone.secondary,
                    size: OxButtonSize.compact,
                    onPressed: _openQuizForThisAgent,
                  ),
                  SizedBox(width: sp.xs),
                  OxButton(
                    label: '添加',
                    tone: OxButtonTone.primary,
                    size: OxButtonSize.compact,
                    onPressed: () => _openPluginEditor(),
                  ),
                ],
              ),
              SizedBox(height: sp.sm),
              if (_plugins.isEmpty)
                Text(
                  '尚未挂载人设模块，可自由添加性格/风格插件或运行测评生成',
                  style: t.typography.bodyMuted,
                )
              else
                Column(
                  children: [
                    for (var i = 0; i < _plugins.length; i++)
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
                ),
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
                  child: Text('可用内置工具', style: t.typography.sectionTitle),
                ),
                for (var i = 0; i < tools.length; i++)
                  OxListTile(
                    title: tools[i].name,
                    subtitle: tools[i].description,
                    showDivider: i < tools.length - 1,
                    trailing: OxSwitch(
                      value: tools[i].enabled &&
                          tools[i].policy != OxToolPolicy.deny,
                      semanticLabel: tools[i].name,
                      onChanged: (v) {
                        reg?.upsert(
                          tools[i].copyWith(
                            enabled: v,
                            policy: v
                                ? (tools[i].policy == OxToolPolicy.deny
                                    ? OxToolPolicy.ask
                                    : tools[i].policy)
                                : OxToolPolicy.deny,
                          ),
                        );
                        setState(() {});
                      },
                    ),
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
