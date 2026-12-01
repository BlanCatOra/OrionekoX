import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/services/agents/ox_agent_stats_service.dart';
import 'package:orionekox/core/services/assessments/ox_assessment_catalog.dart';
import 'package:orionekox/core/services/ox_notification_sync_service.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/core/services/ox_avatar_photo.dart';
import 'package:orionekox/features/agent/agent_mcp_sheet.dart';
import 'package:orionekox/features/agent/agent_today_page.dart';
import 'package:orionekox/features/agent/waifu_rules_page.dart';
import 'package:orionekox/features/agent/character_card_page.dart';
import 'package:orionekox/features/agent_diary/agent_diary_page.dart';
import 'package:orionekox/features/agent_accounts/agent_accounts_page.dart';
import 'package:orionekox/features/agent_edit/variants/paper_ink/agent_edit_page.dart';
import 'package:orionekox/features/assessments/ox_assessment_page.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/integrations/workflow_runtime.dart';
import 'package:orionekox/features/settings/harness_connection_page.dart';
import 'package:orionekox/features/workspace/agent_artifacts_page.dart';

enum _AgentTab { list, stats }

class AgentWorkspacePage extends StatefulWidget {
  const AgentWorkspacePage({
    super.key,
    this.providers,
    this.runtime,
    this.workflows,
    this.openWorkflowChat,
    this.diarySharing,
  });

  final OxAppProviders? providers;
  final OxChatRuntimeController? runtime;
  final OxWorkflowRuntime? workflows;
  final void Function(OxChatTaskRef)? openWorkflowChat;
  final OxDiaryConversationSharing Function(String agentId)? diarySharing;

  @override
  State<AgentWorkspacePage> createState() => _AgentWorkspacePageState();
}

class _AgentWorkspacePageState extends State<AgentWorkspacePage> {
  _AgentTab _tab = _AgentTab.list;
  final List<OxAgentSummary> _fallbackAgents = <OxAgentSummary>[
    const OxAgentSummary(id: 'ox', name: 'Ox 助手', pinned: true, builtIn: true),
  ];
  String _fallbackSelectedId = 'ox';

  @override
  void initState() {
    super.initState();
    widget.providers?.addListener(_onChanged);
    widget.runtime?.addListener(_onChanged);
  }

