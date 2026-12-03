import 'package:orionekox/features/data_security/permissions_page.dart';
import 'package:flutter/services.dart' show TextEditingValue, TextRange;
import 'package:orionekox/features/chat/chat_export_sheet.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/services/harness/harness_types.dart' show oxHarnessLabel;
import 'package:orionekox/core/services/memory/ox_harness_memory.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/agent/waifu_rules_page.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/integrations/automation_rules_page.dart';
import 'package:orionekox/features/integrations/workflow_runtime.dart';
import 'package:ox_glass/ox_glass.dart';

/// 仅在当前设置路由内保留会话名称草稿。
final class OxSessionSettingsNameDraft {
  OxSessionSettingsNameDraft(this.sessionId);

  final String sessionId;
  TextEditingValue? _value;
}

class SessionSettingsPage extends StatefulWidget {
  const SessionSettingsPage({
    super.key,
    this.providers,
    this.runtime,
    this.onOpenProviders,
    this.nameDraft,
    this.workflows,
  });

  final OxAppProviders? providers;
  final OxChatRuntimeController? runtime;
  final VoidCallback? onOpenProviders;
  final OxSessionSettingsNameDraft? nameDraft;
  final OxWorkflowRuntime? workflows;

  @override
  State<SessionSettingsPage> createState() => _SessionSettingsPageState();
}

class _SessionSettingsPageState extends State<SessionSettingsPage> {
  late final TextEditingController _titleCtrl;
  String _agentId = 'ox';
  String? _sessionId;

  static const List<({String id, String group, String label})>
      _permissionCatalog = <({
        String id,
        String group,
        String label,
      })>[
    (
      id: 'fs_read',
      group: '文件与工作区',
      label: '读取工作区文件',
    ),
    (
      id: 'fs_write_workspace',
      group: '文件与工作区',
      label: '写入工作区文件',
    ),
    (
      id: 'memory_write',
      group: '记忆与应用',
      label: '更新长期记忆',
    ),
    (
      id: 'agent_contact',
      group: '记忆与应用',
      label: '安排主动联系',
    ),
    (
      id: 'apps_control',
      group: '记忆与应用',
      label: '管理桌面卡片',
    ),
    (
      id: 'net_access',
      group: '网络与终端',
      label: '联网请求',
    ),
    (
      id: 'exec_cmd',
      group: '网络与终端',
      label: '执行本地终端命令',
    ),
  ];

  @override
  void initState() {
    super.initState();
    final rt = widget.runtime;
    _sessionId = widget.nameDraft?.sessionId ?? rt?.activeSessionId;
    final session = rt?.sessions.where((row) => row.id == _sessionId).firstOrNull;
    _agentId = session?.agentId ?? widget.providers?.currentAgentId ?? 'ox';
    _titleCtrl = TextEditingController.fromValue(
      (session == null ? null : widget.nameDraft?._value) ??
          TextEditingValue(text: session?.title ?? '新会话'),
    );
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    super.dispose();
  }

  void _openInferenceSettings(OxChatSessionMeta session) {
    if (widget.nameDraft case final draft?) {
      final value = _titleCtrl.value;
      draft._value = value.text == session.title
          ? null
          : value.copyWith(composing: TextRange.empty);
    }
    widget.onOpenProviders?.call();
  }

  void _saveTitle(OxChatRuntimeController runtime, OxChatSessionMeta session) {
    final title = _titleCtrl.text.trim();
    if (title.isEmpty || !runtime.sessions.contains(session)) return;
    FocusScope.of(context).unfocus();
    runtime.renameSession(session.id, title);
    if (_titleCtrl.text != session.title) _titleCtrl.text = session.title;
    widget.nameDraft?._value = null;
    OxToast.show(context, '已保存会话名称');
  }

  void _applyModelOverride(
    OxChatRuntimeController runtime,
    OxChatSessionMeta session, {
    OxProviderConfig? provider,
    String model = '',
  }) {
    final error = session.agentId == _agentId
        ? runtime.setSessionApiModel(
            session,
            providerId: provider?.id ?? '',
            model: model,
          )
        : '会话的 Agent 已更改，请重新打开会话设置。';
    OxToast.show(
      context,
      error ?? (provider == null
          ? '已恢复跟随默认模型'
          : '此会话已切换为 ${provider.name} · $model'),
      tone: error == null ? OxToastTone.info : OxToastTone.error,
    );
  }

