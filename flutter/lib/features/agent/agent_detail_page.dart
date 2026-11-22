import 'package:material_ui/material_ui.dart';
import 'package:ox_glass/ox_glass.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/harness/harness_types.dart';
import 'package:orionekox/features/agent/agent_edit_variants_page.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/agent/agent_stats_page.dart';
import 'package:orionekox/features/agent/persona_editor_page.dart';
import 'package:orionekox/features/settings/harness_connection_page.dart';

class AgentDetailPage extends StatefulWidget {
  const AgentDetailPage({
    super.key,
    this.providers,
    this.agentId,
    this.runtime,
  });

  /// 共享状态；为空时不显示需要读写配置的入口。
  final OxAppProviders? providers;

  /// 要展示的 Agent；为空时使用当前 Agent。
  final String? agentId;

  /// 聊天运行时；传入后统计真实会话与消息数。
  final OxChatRuntimeController? runtime;

  @override
  State<AgentDetailPage> createState() => _AgentDetailPageState();
}

class _AgentDetailPageState extends State<AgentDetailPage> {
  OxAppProviders? get providers => widget.providers;
  String? get agentId => widget.agentId;

  @override
  void initState() {
    super.initState();
    providers?.addListener(_onChanged);
  }

  @override
  void dispose() {
    providers?.removeListener(_onChanged);
    super.dispose();
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  /// 真实会话数；无 runtime 时为 -1。
  int get _sessionCount {
    final runtime = widget.runtime;
    final providers = widget.providers;
    if (runtime == null || providers == null) return -1;
    final id = widget.agentId ?? providers.currentAgentId;
    return runtime.sessions.where((s) => s.agentId == id).length;
  }

  /// 真实记忆条数；无 providers 时为 -1。
  int get _memoryCount {
    final providers = widget.providers;
    if (providers == null) return -1;
    final id = widget.agentId ?? providers.currentAgentId;
    return providers.memoryStore.recordsOf(id).length;
  }

  /// 写回采样参数，其余字段保持不变。
  void _updateSampling({double? temperature, int? maxTokens, String? toolPolicy}) {
    final p = providers;
    final agent = p?.resolveAgent(agentId ?? p.currentAgentId);
    if (p == null || agent == null) return;
    p.upsertAgent(
      agent.copyWith(
        temperature: temperature,
        maxTokens: maxTokens,
        toolPolicy: toolPolicy,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;
    // 目标 Agent 以传入 ID 为准；未传时用当前 Agent。这样从实际入口
    // 进入时编辑的始终是用户正在使用的那个 Agent。
    final targetAgentId =
        agentId ?? providers?.currentAgentId ?? '';
    final targetAgent = providers?.resolveAgent(targetAgentId);

    final isDark = t.brightness == Brightness.dark;
    return OxPageScaffold(
      title: 'Agent 详情',
      subtitle: targetAgent == null
          ? '未选择 Agent'
          : '${targetAgent.name} · ${targetAgent.usesHarness ? oxHarnessLabel(targetAgent.harness) : '本地模型'}',
      children: [
        OxMaterialBevelFrame(
          backgroundColor: t.colors.surfaceElevated,
          borderRadius: t.radius.lg,
          isDark: isDark,
          padding: EdgeInsets.all(sp.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          targetAgent?.name ?? '文献与综述助手',
                          style: t.typography.cardTitle,
                        ),
                        SizedBox(height: sp.xs),
                        Text(
                          targetAgent == null
                              ? '未选择 Agent'
                              : (targetAgent.systemPrompt.isEmpty
                                  ? '未设置系统提示'
                                  : _firstLine(targetAgent.systemPrompt)),
                          style: t.typography.bodyMuted,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  SizedBox(width: sp.sm),
                  OxBadge(
                    label: targetAgent?.model.isNotEmpty == true
                        ? targetAgent!.model
                        : '未指定模型',
                    tone: OxBadgeTone.accent,
                  ),
                ],
              ),
              SizedBox(height: sp.md),
              Row(
                children: [
                  Expanded(
                    child: OxGlassMetricTile(
                      eyebrow: 'SESSIONS',
                      value: _sessionCount < 0 ? '—' : '$_sessionCount',
                      caption: _sessionCount < 0
                          ? '会话数未知'
                          : '$_sessionCount 个会话',
                      leadingIcon: Icons.chat_bubble_outline_rounded,
                      backgroundColor: t.colors.surfaceSubtle,
                      foregroundColor: t.colors.contentPrimary,
                      mutedColor: t.colors.contentSecondary,
                      accentColor: t.colors.brandPrimary,
                      isDark: isDark,
                    ),
                  ),
                  SizedBox(width: sp.sm),
                  Expanded(
                    child: OxGlassMetricTile(
                      eyebrow: 'MEMORIES',
                      value: _memoryCount < 0 ? '—' : '$_memoryCount',
                      caption: _memoryCount < 0
                          ? '记忆数未知'
                          : '记忆 $_memoryCount 条',
                      leadingIcon: Icons.auto_awesome_outlined,
                      backgroundColor: t.colors.surfaceSubtle,
                      foregroundColor: t.colors.contentPrimary,
                      mutedColor: t.colors.contentSecondary,
                      accentColor: t.colors.statusSuccess,
                      isDark: isDark,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        if (targetAgent != null) ...[
          SizedBox(height: sp.md),
          OxCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('采样参数', style: t.typography.cardTitle),
                SizedBox(height: sp.xs),
                Text(
                  '温度 ${targetAgent.temperature.toStringAsFixed(2)} · '
                  '最大 ${targetAgent.maxTokens} token · '
                  '工具 ${_toolPolicyLabel(targetAgent.toolPolicy)}',
                  style: t.typography.bodyMuted,
                ),
                SizedBox(height: sp.sm),
                OxParameterSlider(
                  label: '采样温度（Temperature）',
                  description: targetAgent.temperature <= 0.3
                      ? '更保守准确，适合代码分析与事实核对'
                      : targetAgent.temperature <= 0.9
                          ? '兼顾准确度与表达自然度（日常推荐）'
                          : '更有发散性与创意，适合写作与头脑风暴',
                  value: targetAgent.temperature.clamp(0.0, 2.0),
                  min: 0,
                  max: 2,
                  divisions: 40,
                  defaultValue: 0.7,
                  valueLabel: targetAgent.temperature.toStringAsFixed(2),
                  onChanged: (v) => _updateSampling(temperature: v),
                ),
                Text('工具调用策略', style: t.typography.label),
                SizedBox(height: sp.xs),
                OxSegmentedControl<String>(
                  items: <String>['auto', 'always', 'never']
                      .map(
                        (policy) => OxSegmentItem<String>(
                          value: policy,
                          label: _toolPolicyLabel(policy),
                        ),
                      )
                      .toList(),
                  selectedValue: targetAgent.toolPolicy,
                  onChanged: (policy) => _updateSampling(toolPolicy: policy),
                ),
                SizedBox(height: sp.md),
                Text('最大输出 Token', style: t.typography.label),
                SizedBox(height: sp.xs),
                OxSegmentedControl<int>(
                  items: <int>[1024, 4096, 8192, 16384]
                      .map(
                        (tokens) => OxSegmentItem<int>(
                          value: tokens,
                          label: '$tokens',
                        ),
                      )
                      .toList(),
                  selectedValue: targetAgent.maxTokens,
                  onChanged: (tokens) => _updateSampling(maxTokens: tokens),
                ),
              ],
            ),
          ),
        ],
        SizedBox(height: sp.md),
        OxCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              OxListTile(
                leading: Icon(
                  Icons.tune_rounded,
                  size: 18,
                  color: t.colors.inkMuted,
                ),
                title: '编辑 Agent',
                subtitle: '名称、模型与系统提示词',
                showChevron: true,
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => AgentEditVariantsPage(
                      providers: providers,
                      agentId: targetAgentId,
                    ),
                  ),
                ),
              ),
              OxListTile(
                leading: Icon(
                  Icons.auto_stories_outlined,
                  size: 18,
                  color: t.colors.inkMuted,
                ),
                title: '结构化人设编辑器',
                subtitle: '分段提示词、变量插入与实时预览',
                showChevron: true,
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => PersonaEditorPage(providers: providers),
                  ),
                ),
              ),
              if (providers != null)
                OxListTile(
                  leading: Icon(
                    Icons.hub_outlined,
                    size: 18,
                    color: t.colors.inkMuted,
                  ),
                  title: 'Harness 连接',
                  subtitle: '宿主桥接地址、鉴权与后端能力',
                  showChevron: true,
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => HarnessConnectionPage(
                        providers: providers!,
                        agentId: targetAgentId,
                      ),
                    ),
                  ),
                ),
              OxListTile(
                leading: Icon(
                  Icons.bar_chart_rounded,
                  size: 18,
                  color: t.colors.inkMuted,
                ),
                title: '使用统计',
                subtitle: 'Token 消耗、工具调用与活跃时段',
                showChevron: true,
                showDivider: false,
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => AgentStatsPage(
                      providers: providers,
                      runtime: widget.runtime,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// 工具策略的可读名；未知值按自动处理。
String _toolPolicyLabel(String policy) {
  switch (policy) {
    case 'always':
      return '总是允许';
    case 'never':
      return '从不调用';
    default:
      return '自动';
  }
}

/// 取系统提示的第一行作为简介；过长时截断。
String _firstLine(String prompt) {
  final line = prompt.trim().split('\n').first.trim();
  if (line.length <= 40) return line;
  return '${line.substring(0, 40)}…';
}