  @override
  void dispose() {
    widget.providers?.removeListener(_onChanged);
    widget.runtime?.removeListener(_onChanged);
    super.dispose();
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  List<OxAgentSummary> get _agents =>
      widget.providers?.agents ?? _fallbackAgents;

  String get _selectedId =>
      widget.providers?.currentAgentId ?? _fallbackSelectedId;

  OxAgentSummary? get _current {
    final list = _agents;
    if (list.isEmpty) return null;
    return list.firstWhere(
      (a) => a.id == _selectedId,
      orElse: () => list.first,
    );
  }

  String _modelDisplayLabel(OxAgentSummary agent) {
    if (agent.model.trim().isNotEmpty) return agent.model.trim();
    final pv = widget.providers;
    if (pv != null && pv.resolveProviderForAgent(agent)?.isConfigured == true) {
      final resolved = pv.resolveEffectiveModel(agentId: agent.id);
      if (resolved.isNotEmpty) return resolved;
    }
    return '跟随默认';
  }

  void _selectAgent(OxAgentSummary agent) {
    if (widget.providers != null) {
      widget.providers!.setAgent(agent.id);
    } else {
      setState(() => _fallbackSelectedId = agent.id);
    }
  }

  OxAgentStats _statsFor(String agentId) {
    final rt = widget.runtime;
    if (rt == null) return const OxAgentStats();
    final counted = <(String, String)>{};
    final service = OxAgentStatsService(
      sessionsOf: (id) =>
          rt.sessions.where((s) => s.agentId == id).map((s) => s.id).toList(),
      messagesOf: (sessionId) => rt
          .uniqueActivityOf(sessionId, counted)
          .map(
            (m) => (
              isUser: m.isUser,
              toolSuccess: m.toolChain.map((t) => t.success).toList(),
              timestampMs: m.createdAtMs,
              inputTokens: m.inputTokens,
              outputTokens: m.outputTokens,
            ),
          )
          .toList(),
    );
    return service.aggregate(agentId);
  }

  List<int> _realHourlyBuckets(String agentId) {
    final buckets = List<int>.filled(8, 0);
    final rt = widget.runtime;
    if (rt == null) return buckets;
    final counted = <(String, String)>{};
    for (final s in rt.sessions.where((s) => s.agentId == agentId)) {
      for (final m in rt.uniqueActivityOf(s.id, counted)) {
        if (m.createdAtMs <= 0) continue;
        final hour = DateTime.fromMillisecondsSinceEpoch(m.createdAtMs).hour;
        final idx = (hour ~/ 3).clamp(0, 7);
        buckets[idx] += 1;
      }
    }
    return buckets;
  }

  void _openEditPage(OxAgentSummary agent) {
    Navigator.of(context).push(
      OxPageRoute<void>(
        builder: (_) => PaperInkAgentEditPage(
          agent: agent,
          sourceAvailable: widget.runtime?.memorySourceAvailable,
          providers: widget.providers,
          onSave: (draft) {
            final nextName = (draft['name']?.toString() ?? '').trim();
            final nextAvatar = (draft['avatar']?.toString() ?? '').trim();
            final nextPrompt = draft['prompt']?.toString() ?? '';
            final nextModel = (draft['model']?.toString() ?? '').trim();
            final updated = agent.copyWith(
              name: nextName.isEmpty ? agent.name : nextName,
              avatar: nextAvatar,
              systemPrompt: nextPrompt,
              promptModules: draft['promptModules'] as List<OxPromptModule>?,
              disabledTools: draft['disabledTools'] as Set<String>?,
              providerId: draft['providerId'] as String?,
              model: nextModel,
            );
            final idx = _fallbackAgents.indexWhere((a) => a.id == agent.id);
            if (idx >= 0) setState(() => _fallbackAgents[idx] = updated);
            Navigator.of(context).maybePop();
          },
          onCancel: () => Navigator.of(context).maybePop(),
        ),
      ),
    );
  }

  void _openAssessment(OxAppProviders providers, OxAgentSummary agent) {
    Navigator.of(context).push(
      OxPageRoute<void>(
        builder: (_) => OxAssessmentPage(
          store: providers.assessmentStore,
          providers: providers,
          initialPerspective: OxAssessmentPerspective.agent,
          agentId: agent.id,
        ),
      ),
    );
  }

  Future<void> _openAgentOptions(OxAgentSummary agent) async {
    final providers = widget.providers;
    final action = await OxSheet.show<VoidCallback>(
      context,
      title: agent.name,
      child: Builder(
        builder: (sheet) {
          final sp = OxThemeScope.of(sheet).spacing;
          Widget row(String title, VoidCallback run, {bool divider = true}) =>
              OxListTile(
                title: title,
                showChevron: true,
                showDivider: divider,
                onTap: () => Navigator.of(sheet).pop(run),
              );
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              OxCard(
                padding: EdgeInsets.zero,
                child: Column(
                  children: [
                    row(
                      '编辑与人设',
                      () => _openEditPage(agent),
                      divider: providers != null,
                    ),
                    if (providers != null) ...[
                      row('心理测评', () => _openAssessment(providers, agent)),
                      row(
                        'MCP 授权',
                        () => showOxAgentMcp(context, providers, agent.id),
                      ),
                      row(
                        'Harness',
                        () => Navigator.of(context).push(
                          OxPageRoute<void>(
                            builder: (_) => HarnessConnectionPage(
                              providers: providers,
                              agentId: agent.id,
                            ),
                          ),
                        ),
                        divider: false,
                      ),
                    ],
                  ],
                ),
              ),
              if (providers != null) ...[
                SizedBox(height: sp.md),
                OxCard(
                  padding: EdgeInsets.zero,
                  child: Column(
                    children: [
                      row(
                        '作品库',
                        () => showOxAgentArtifacts(
                          context,
                          providers: providers,
                          agentId: agent.id,
                        ),
                      ),
                      row(
                        '日记',
                        () => showOxAgentDiary(
                          context,
                          providers: providers,
                          agentId: agent.id,
                          sharing: widget.diarySharing?.call(agent.id),
                        ),
                      ),
                      row(
                        '账号',
                        () => showOxAgentAccounts(
                          context,
                          accounts: providers.agentAccounts,
                          agentId: agent.id,
                          agentName: agent.name,
                        ),
                        divider: false,
                      ),
                    ],
                  ),
                ),
                if (providers.agents.length > 1) ...[
                  SizedBox(height: sp.sm),
                  OxListTile(
                    title: '归档',
                    destructive: true,
                    showDivider: false,
                    onTap: () => Navigator.of(sheet).pop(() async {
                      final saved = await providers.setAgentArchived(
                        agent.id,
                        true,
                      );
                      if (mounted) {
                        OxToast.show(context, saved ? '已归档' : 'Agent 未归档');
                      }
                    }),
                  ),
                ],
              ],
            ],
          );
        },
      ),
    );
    if (!mounted ||
        (providers != null && providers.activeAgentById(agent.id) == null)) {
      return;
    }
    action?.call();
  }

  Future<void> _showArchived(OxAppProviders providers) {
    return OxSheet.show<void>(
      context,
      title: '已归档的 Agent',
      child: ListenableBuilder(
        listenable: providers,
        builder: (sheet, _) {
          final agents = providers.archivedAgents;
          if (agents.isEmpty) return const Text('暂无归档');
          return Column(
            children: [
              for (final agent in agents)
                OxListTile(
                  title: agent.name,
                  leading: OxAvatar(
                    name: agent.name,
                    avatarSpec: agent.avatar,
                    size: 22,
                    isAssistant: true,
                  ),
                  horizontalPadding: 0,
                  showDivider: agent != agents.last,
                  trailing: OxButton(
                    label: '恢复',
                    tone: OxButtonTone.secondary,
                    size: OxButtonSize.compact,
                    onPressed: () async {
                      final saved = await providers.setAgentArchived(
                        agent.id,
                        false,
                      );
                      if (sheet.mounted && !saved)
                        OxToast.show(sheet, 'Agent 未恢复');
                    },
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _openCreateSheet() async {
    String selectedModel = '';
    String providerId = '';
    var selectedAvatar = const OxAvatarChoice('');
    bool creating = false;
    final app = widget.providers;

    await OxSheet.show<void>(
      context,
      title: '新建 Agent',
      child: OxModalControllers(
        create: () => [TextEditingController()],
        builder: (_, ctrls) {
          final nameCtrl = ctrls.single;
          return StatefulBuilder(
            builder: (ctx, setSheetState) {
              final t = OxThemeScope.of(ctx);
              final sp = t.spacing;
              final providers =
                  app?.visibleProviders
                      .where((item) => item.isConfigured)
                      .toList() ??
                  const <OxProviderConfig>[];
              final selectedProvider = providerId.isEmpty
                  ? app?.activeProvider
                  : providers
                        .where((item) => item.id == providerId)
                        .firstOrNull;
              final models = selectedProvider?.isConfigured == true
                  ? selectedProvider!.models
                  : const <String>[];
              final fallback = selectedProvider?.selectedModel ?? '';
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (widget.providers case final app?)
                    OxListTile(
                      title: '从角色卡导入',
                      leading: const Icon(Icons.file_open_outlined),
                      showChevron: true,
                      onTap: creating
                          ? null
                          : () async {
                              setSheetState(() => creating = true);
                              try {
                                final added = await importCharacterCard(
                                  ctx,
                                  app,
                                );
                                if (added && ctx.mounted)
                                  Navigator.of(ctx).pop();
                              } finally {
                                if (ctx.mounted) {
                                  setSheetState(() => creating = false);
                                }
                              }
                            },
                    ),
                  Row(
                    children: [
                      OxAvatar(
                        name: nameCtrl.text.trim().isEmpty
                            ? 'A'
                            : nameCtrl.text.trim(),
                        avatarSpec: selectedAvatar.spec,
                        previewBytes: selectedAvatar.png,
                        size: 48,
                        circular: true,
                        isAssistant: true,
                        showActiveRing: true,
                        onTap: () async {
                          final picked = await OxAvatarPickerSheet.edit(
                            ctx,
                            title: '选择 Agent 头像',
                            displayName: nameCtrl.text.trim().isEmpty
                                ? '新建 Agent'
                                : nameCtrl.text.trim(),
                            current: selectedAvatar,
                            isAssistant: true,
                          );
                          if (picked != null && ctx.mounted) {
                            setSheetState(() => selectedAvatar = picked);
                          }
                        },
                      ),
                      SizedBox(width: sp.md),
                      Expanded(
                        child: OxTextField(
                          semanticLabel: '名称',
                          hint: 'Agent 名称',
                          textInputAction: TextInputAction.done,
                          controller: nameCtrl,
                          onChanged: (_) => setSheetState(() {}),
                        ),
                      ),
                    ],
                  ),
                  SizedBox(height: sp.md),
                  if (providers.length > 1) ...[
                    OxSelectField(
                      label: 'Provider',
                      options: {
                        '': '跟随默认',
                        for (final item in providers) item.id: item.name,
                      },
                      value: providerId,
                      onChanged: creating
                          ? null
                          : (id) => setSheetState(() {
                              providerId = id;
                              selectedModel = '';
                            }),
                    ),
                    SizedBox(height: sp.md),
                  ],
                  OxSelectField(
                    label: '默认模型',
                    options: {
                      '': fallback.isEmpty ? '跟随默认' : '跟随默认 · $fallback',
                      for (final id in models)
                        id: selectedProvider?.modelCatalog[id]?.name ?? id,
                    },
                    value: selectedModel,
                    searchHint: models.length > 5 ? '搜索模型' : null,
                    showIdentifiers: true,
                    onChanged: creating
                        ? null
                        : (id) => setSheetState(() => selectedModel = id),
                  ),
                  SizedBox(height: sp.md),
                  OxButton(
                    label: '创建 Agent',
                    expanded: true,
                    onPressed: creating
                        ? null
                        : () async {
                            setSheetState(() => creating = true);
                            try {
                              final saved = await selectedAvatar.commit(
                                widget.providers?.persistence?.filePath,
                                (spec) async {
                                  if (!ctx.mounted ||
                                      ModalRoute.of(ctx)?.isCurrent == false) {
                                    return false;
                                  }
                                  final newId =
                                      'ag_${DateTime.now().millisecondsSinceEpoch}';
                                  final newName = nameCtrl.text.trim().isEmpty
                                      ? '新建 Agent'
                                      : nameCtrl.text.trim();
                                  final created = OxAgentSummary(
                                    id: newId,
                                    name: newName,
                                    avatar: spec,
                                    providerId: providerId,
                                    model: selectedModel,
                                  );
                                  if (widget.providers != null) {
                                    if (!await widget.providers!.saveAgent(
                                      created,
                                    )) {
                                      return false;
                                    }
                                    widget.providers!.setAgent(newId);
                                  } else {
                                    setState(() {
                                      _fallbackAgents.add(created);
                                      _fallbackSelectedId = newId;
                                    });
                                  }
                                  return true;
                                },
                              );
                              if (!ctx.mounted) return;
                              if (saved) {
                                Navigator.of(ctx).pop();
                              } else {
                                OxToast.show(ctx, 'Agent 未保存，请重试。');
                              }
                            } on FileSystemException {
                              if (ctx.mounted) {
                                OxToast.show(ctx, '头像未保存，请检查存储空间。');
                              }
                            } finally {
                              if (ctx.mounted) {
                                setSheetState(() => creating = false);
                              }
                            }
                          },
                  ),
                ],
              );
            },
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;
    final current = _current;

    return OxPageScaffold(
      title: 'Agent',
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (current != null) ...[
            OxButton(
              label: '编辑',
              tone: OxButtonTone.secondary,
              size: OxButtonSize.compact,
              onPressed: () => _openEditPage(current),
            ),
            SizedBox(width: sp.xs),
          ],
          OxButton(
            label: '新建',
            icon: Icons.add_rounded,
            tone: OxButtonTone.primary,
            size: OxButtonSize.compact,
            onPressed: _openCreateSheet,
          ),
        ],
      ),
      children: [
        OxSegmentedControl<_AgentTab>(
          items: const <OxSegmentItem<_AgentTab>>[
            OxSegmentItem(value: _AgentTab.list, label: '列表'),
            OxSegmentItem(value: _AgentTab.stats, label: '使用情况'),
          ],
          selectedValue: _tab,
          onChanged: (tab) => setState(() => _tab = tab),
        ),
        SizedBox(height: sp.md),
        OxAnimatedTabBody(
          tabKey: _tab,
          child: switch (_tab) {
            _AgentTab.list => _buildListTab(t),
            _AgentTab.stats => _buildStatsTab(t),
          },
        ),
      ],
    );
  }

  Widget _buildListTab(OxThemeTokens t) {
    final sp = t.spacing;
    final agents = _agents;
    if (agents.isEmpty) {
      return OxCard(
        child: OxEmptyState(
          title: '暂无 Agent',
          actionHint: '点击新建开始配置',
          icon: Icons.smart_toy_outlined,
          actionLabel: '新建 Agent',
          onAction: _openCreateSheet,
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < agents.length; i++) ...[
          _buildAgentCard(t, agents[i], i),
          if (i < agents.length - 1) SizedBox(height: sp.sm),
        ],
        if (widget.providers case final providers?
            when providers.archivedAgents.isNotEmpty) ...[
          SizedBox(height: sp.md),
          OxListTile(
            title: '已归档',
            horizontalPadding: 0,
            showDivider: false,
            showChevron: true,
            onTap: () => _showArchived(providers),
          ),
        ],
      ],
    );
  }

  Widget _buildAgentCard(OxThemeTokens t, OxAgentSummary agent, int index) {
    final sp = t.spacing;
    final active = agent.id == _selectedId;

    return OxCard(
      highlighted: active,
      onTap: () => _selectAgent(agent),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              OxAvatar(
                name: agent.name,
                avatarSpec: agent.avatar,
                size: 42,
                isAssistant: true,
                showActiveRing: active,
              ),
              SizedBox(width: sp.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(agent.name, style: t.typography.cardTitle),
                    Text(
                      _modelDisplayLabel(agent),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: t.typography.mono.copyWith(
                        fontSize: t.typography.sp(12.0, max: 16.6),
                        color: t.colors.contentSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(width: sp.xs),
              OxBadge(
                label: active ? '当前' : '切换',
                tone: active ? OxBadgeTone.accent : OxBadgeTone.neutral,
              ),
            ],
          ),
          SizedBox(height: sp.sm),
          Divider(height: 1, color: t.colors.borderSubtle),
          SizedBox(height: sp.xs),
          Wrap(
            spacing: sp.xs,
            runSpacing: sp.xs,
            children: [
              if (widget.providers case final providers?)
                OxButton(
                  label: '个人空间',
                  tone: OxButtonTone.secondary,
                  size: OxButtonSize.compact,
                  onPressed: () => showOxAgentToday(
                    context,
                    providers: providers,
                    agentId: agent.id,
                    workflows: widget.workflows,
                    openChat: widget.openWorkflowChat,
                    diarySharing: widget.diarySharing?.call(agent.id),
                  ),
                ),
              if (widget.providers case final providers?)
                OxButton(
                  label: '切句规则',
                  tone: OxButtonTone.secondary,
                  size: OxButtonSize.compact,
                  onPressed: () => Navigator.of(context).push(
                    OxPageRoute<void>(
                      builder: (_) =>
                          WaifuRulesPage(providers: providers, agent: agent),
                    ),
                  ),
                ),
              OxButton(
                label: '配置',
                tone: OxButtonTone.ghost,
                size: OxButtonSize.compact,
                onPressed: () => _openAgentOptions(agent),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildStatsTab(OxThemeTokens t) {
    final sp = t.spacing;
    final current = _current;
    final stats = current == null
        ? const OxAgentStats()
        : _statsFor(current.id);
    final buckets = current == null
        ? List<int>.filled(8, 0)
        : _realHourlyBuckets(current.id);
    final maxBucket = buckets.fold<int>(0, (m, v) => v > m ? v : m);
    const hourLabels = <String>['00', '03', '06', '09', '12', '15', '18', '21'];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: OxCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('会话数', style: t.typography.label),
                    SizedBox(height: sp.xs),
                    Text('${stats.sessionCount}', style: t.typography.display),
                  ],
                ),
              ),
            ),
            SizedBox(width: sp.sm),
            Expanded(
              child: OxCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('消息数', style: t.typography.label),
                    SizedBox(height: sp.xs),
                    Text('${stats.messageCount}', style: t.typography.display),
                  ],
                ),
              ),
            ),
            SizedBox(width: sp.sm),
            Expanded(
              child: OxCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('工具调用', style: t.typography.label),
                    SizedBox(height: sp.xs),
                    Text('${stats.toolCallCount}', style: t.typography.display),
                  ],
                ),
              ),
            ),
          ],
        ),
        SizedBox(height: sp.md),
        OxCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('近期活跃时段分布', style: t.typography.sectionTitle),
              SizedBox(height: sp.md),
              if (maxBucket == 0)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  child: Center(
                    child: Text('暂无对话记录', style: t.typography.bodyMuted),
                  ),
                )
              else
                SizedBox(
                  height: 96,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: List<Widget>.generate(buckets.length, (i) {
                      final ratio = buckets[i] / maxBucket;
                      final barHeight = buckets[i] == 0
                          ? 2.0
                          : (ratio * 70.0).clamp(4.0, 70.0);
                      return Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 3),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              Container(
                                height: barHeight,
                                decoration: BoxDecoration(
                                  color: buckets[i] == 0
                                      ? t.colors.borderSubtle
                                      : (ratio >= 0.7
                                            ? t.colors.brandPrimary
                                            : t.colors.accentSoft),
                                  borderRadius: t.radius.chipBorderRadius,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                hourLabels[i],
                                style: t.typography.topBarSubtitle,
                              ),
                            ],
                          ),
                        ),
                      );
                    }),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
