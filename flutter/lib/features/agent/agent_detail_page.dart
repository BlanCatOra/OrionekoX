import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/harness/harness_types.dart';
import 'package:orionekox/core/services/ox_notification_sync_service.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/core/services/ox_avatar_photo.dart';
import 'package:orionekox/features/agent/agent_edit_variants_page.dart';
import 'package:orionekox/features/agent/agent_mcp_sheet.dart';
import 'package:orionekox/features/agent/agent_sampling_fields.dart';
import 'package:orionekox/features/agent/agent_stats_page.dart';
import 'package:orionekox/features/agent/agent_today_page.dart';
import 'package:orionekox/features/agent/character_book_sheet.dart';
import 'package:orionekox/features/agent/device_usage_page.dart';
import 'package:orionekox/features/agent/standalone_book_sheet.dart';
import 'package:orionekox/features/agent/character_card_page.dart';
import 'package:orionekox/features/agent/persona_editor_page.dart';
import 'package:orionekox/features/agent_diary/agent_diary_page.dart';
import 'package:orionekox/features/agent_accounts/agent_accounts_page.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/integrations/workflow_runtime.dart';
import 'package:orionekox/features/settings/harness_connection_page.dart';
import 'package:orionekox/features/workspace/agent_artifacts_page.dart';
import 'package:orionekox/features/workspace/workspace_page.dart';
import 'package:ox_glass/ox_glass.dart';

class AgentDetailPage extends StatefulWidget {
  const AgentDetailPage({
    super.key,
    this.providers,
    this.agentId,
    this.runtime,
    this.workflows,
    this.openWorkflowChat,
    this.diarySharing,
  });

  /// 共享状态；为空时不显示需要读写配置的入口。
  final OxAppProviders? providers;

  /// 要展示的 Agent；为空时使用当前 Agent。
  final String? agentId;

  /// 聊天运行时；传入后统计真实会话与消息数。
  final OxChatRuntimeController? runtime;
  final OxWorkflowRuntime? workflows;
  final void Function(OxChatTaskRef)? openWorkflowChat;
  final OxDiaryConversationSharing Function(String agentId)? diarySharing;

  @override
  State<AgentDetailPage> createState() => _AgentDetailPageState();
}

class _AgentDetailPageState extends State<AgentDetailPage> {
  bool _exportingCard = false;
  bool _managingBook = false;

  Future<void> _manageBook(OxAgentSummary owner) async {
    if (_managingBook) return;
    _managingBook = true;
    try {
      final app = providers!;
      final current = app.activeAgentById(owner.id);
      if (current == null || !current.sameBookSource(owner)) {
        OxToast.show(context, '角色书资料已更改，请重新打开。');
        return;
      }
      await manageStandaloneBook(context, app, current, stillHere: () =>
          mounted && (widget.agentId ?? app.currentAgentId) == owner.id &&
          app.activeAgentById(owner.id) != null);
    } finally {
      _managingBook = false;
    }
  }

  Future<void> _exportCard(OxAppProviders app, String id) async {
    if (_exportingCard) return;
    setState(() => _exportingCard = true);
    try {
      await exportCharacterCard(context, app, id);
    } finally {
      if (mounted) setState(() => _exportingCard = false);
    }
  }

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
  void _updateSampling({
    double? temperature,
    int? maxTokens,
    double? topP,
    int? topK,
    bool inheritTopP = false,
    bool inheritTopK = false,
    bool inheritTemperature = false,
    bool inheritMaxTokens = false,
    String? toolPolicy,
  }) {
    final p = providers;
    final agent = p?.activeAgentById(agentId ?? p.currentAgentId);
    if (p == null || agent == null) return;
    p.upsertAgent(
      agent.copyWith(
        temperature: temperature,
        maxTokens: maxTokens,
        inheritTemperature: inheritTemperature,
        topPOverride: topP,
        topKOverride: topK,
        inheritTopP: inheritTopP,
        inheritTopK: inheritTopK,
        inheritMaxTokens: inheritMaxTokens,
        toolPolicy: toolPolicy,
      ),
    );
  }

