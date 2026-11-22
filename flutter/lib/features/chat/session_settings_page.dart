import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/tools/ox_tool_registry.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:ox_glass/ox_glass.dart';

class SessionSettingsPage extends StatefulWidget {
  const SessionSettingsPage({
    super.key,
    this.providers,
    this.runtime,
    this.onOpenProviders,
  });

  final OxAppProviders? providers;
  final OxChatRuntimeController? runtime;
  final VoidCallback? onOpenProviders;

  @override
  State<SessionSettingsPage> createState() => _SessionSettingsPageState();
}

class _SessionSettingsPageState extends State<SessionSettingsPage> {
  late final TextEditingController _titleCtrl;
  String _model = '';
  String _agentId = 'ox';
  String _memoryScope = '全局';

  @override
  void initState() {
    super.initState();
    final rt = widget.runtime;
    final pv = widget.providers;
    _titleCtrl = TextEditingController(text: rt?.activeSession.title ?? '新对话');
    if (rt != null) {
      _model = rt.activeSession.modelOverride;
      _agentId = rt.activeSession.agentId;
    } else if (pv != null) {
      _agentId = pv.currentAgentId;
    }
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    super.dispose();
  }

  List<String> _resolveAvailableModels() {
    final pv = widget.providers;
    if (pv == null) return const <String>[];
    final agent = pv.resolveAgent(_agentId);
    final configuredProviders = pv.providers.where(
      (p) =>
          p.isConfigured &&
          (p.id != 'ollama_local' || pv.activeProviderId == 'ollama_local'),
    );
    final models = <String>{
      if (agent.model.trim().isNotEmpty) agent.model.trim(),
      for (final p in configuredProviders) ...p.models,
      if (_model.trim().isNotEmpty) _model.trim(),
    };
    return models.where((m) => m.trim().isNotEmpty).toList();
  }

  void _applyModelOverride(String nextModel) {
    setState(() => _model = nextModel);
    widget.runtime?.updateActiveSessionBinding(modelOverride: nextModel);
    OxToast.show(
      context,
      nextModel.isEmpty ? '已恢复跟随默认模型' : '已切换为 $nextModel',
      tone: OxToastTone.info,
    );
  }

  void _applyAgentBinding(OxAgentSummary nextAgent) {
    setState(() => _agentId = nextAgent.id);
    widget.runtime?.updateActiveSessionBinding(agentId: nextAgent.id);
    OxToast.show(
      context,
      '已切换助手为 ${nextAgent.name}',
      tone: OxToastTone.info,
    );
  }

  bool _isToolEnabled(String toolName) {
    final reg = widget.providers?.toolRegistry;
    if (reg == null) return false;
    final tool = reg.byName(toolName);
    if (tool == null) return false;
    return tool.enabled && tool.policy != OxToolPolicy.deny;
  }

  void _toggleTool(String toolName, bool enabled) {
    final reg = widget.providers?.toolRegistry;
    if (reg == null) return;
    final existing = reg.byName(toolName);
    if (existing == null) return;
    reg.upsert(
      existing.copyWith(
        enabled: enabled,
        policy: enabled
            ? (existing.policy == OxToolPolicy.deny
                ? OxToolPolicy.ask
                : existing.policy)
            : OxToolPolicy.deny,
      ),
    );
    setState(() {});
  }

