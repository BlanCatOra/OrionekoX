import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/ox_notification_sync_service.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/core/services/ox_avatar_photo.dart';
import 'package:orionekox/features/agent/agent_mcp_sheet.dart';
import 'package:orionekox/features/agent/agent_tools_page.dart';
import 'package:orionekox/features/agent/agent_stats_page.dart';
import 'package:orionekox/features/agent/agent_today_page.dart';
import 'package:orionekox/features/agent/character_book_sheet.dart';
import 'package:orionekox/features/agent/device_usage_page.dart';
import 'package:orionekox/features/agent/standalone_book_sheet.dart';
import 'package:orionekox/features/agent/character_card_page.dart';
import 'package:orionekox/features/agent/persona_editor_page.dart';
import 'package:orionekox/features/agent_diary/agent_diary_page.dart';
import 'package:orionekox/features/agent_accounts/agent_accounts_page.dart';
import 'package:orionekox/features/agent_edit/variants/paper_ink/agent_edit_page.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/integrations/workflow_runtime.dart';
import 'package:orionekox/features/settings/harness_connection_page.dart';
import 'package:orionekox/features/workspace/agent_artifacts_page.dart';
import 'package:orionekox/features/workspace/workspace_page.dart';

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
      await manageStandaloneBook(
        context,
        app,
        current,
        stillHere: () =>
            mounted &&
            (widget.agentId ?? app.currentAgentId) == owner.id &&
            app.activeAgentById(owner.id) != null,
      );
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
    return providers.memoryStore
        .recordsOf(id)
        .where((record) => record.isLongTerm)
        .length;
  }

  int get _imagesCount {
    final runtime = widget.runtime;
    final owner = agentId ?? providers?.currentAgentId;
    if (runtime == null || owner == null) return -1;
    return runtime.sessions
        .where((session) => session.agentId == owner)
        .expand((session) => runtime.messagesOf(session.id))
        .where(
          (message) =>
              message.isImageGenerationReply && message.attachments.isNotEmpty,
        )
        .length;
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
    final modelOverride = session?.agentId == targetAgentId
        ? session!.modelOverride.trim()
        : '';
    final hasModel =
        targetAgent != null &&
        (modelOverride.isNotEmpty ||
            targetAgent.model.trim().isNotEmpty ||
            providers?.resolveProviderForAgent(targetAgent)?.isConfigured ==
                true);
    final model = hasModel
        ? providers?.resolveEffectiveModel(
                agentId: targetAgentId,
                modelOverride: modelOverride,
              ) ??
              ''
        : '';
    final modelLabel = targetAgent?.usesHarness == true
        ? targetAgent!.harnessModel
        : model;
    return OxPageScaffold(
      title: 'Agent 详情',
      trailing: targetAgent == null
          ? null
          : OxButton(
              label: '编辑',
              semanticLabel: '编辑 Agent',
              tone: OxButtonTone.tintedCapsule,
              size: OxButtonSize.compact,
              onPressed: () => Navigator.of(context).push(
                OxPageRoute<void>(
                  builder: (_) => PaperInkAgentEditPage(
                    providers: providers,
                    agent: targetAgent,
                  ),
                ),
              ),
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
                    name: targetAgent?.name ?? 'Agent',
                    avatarSpec: targetAgent?.avatar ?? '',
                    size: 48,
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
                        Text(
                          targetAgent?.name ?? 'Agent',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: t.typography.cardTitle,
                        ),
                        if (providers != null)
                          Text(
                            modelLabel.isEmpty ? '未配置模型' : modelLabel,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: t.typography.bodyMuted,
                          ),
                      ],
                    ),
                  ),
                ],
              ),
              SizedBox(height: sp.md),
              Divider(height: 1, color: t.colors.borderSubtle),
              SizedBox(height: sp.md),
              Wrap(
                spacing: sp.lg,
                runSpacing: sp.sm,
                children: [
                  for (final (label, count) in [
                    ('会话', _sessionCount),
                    ('生成图片', _imagesCount),
                    ('长期记忆', _memoryCount),
                  ])
                    Semantics(
                      container: true,
                      label: '$label ${count < 0 ? '未知' : count}',
                      excludeSemantics: true,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            count < 0 ? '—' : '$count',
                            style: t.typography.cardTitle,
                          ),
                          SizedBox(height: sp.xs),
                          Text(label, style: t.typography.bodyMuted),
                        ],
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
        ],
        SizedBox(height: sp.md),
        OxCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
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
                    Icons.build_outlined,
                    size: 18,
                    color: t.colors.inkMuted,
                  ),
                  title: '本机工具',
                  showChevron: true,
                  onTap: () => oxPushPage<void>(
                    context,
                    AgentToolsPage(
                      providers: providers!,
                      agentId: targetAgent.id,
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
                  title: 'MCP 授权',
                  showChevron: true,
                  onTap: () =>
                      showOxAgentMcp(context, providers!, targetAgent.id),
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
                          saveSelection: (apps) =>
                              sharing.saveSelection(id, apps),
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