  Future<void> _pickAvatar(OxAgentSummary agent) async {
    final p = providers;
    if (p == null) return;
    final picked = await OxAvatarPickerSheet.edit(
      context,
      title: '选择助手头像',
      displayName: agent.name,
      current: OxAvatarChoice(agent.avatar),
      isAssistant: true,
    );
    if (picked == null || !mounted) return;
    try {
      final saved = await picked.commit(
        p.persistence?.filePath,
        (spec) => mounted && ModalRoute.of(context)?.isCurrent != false
            ? p.saveAgentProfile(agent, agent.copyWith(avatar: spec))
            : false,
      );
      if (mounted) OxToast.show(context, saved ? '已更新助手头像' : '助手头像未保存，请重试。');
    } on FileSystemException {
      if (mounted) OxToast.show(context, '头像未保存，请检查存储空间。');
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;
    final targetAgentId = agentId ?? providers?.currentAgentId ?? '';
    final targetAgent = providers?.activeAgentById(targetAgentId);
    if (providers != null && targetAgent == null) {
      return const OxPageScaffold(
        title: 'Agent 详情',
        children: [Text('这段会话的 Agent 资料已不可用。')],
      );
    }

    final session = widget.runtime?.activeSession;
    final model = providers?.resolveEffectiveModel(
      agentId: targetAgentId,
      modelOverride: session?.agentId == targetAgentId ? session!.modelOverride : '',
    ) ?? '';
    final isDark = t.brightness == Brightness.dark;
    return OxPageScaffold(
      title: 'Agent 详情',
      subtitle: targetAgent == null
          ? '未选择助手'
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
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  OxAvatar(
                    name: targetAgent?.name ?? '文献与综述助手',
                    avatarSpec: targetAgent?.avatar ?? '',
                    size: 44,
                    isAssistant: true,
                    onTap: targetAgent == null
                        ? null
                        : () => _pickAvatar(targetAgent),
                  ),
                  SizedBox(width: sp.sm),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                targetAgent?.name ?? '文献与综述助手',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: t.typography.cardTitle,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Flexible(
                              flex: 0,
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(maxWidth: 140),
                                child: OxBadge(
                                  label: targetAgent?.model.isNotEmpty == true
                                      ? targetAgent!.model
                                      : '未指定模型',
                                  tone: OxBadgeTone.accent,
                                ),
                              ),
                            ),
                          ],
                        ),
                        SizedBox(height: sp.xxs),
                        Text(
                          targetAgent == null
                              ? '未选择助手'
                              : (targetAgent.systemPrompt.isEmpty
                                  ? '未设置系统提示词 · 点击头像可自定义形象'
                                  : _firstLine(targetAgent.systemPrompt)),
                          style: t.typography.bodyMuted,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              SizedBox(height: sp.sm),
              Row(
                children: [
                  Expanded(
                    child: OxGlassMetricTile(
                      eyebrow: '对话会话',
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
                      eyebrow: '长期记忆',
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
            padding: EdgeInsets.zero,
            child: OxListTile(
              title: '个人空间',
              leading: const Icon(Icons.calendar_today_outlined, size: 19),
              showDivider: false,
              showChevron: true,
              onTap: () => showOxAgentToday(
                context,
                providers: providers!,
                agentId: targetAgent.id,
                workflows: widget.workflows,
                openChat: widget.openWorkflowChat,
                diarySharing: widget.diarySharing?.call(targetAgent.id),
              ),
            ),
          ),
          SizedBox(height: sp.md),
          OxCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('采样参数', style: t.typography.cardTitle),
                SizedBox(height: sp.sm),
                if (providers!.agentUsesHarness(targetAgent))
                  Text(
                    '采样由 ${oxHarnessLabel(targetAgent.harness)} 管理',
                    style: t.typography.bodyMuted,
                  )
                else
                  AgentSamplingFields(
                    agent: targetAgent,
                    provider: providers!.resolveProviderForAgent(targetAgent),
                    model: model,
                    onTemperature: (v) => _updateSampling(
                      temperature: v,
                      inheritTemperature: v == null,
                    ),
                    onTopP: (v) => _updateSampling(topP: v, inheritTopP: v == null),
                    onTopK: (v) => _updateSampling(topK: v, inheritTopK: v == null),
                    onMaxTokens: (v) => _updateSampling(
                      maxTokens: v,
                      inheritMaxTokens: v == null,
                    ),
                  ),
                SizedBox(height: sp.md),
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
                showChevron: true,
                onTap: () => Navigator.of(context).push(
                  OxPageRoute<void>(
                    builder: (_) => AgentEditVariantsPage(
                      providers: providers,
                      agentId: targetAgentId,
                      sourceAvailable: widget.runtime?.memorySourceAvailable,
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
                title: '人设与资料',
                showChevron: true,
                onTap: () => Navigator.of(context).push(
                  OxPageRoute<void>(
                    builder: (_) => PersonaEditorPage(
                      providers: providers,
                      sourceAvailable: widget.runtime?.memorySourceAvailable,
                      agentId: targetAgentId,
                    ),
                  ),
                ),
              ),
              if (providers != null && targetAgent != null)
                OxListTile(
                  leading: Icon(
                    Icons.extension_outlined,
                    size: 18,
                    color: t.colors.inkMuted,
                  ),
                  title: 'MCP',
                  showChevron: true,
                  onTap: () => showOxAgentMcp(context, providers!, targetAgent.id),
                ),
              if (providers != null && targetAgent != null)
                OxListTile(
                  title: '专属文件',
                  leading: Icon(
                    Icons.folder_outlined,
                    size: 18,
                    color: t.colors.inkMuted,
                  ),
                  showChevron: true,
                  onTap: () => oxPushPage<void>(
                    context,
                    Theme(
                      data: Theme.of(context),
                      child: OxThemeScope(
                        tokens: t,
                        child: OxMotionScope(
                          config: OxMotionScope.of(context),
                          child: WorkspacePage(
                            providers: providers!,
                            agentId: targetAgent.id,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              if (providers != null && targetAgent != null)
                OxListTile(
                  leading: Icon(
                    Icons.collections_bookmark_outlined,
                    size: 18,
                    color: t.colors.inkMuted,
                  ),
                  title: '作品库',
                  showChevron: true,
                  onTap: () => showOxAgentArtifacts(
                    context,
                    providers: providers!,
                    agentId: targetAgent.id,
                  ),
                ),
              if (providers != null && targetAgent != null)
                OxListTile(
                  leading: Icon(
                    Icons.book_outlined,
                    size: 18,
                    color: t.colors.inkMuted,
                  ),
                  title: '日记',
                  showChevron: true,
                  onTap: () => showOxAgentDiary(
                    context,
                    providers: providers!,
                    agentId: targetAgent.id,
                    sharing: widget.diarySharing?.call(targetAgent.id),
                  ),
                ),
              if (providers != null && targetAgent != null)
                OxListTile(
                  leading: Icon(
                    Icons.public_outlined,
                    size: 18,
                    color: t.colors.inkMuted,
                  ),
                  title: '账号与活动',
                  showChevron: true,
                  onTap: () => showOxAgentAccounts(
                    context,
                    accounts: providers!.agentAccounts,
                    agentId: targetAgent.id,
                    agentName: targetAgent.name,
                  ),
                ),
              if (Platform.isAndroid &&
                  providers != null &&
                  targetAgent != null &&
                  !providers!.agentUsesHarness(targetAgent))
                OxListTile(
                  leading: Icon(
                    Icons.timelapse_rounded,
                    size: 18,
                    color: t.colors.inkMuted,
                  ),
                  title: DeviceUsagePage.title,
                  showChevron: true,
                  onTap: () {
                    final sharing = providers!.deviceUsage;
                    final id = targetAgent.id;
                    Navigator.of(context).push(
                      OxPageRoute<void>(
                        builder: (_) => DeviceUsagePage(
                          agentName: targetAgent.name,
                          platform: sharing.platform,
                          loadSelection: () => sharing.selection(id),
                          saveSelection: (apps) => sharing.saveSelection(id, apps),
                          lastRead: () => sharing.lastRead(id),
                          clearReadHistory: () => sharing.clearReadHistory(id),
                        ),
                      ),
                    );
                  },
                ),
              if (targetAgent?.characterBook case final book?)
                CharacterBookTile(
                  book: book,
                  enabled: targetAgent!.activeBookEnabled,
                  pausedEntries: targetAgent.pausedBookEntries,
                  sourceAction: targetAgent.standaloneBook == null
                      ? '导入独立角色书'
                      : '管理独立角色书',
                  onManageSource: () => _manageBook(targetAgent),
                  onEntryChanged: (index, value) => providers!
                      .saveCharacterBookEntryUse(targetAgent, index, value),
                  onChanged: (value) =>
                      providers!.saveCharacterBookUse(targetAgent, value),
                )
              else if (providers != null && targetAgent != null)
                OxListTile(
                  title: '角色书',
                  subtitle: targetAgent.standaloneBook == null
                      ? '从 JSON 导入独立角色书'
                      : '当前独立角色书无法读取，点击管理',
                  leading: const Icon(Icons.menu_book_outlined),
                  showChevron: true,
                  onTap: () => _manageBook(targetAgent),
                ),
              if (providers != null && targetAgent != null)
                OxListTile(
                  leading: Icon(
                    Icons.ios_share_outlined,
                    size: 18,
                    color: t.colors.inkMuted,
                  ),
                  title: '导出角色卡',
                  showChevron: true,
                  onTap: _exportingCard
                      ? null
                      : () => _exportCard(providers!, targetAgent.id),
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
                    OxPageRoute<void>(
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
                  OxPageRoute<void>(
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