  Future<void> _exportConversationMarkdown() async {
    final rt = widget.runtime;
    if (rt == null || rt.messages.isEmpty) {
      OxToast.show(context, '当前会话暂无可导出的消息', tone: OxToastTone.info);
      return;
    }
    final md = rt.exportMessages(OxExportFormat.markdown);
    await Clipboard.setData(ClipboardData(text: md));
    if (!mounted) return;
    OxToast.show(
      context,
      '已复制 ${rt.messages.length} 条消息（Markdown）',
      tone: OxToastTone.success,
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;
    final pv = widget.providers;
    final rt = widget.runtime;
    final agent = pv?.resolveAgent(_agentId);
    final activeAgents = pv == null
        ? const <OxAgentSummary>[]
        : pv.agents.where((a) => !a.archived).toList();
    final providerModels = _resolveAvailableModels();
    final modelChoices = <String>['', ...providerModels];
    final builtinKeys = const <({String id, String label})>[
      (id: 'memory_add', label: '写入记忆'),
      (id: 'desk_note_add', label: '创建应用便签'),
      (id: 'workspace_write', label: '写入工作区文件'),
      (id: 'shell_exec', label: '执行本地终端命令'),
    ];

    return OxPageScaffold(
      title: '会话设置',
      children: [
        OxCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('会话名称', style: t.typography.sectionTitle),
              SizedBox(height: sp.sm),
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: OxTextField(
                      controller: _titleCtrl,
                      hint: '输入会话标题',
                    ),
                  ),
                  SizedBox(width: sp.sm),
                  OxButton(
                    label: '保存',
                    tone: OxButtonTone.primary,
                    onPressed: () {
                      final trimmed = _titleCtrl.text.trim();
                      if (trimmed.isEmpty) return;
                      rt?.renameActiveSession(trimmed);
                      OxToast.show(context, '已保存会话名称');
                    },
                  ),
                ],
              ),
              if (agent != null) ...[
                SizedBox(height: sp.md),
                Divider(height: 1, color: t.colors.borderSubtle),
                SizedBox(height: sp.sm),
                Row(
                  children: [
                    OxAvatar(
                      name: agent.name,
                      avatarSpec: agent.avatar,
                      size: 28,
                      isAssistant: true,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '所属智能体',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: t.typography.label.copyWith(
                              color: t.colors.inkMuted,
                            ),
                          ),
                          Text(
                            agent.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: t.typography.body.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                if (activeAgents.length > 1) ...[
                  SizedBox(height: sp.sm),
                  OxChoiceChipGroup<String>(
                    scrollable: false,
                    compact: true,
                    items: activeAgents
                        .map(
                          (a) => OxSegmentItem<String>(
                            value: a.id,
                            label: a.name,
                          ),
                        )
                        .toList(),
                    selectedValue: _agentId,
                    onChanged: (id) {
                      final picked = pv!.resolveAgent(id);
                      _applyAgentBinding(picked);
                    },
                  ),
                ],
              ],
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
                    child: Text('会话模型', style: t.typography.sectionTitle),
                  ),
                  if (widget.onOpenProviders != null)
                    OxButton(
                      label: '推理参数',
                      tone: OxButtonTone.ghost,
                      size: OxButtonSize.compact,
                      onPressed: widget.onOpenProviders,
                    ),
                ],
              ),
              SizedBox(height: sp.sm),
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
                selectedValue: _model,
                onChanged: _applyModelOverride,
              ),
            ],
          ),
        ),
        SizedBox(height: sp.md),
        OxCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('记忆范围', style: t.typography.sectionTitle),
              SizedBox(height: sp.sm),
              OxGlassSegmentedTrack<String>(
                options: const <OxGlassSegmentOption<String>>[
                  OxGlassSegmentOption(value: '全局', label: '全局'),
                  OxGlassSegmentOption(value: '仅本会话', label: '仅本会话'),
                ],
                selectedValue: _memoryScope,
                trackTint: t.colors.surfaceSubtle,
                trackFallbackColor: t.colors.surfaceSubtle,
                trackBorderColor: t.colors.borderDefault,
                activePillColor: t.colors.surfaceElevated,
                activePillBorderColor: t.colors.borderDefault,
                activeTextColor: t.colors.contentPrimary,
                inactiveTextColor: t.colors.contentSecondary,
                blurTier: t.id == 'obsidian_glass'
                    ? OxGlassBlurTier.staticBlur
                    : OxGlassBlurTier.none,
                reduceMotion: OxMotionScope.of(context).isReduced,
                onChanged: (v) => setState(() => _memoryScope = v),
              ),
            ],
          ),
        ),
        if (pv != null) ...[
          SizedBox(height: sp.md),
          const OxSectionHeader(title: '工具权限'),
          SizedBox(height: sp.xs),
          OxCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (var i = 0; i < builtinKeys.length; i++)
                  OxListTile(
                    title: builtinKeys[i].label,
                    showDivider: i < builtinKeys.length - 1,
                    trailing: OxSwitch(
                      value: _isToolEnabled(builtinKeys[i].id),
                      semanticLabel: builtinKeys[i].label,
                      onChanged: (v) => _toggleTool(builtinKeys[i].id, v),
                    ),
                  ),
              ],
            ),
          ),
        ],
        if (rt != null) ...[
          SizedBox(height: sp.md),
          OxCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '当前会话 ${rt.messages.length} 条消息',
                  style: t.typography.sectionTitle,
                ),
                SizedBox(height: sp.xs),
                Text(
                  '支持一键复制整段 Markdown 或保留最近 4 条压缩上下文。',
                  style: t.typography.bodyMuted,
                ),
                SizedBox(height: sp.sm),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OxButton(
                      label: '导出 Markdown',
                      icon: Icons.ios_share_rounded,
                      tone: OxButtonTone.secondary,
                      size: OxButtonSize.compact,
                      onPressed: _exportConversationMarkdown,
                    ),
                    OxButton(
                      label: '压缩上下文',
                      icon: Icons.compress_rounded,
                      tone: OxButtonTone.secondary,
                      size: OxButtonSize.compact,
                      onPressed: () {
                        final res = rt.compactLocalSessionHistory(
                          keepRecent: 4,
                        );
                        OxToast.show(context, res.message);
                      },
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}
