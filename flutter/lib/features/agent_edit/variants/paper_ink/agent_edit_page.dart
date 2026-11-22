import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/tools/ox_tool_registry.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/agent/personality_quiz_page.dart';

class _PersonaPlugin {
  _PersonaPlugin({
    required this.id,
    required this.title,
    required this.content,
    this.enabled = true,
  });

  final String id;
  String title;
  String content;
  bool enabled;
}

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
  final List<_PersonaPlugin> _plugins = <_PersonaPlugin>[];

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
    _nameController = TextEditingController(text: widget.initialName);
    _avatarSpec = widget.initialAvatar;
    _selectedModel = widget.initialModel;
    final parsed = _parsePromptAndPlugins(widget.initialPrompt);
    _promptController = TextEditingController(text: parsed.basePrompt);
    _plugins.addAll(parsed.plugins);
  }

  @override
  void dispose() {
    _nameController.dispose();
    _promptController.dispose();
    super.dispose();
  }

  ({String basePrompt, List<_PersonaPlugin> plugins}) _parsePromptAndPlugins(
    String raw,
  ) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      return (basePrompt: '', plugins: <_PersonaPlugin>[]);
    }
    final lines = trimmed.split('\n');
    final baseBuf = <String>[];
    final plugins = <_PersonaPlugin>[];
    String? currentTitle;
    final currentBody = <String>[];

    void flushPlugin() {
      if (currentTitle == null) return;
      plugins.add(
        _PersonaPlugin(
          id: 'plg_${plugins.length}_${currentTitle.hashCode}',
          title: currentTitle!,
          content: currentBody.join('\n').trim(),
          enabled: true,
        ),
      );
      currentTitle = null;
      currentBody.clear();
    }

    for (final line in lines) {
      if (line.startsWith('## ')) {
        flushPlugin();
        currentTitle = line.substring(3).trim();
      } else if (currentTitle != null) {
        currentBody.add(line);
      } else {
        baseBuf.add(line);
      }
    }
    flushPlugin();

    return (basePrompt: baseBuf.join('\n').trim(), plugins: plugins);
  }

  String _compilePrompt() {
    final parts = <String>[];
    final base = _promptController.text.trim();
    if (base.isNotEmpty) {
      parts.add(base);
    }
    for (final p in _plugins) {
      if (!p.enabled) continue;
      final body = p.content.trim();
      final title = p.title.trim();
      if (title.isEmpty && body.isEmpty) continue;
      if (title.isNotEmpty) {
        parts.add('## $title\n$body'.trim());
      } else {
        parts.add(body);
      }
    }
    return parts.join('\n\n');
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

  Future<void> _openPluginEditor({_PersonaPlugin? existing}) async {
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
                  if (existing != null)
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
                          existing.title = title.isEmpty ? '自定义模块' : title;
                          existing.content = content;
                        } else {
                          _plugins.add(
                            _PersonaPlugin(
                              id: 'plg_${DateTime.now().microsecondsSinceEpoch}',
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
          agentId: widget.agentId,
          onResultGenerated: (res) {
            if (!mounted) return;
            setState(() {
              _plugins.add(
                _PersonaPlugin(
                  id: 'quiz_${DateTime.now().microsecondsSinceEpoch}',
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

  void _handleSave() {
    widget.onSave?.call(<String, dynamic>{
      'name': _nameController.text.trim(),
      'avatar': _avatarSpec,
      'role': widget.initialRole,
      'prompt': _compilePrompt(),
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

    return OxPageScaffold(
      title: '编辑智能体',
      onBack: widget.onCancel,
      trailing: OxButton(
        label: '保存',
        tone: OxButtonTone.primary,
        size: OxButtonSize.compact,
        onPressed: _handleSave,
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
                          onChanged: (v) =>
                              setState(() => _plugins[i].enabled = v),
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
  }
}