  Widget _buildSessionModels(
    OxThemeTokens theme,
    OxAppProviders providers,
    OxChatRuntimeController runtime,
    OxChatSessionMeta session,
  ) => ListenableBuilder(
    listenable: Listenable.merge([providers, runtime.layoutChanges]),
    builder: (context, _) {
      final current = runtime.apiProviderOf(session);
      final model = runtime.effectiveModelOf(session);
      final options = {
        for (final provider in providers.providers)
          if (provider.isConfigured &&
              (provider.id != 'ollama_local' ||
                  provider.id == providers.activeProviderId ||
                  provider.id == current?.id))
            provider: runtime.sessionModelsOf(session, provider),
      }..removeWhere((_, models) => models.isEmpty);
      final spacing = theme.spacing;
      return OxCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: Text('会话模型', style: theme.typography.sectionTitle)),
                if (widget.onOpenProviders != null)
                  OxButton(
                    label: '推理参数',
                    tone: OxButtonTone.ghost,
                    size: OxButtonSize.compact,
                    onPressed: () => _openInferenceSettings(session),
                  ),
              ],
            ),
            SizedBox(height: spacing.sm),
            if (runtime.sessionApiModelNeedsSelection(session))
              Text('此会话所选服务商或模型不可用，请重新选择。', style: theme.typography.bodyMuted)
            else if (current?.isConfigured == true && model.isNotEmpty)
              Text('${current!.name} · $model', style: theme.typography.bodyMuted),
            OxChoiceChipGroup<String>(
              compact: true,
              items: const [OxSegmentItem(value: '', label: '跟随默认')],
              selectedValue: session.modelOverride,
              onChanged: (_) => _applyModelOverride(runtime, session),
            ),
            for (final MapEntry(:key, :value) in options.entries) ...[
              SizedBox(height: spacing.sm),
              Text(key.name, style: theme.typography.label),
              OxChoiceChipGroup<String>(
                key: ValueKey('session-model-${key.id}'),
                compact: true,
                items: [for (final name in value) OxSegmentItem(value: name, label: name)],
                selectedValue: key.id == current?.id ? session.modelOverride : '',
                onChanged: (name) => _applyModelOverride(
                  runtime,
                  session,
                  provider: key,
                  model: name,
                ),
              ),
            ],
          ],
        ),
      );
    },
  );

  Future<void> _openCustomPermissionSheet(
    OxAppProviders pv, {
    OxCustomPermissionProfile? editing,
  }) async {
    Set<String> choices(List<String> keys) => {
      for (final key in keys)
        if (key == 'fs_write_all') 'fs_write_workspace'
        else if (_permissionCatalog.any((item) => item.id == key)) key,
    };
    final selected = choices(editing?.allowedPermissions ?? const ['fs_read', 'memory_write']);
    await OxSheet.show<void>(
      context,
      title: '此会话的自定义权限',
      bodyHandlesScroll: true,
      child: OxModalControllers(
        create: () => <TextEditingController>[
          TextEditingController(text: editing?.name ?? '自定义权限'),
        ],
        builder: (sheetCtx, ctrls) {
          final nameCtrl = ctrls.first;
          final t = OxThemeScope.of(sheetCtx);
          final sp = t.spacing;
          return StatefulBuilder(
            builder: (innerCtx, setLocal) {
              final groups = <String, List<({String id, String group, String label})>>{};
              for (final item in _permissionCatalog) {
                groups.putIfAbsent(item.group, () => []).add(item);
              }
              final options = Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (pv.customPermissionProfiles.isNotEmpty) ...[
                    Wrap(spacing: 8, runSpacing: 6, children: [
                      for (final saved in pv.customPermissionProfiles)
                        OxButton(
                          label: saved.name,
                          tone: OxButtonTone.secondary,
                          size: OxButtonSize.compact,
                          onPressed: () => setLocal(() {
                            nameCtrl.text = saved.name;
                            selected..clear()..addAll(choices(saved.allowedPermissions));
                          }),
                        ),
                    ]),
                    SizedBox(height: sp.sm),
                  ],
                  OxTextField(
                    label: '方案名称',
                    hint: '输入自定义权限名称（如：研发审校）',
                    controller: nameCtrl,
                  ),
                  SizedBox(height: sp.md),
                  for (final entry in groups.entries) ...[
                    Text(
                      entry.key,
                      style: t.typography.label.copyWith(
                        color: t.colors.contentSecondary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 6),
                    OxCard(
                      padding: EdgeInsets.zero,
                      child: Column(
                        children: [
                          for (var i = 0; i < entry.value.length; i++)
                            OxListTile(
                              title: entry.value[i].label,
                              showDivider: i < entry.value.length - 1,
                              trailing: OxSwitch(
                                value: selected.contains(entry.value[i].id),
                                semanticLabel: entry.value[i].label,
                                onChanged: (on) {
                                  setLocal(() {
                                    if (on) {
                                      selected.add(entry.value[i].id);
                                    } else {
                                      selected.remove(entry.value[i].id);
                                    }
                                  });
                                },
                              ),
                            ),
                        ],
                      ),
                    ),
                    SizedBox(height: sp.sm),
                  ],
                ],
              );
              return Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(child: SingleChildScrollView(child: options)),
                  SizedBox(height: sp.sm),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      OxButton(
                        label: '取消',
                        tone: OxButtonTone.secondary,
                        size: OxButtonSize.compact,
                        onPressed: () => Navigator.of(sheetCtx).pop(),
                      ),
                      const SizedBox(width: 8),
                      OxButton(
                        label: '应用到此会话',
                        tone: OxButtonTone.primary,
                        size: OxButtonSize.compact,
                        onPressed: () {
                          final name = nameCtrl.text.trim();
                          if (name.isEmpty) {
                            OxToast.show(
                              sheetCtx,
                              '请先为自定义权限命名',
                              tone: OxToastTone.warning,
                            );
                            return;
                          }
                          final saved = _saveToolMode(pv, OxToolPermissionMode.custom,
                            profile: OxCustomPermissionProfile(
                              id: editing?.id ??
                                  'perm_${DateTime.now().millisecondsSinceEpoch}',
                              name: name,
                              allowedPermissions: selected.toList(),
                            ),
                          );
                          if (!saved) return;
                          Navigator.of(sheetCtx).pop();
                          if (mounted) {
                            setState(() {});
                            OxToast.show(
                              context,
                              '已启用自定义权限「$name」',
                              tone: OxToastTone.success,
                            );
                          }
                        },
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

  void _exportConversation() {
    final runtime = widget.runtime;
    if (runtime != null) {
      OxChatExportSheet.show(context, runtime.captureTranscript());
    }
  }

  bool _saveToolMode(OxAppProviders providers, OxToolPermissionMode? mode,
      {OxCustomPermissionProfile? profile, bool automatic = true}) {
    final target = widget.runtime?.sessions
        .where((row) => row.id == _sessionId).firstOrNull;
    if (!mounted || target == null || target.agentId != _agentId) return false;
    final saved = providers.setSessionToolMode(target.id, _agentId, mode,
        profile: profile, automatic: automatic);
    if (!saved) OxToast.show(context, '未能保存此会话的权限，请重试。');
    return saved;
  }

  Widget _toolAccess(OxAppProviders pv, OxChatSessionMeta session) => ListenableBuilder(
    listenable: pv,
    builder: (context, _) {
      final t = OxThemeScope.of(context);
      final agent = pv.activeAgentById(_agentId);
      if (agent == null || pv.agentUsesHarness(agent)) return const SizedBox.shrink();
      final scoped = pv.sessionToolMode(session.id);
      final mode = scoped ?? pv.toolPermissionMode;
      final custom = pv.sessionToolProfile(session.id);
      const labels = {
        OxToolPermissionMode.readOnly: '只读',
        OxToolPermissionMode.workspaceFull: '工作区内完全',
        OxToolPermissionMode.full: '完全',
        OxToolPermissionMode.custom: '自定义',
      };
      final auto = pv.automaticToolsFor(agent.id, sessionId: session.id);
      return OxCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('此会话的工具权限', style: t.typography.sectionTitle),
            SizedBox(height: t.spacing.sm),
            OxChoiceChipGroup<String>(
              scrollable: false,
              compact: true,
              selectedValue: scoped?.name ?? 'default',
              items: [
                OxSegmentItem(value: 'default', label: '跟随全局 · ${labels[pv.toolPermissionMode]}'),
                for (final row in labels.entries)
                  OxSegmentItem(value: row.key.name, label: row.value),
              ],
              onChanged: (value) {
                if (value == OxToolPermissionMode.custom.name) {
                  _openCustomPermissionSheet(pv, editing: custom);
                } else {
                  _saveToolMode(pv, value == 'default' ? null :
                      OxToolPermissionMode.values.byName(value));
                }
              },
            ),
            if (mode == OxToolPermissionMode.full)
              OxListTile(
                title: '自动批准已启用的工具',
                subtitle: agent.name,
                trailing: OxSwitch(
                  semanticLabel: '此会话自动批准已启用的工具',
                  value: auto,
                  onChanged: (value) => _saveToolMode(pv, mode, automatic: value),
                ),
                showDivider: false,
                horizontalPadding: 0,
              ),
            if (custom != null)
              OxListTile(
                title: custom.name,
                subtitle: '${custom.allowedPermissions.length} 项权限',
                horizontalPadding: 0,
                showDivider: false,
                onTap: () => _openCustomPermissionSheet(pv, editing: custom),
                trailing: const Icon(Icons.edit_outlined),
              ),
            if (pv.toolBlocksFor(session.id) case final blocked when blocked.isNotEmpty)
              OxListTile(
                title: '全局权限',
                subtitle: '${blocked.join('、')}已关闭',
                subtitleMaxLines: null,
                showChevron: true,
                horizontalPadding: 0,
                showDivider: false,
                onTap: () => Navigator.of(context).push(
                  OxPageRoute<void>(builder: (_) => PermissionsPage(providers: pv)),
                ),
              ),
          ],
        ),
      );
    },
  );

  Widget _desktopSettings(OxChatSessionMeta session) {
    final theme = OxThemeScope.of(context);
    return OxCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('电脑会话', style: theme.typography.sectionTitle),
          SizedBox(height: theme.spacing.sm),
          Text(session.desktopModel.isEmpty ? 'CLI 默认模型' : session.desktopModel,
              style: theme.typography.body),
          if (session.desktopDirectory.isNotEmpty)
            SelectableText(session.desktopDirectory, style: theme.typography.mono),
          SizedBox(height: theme.spacing.sm),
          Text('工具权限沿用电脑会话', style: theme.typography.bodyMuted),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final sp = t.spacing;
    final pv = widget.providers;
    final rt = widget.runtime;
    final memorySession = rt?.sessions
        .where((session) => session.id == _sessionId)
        .firstOrNull;
    final terminal = memorySession?.usesDesktopSettings == true;
    final route = memorySession?.desktopProjectRoute;
    final harness = memorySession == null ? null : rt?.harnessConfigForSession(memorySession);
    final canShareMemory = harness?.isConfigured == true;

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
                    onPressed: rt == null || memorySession == null
                        ? null
                        : () => _saveTitle(rt, memorySession),
                  ),
                ],
              ),
            ],
          ),
        ),
        SizedBox(height: sp.md),
        if (!terminal && pv != null && pv.activeAgentById(_agentId) != null) ...[
          OxCard(
            padding: EdgeInsets.zero,
            child: Column(children: [
              OxListTile(
                title: '切句',
                showChevron: true,
                showDivider: widget.workflows != null,
                onTap: () {
                  final agent = pv.activeAgentById(_agentId);
                  if (agent == null) return;
                  Navigator.of(context).push(
                    OxPageRoute<void>(
                      builder: (_) => WaifuRulesPage(providers: pv, agent: agent),
                    ),
                  );
                },
              ),
              if (widget.workflows case final runtime?)
                OxContactTile(runtime: runtime, agentId: _agentId),
            ]),
          ),
          SizedBox(height: sp.md),
        ],
        if (terminal) _desktopSettings(memorySession!),
        if (route != null)
          OxCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('项目路由 · ${route.name}', style: t.typography.sectionTitle),
                SizedBox(height: sp.sm),
                Text(
                  '${oxHarnessLabel(route.backend)} · ${route.model.isEmpty ? 'CLI 默认模型' : route.model}',
                  style: t.typography.body,
                ),
                SizedBox(height: sp.xs),
                Text(
                  'Provider 配置 · ${route.profile == 'official' ? 'CLI 默认' : route.profile}',
                  style: t.typography.bodyMuted,
                ),
                if (harness?.cwd case final String directory) ...[
                  SizedBox(height: sp.xs),
                  SelectableText(directory, style: t.typography.mono),
                ],
              ],
            ),
          ),
        if (!terminal && route == null && harness == null &&
            pv != null && rt != null && memorySession != null)
          _buildSessionModels(t, pv, rt, memorySession),
        if (!terminal) SizedBox(height: sp.md),
        if (!terminal)
        OxCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('记忆范围', style: t.typography.sectionTitle),
              SizedBox(height: sp.xs),
              Text(
                canShareMemory
                    ? '允许将相关本地记忆发送给本会话的 Harness。'
                    : '配置本会话的 Harness 后可授权发送记忆。',
                style: t.typography.bodyMuted,
              ),
              if (canShareMemory && rt != null && memorySession != null) ...[
                SizedBox(height: sp.sm),
                OxGlassSegmentedTrack<OxHarnessMemoryScope>(
                  options: [
                    for (final scope in OxHarnessMemoryScope.values)
                      OxGlassSegmentOption(value: scope, label: scope.label),
                  ],
                  selectedValue: rt.effectiveMemoryScope(memorySession),
                  trackTint: c.surfaceSubtle,
                  trackFallbackColor: c.surfaceSubtle,
                  trackBorderColor: c.borderDefault,
                  activePillColor: c.surfaceElevated,
                  activePillBorderColor: c.borderDefault,
                  activeTextColor: c.contentPrimary,
                  inactiveTextColor: c.contentSecondary,
                  blurTier: t.id == 'obsidian_glass'
                      ? OxGlassBlurTier.staticBlur
                      : OxGlassBlurTier.none,
                  reduceMotion: OxMotionScope.of(context).isReduced,
                  onChanged: (scope) {
                    if (rt.updateSessionMemoryScope(memorySession.id, scope)) {
                      setState(() {});
                    } else {
                      OxToast.show(context, '保存记忆范围失败，请重试。');
                    }
                  },
                ),
              ],
            ],
          ),
        ),
        if (!terminal && pv != null && memorySession != null) ...[
          SizedBox(height: sp.md),
          _toolAccess(pv, memorySession),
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
                SizedBox(height: sp.sm),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OxButton(
                      label: '导出会话',
                      icon: Icons.ios_share_rounded,
                      tone: OxButtonTone.secondary,
                      size: OxButtonSize.compact,
                      onPressed: rt.messages.isEmpty ? null : _exportConversation,
                    ),
                    if (rt.canRunHarnessCompact)
                      OxButton(
                        label: rt.isGeneratingLocalSummary ? '取消摘要生成' : '压缩上下文',
                        icon: Icons.compress_rounded,
                        tone: OxButtonTone.secondary,
                        size: OxButtonSize.compact,
                        onPressed: terminal || rt.activeAgentUsesHarness
                            ? () async {
                                final message = await rt.runHarnessCompact();
                                if (context.mounted) {
                                  OxToast.show(context, message);
                                }
                              }
                            : rt.isGeneratingLocalSummary
                            ? rt.cancelLocalSummary
                            : () async {
                                final revision = rt.sessionSelectionRevision;
                                final pending = rt
                                    .requestLocalSessionCompaction();
                                setState(() {});
                                final res = await pending;
                                if (!context.mounted ||
                                    rt.sessionSelectionRevision != revision) {
                                  return;
                                }
                                OxToast.show(context, res.message);
                                setState(() {});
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
