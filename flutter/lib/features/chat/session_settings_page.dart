import 'package:orionekox/features/tools/agent_auto_approval.dart';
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

  static const List<({String id, String group, String label, String desc})>
      _permissionCatalog = <({
        String id,
        String group,
        String label,
        String desc,
      })>[
    (
      id: 'fs_read',
      group: '文件与工作区',
      label: '读取工作区文件',
      desc: '允许查看工作区目录与文本内容',
    ),
    (
      id: 'fs_write_workspace',
      group: '文件与工作区',
      label: '写入工作区文件',
      desc: '允许在当前工作区创建或修改文件',
    ),
    (
      id: 'fs_write_all',
      group: '文件与工作区',
      label: '全盘文件写入',
      desc: '允许修改工作区之外的授权路径',
    ),
    (
      id: 'memory_write',
      group: '记忆与应用',
      label: '读写长期记忆（L0–L3）',
      desc: '允许 Agent 写入或更新长期记忆与偏好',
    ),
    (
      id: 'apps_control',
      group: '记忆与应用',
      label: '操控桌面应用',
      desc: '允许读写日历、待办、倒数日与便笺',
    ),
    (
      id: 'net_access',
      group: '网络与终端',
      label: '联网请求',
      desc: '允许发起外部网络检索与接口请求',
    ),
    (
      id: 'exec_cmd',
      group: '网络与终端',
      label: '执行本地终端命令',
      desc: '允许在本地终端运行 Shell 命令',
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
    final selected = <String>{
      ...(editing?.allowedPermissions ?? const <String>['fs_read', 'memory_write']),
    };
    await OxSheet.show<void>(
      context,
      title: editing == null ? '自定义权限方案' : '编辑权限方案',
      child: OxModalControllers(
        create: () => <TextEditingController>[
          TextEditingController(text: editing?.name ?? ''),
        ],
        builder: (sheetCtx, ctrls) {
          final nameCtrl = ctrls.first;
          final t = OxThemeScope.of(sheetCtx);
          final sp = t.spacing;
          return StatefulBuilder(
            builder: (innerCtx, setLocal) {
              final groups = <String, List<({String id, String group, String label, String desc})>>{};
              for (final item in _permissionCatalog) {
                groups.putIfAbsent(item.group, () => []).add(item);
              }
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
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
                              subtitle: entry.value[i].desc,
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
                  SizedBox(height: sp.sm),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      if (editing != null) ...[
                        OxButton(
                          label: '删除',
                          tone: OxButtonTone.danger,
                          size: OxButtonSize.compact,
                          onPressed: () {
                            pv.deleteCustomPermissionProfile(editing.id);
                            Navigator.of(sheetCtx).pop();
                            if (mounted) setState(() {});
                          },
                        ),
                        const Spacer(),
                      ],
                      OxButton(
                        label: '取消',
                        tone: OxButtonTone.secondary,
                        size: OxButtonSize.compact,
                        onPressed: () => Navigator.of(sheetCtx).pop(),
                      ),
                      const SizedBox(width: 8),
                      OxButton(
                        label: '保存并启用',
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
                          pv.upsertCustomPermissionProfile(
                            OxCustomPermissionProfile(
                              id: editing?.id ??
                                  'perm_${DateTime.now().millisecondsSinceEpoch}',
                              name: name,
                              allowedPermissions: selected.toList(),
                            ),
                          );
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

  String _modeDesc(OxToolPermissionMode mode, OxAppProviders pv) {
    switch (mode) {
      case OxToolPermissionMode.readOnly:
        return '仅允许读取文件与检索，禁止写入与命令执行';
      case OxToolPermissionMode.workspaceFull:
        return '工作区内允许读写与记忆更新，外部路径与终端受限';
      case OxToolPermissionMode.full:
        return '允许文件读写、联网与本地终端命令完整执行';
      case OxToolPermissionMode.custom:
        final active = pv.customPermissionProfiles
            .where((p) => p.id == pv.activeCustomPermissionProfileId)
            .firstOrNull;
        return active == null
            ? '按需勾选具体权限并自定义命名保存'
            : '当前方案「${active.name}」· 已授权 ${active.allowedPermissions.length} 项权限';
    }
  }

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
        if (!terminal && pv != null) ...[
          SizedBox(height: sp.md),
          OxCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('工具权限', style: t.typography.sectionTitle),
                SizedBox(height: sp.xs),
                Text(
                  _modeDesc(pv.toolPermissionMode, pv),
                  style: t.typography.bodyMuted,
                ),
                SizedBox(height: sp.sm),
                OxChoiceChipGroup<OxToolPermissionMode>(
                  scrollable: false,
                  compact: true,
                  items: const <OxSegmentItem<OxToolPermissionMode>>[
                    OxSegmentItem(
                      value: OxToolPermissionMode.readOnly,
                      label: '只读',
                    ),
                    OxSegmentItem(
                      value: OxToolPermissionMode.workspaceFull,
                      label: '工作区内完全',
                    ),
                    OxSegmentItem(
                      value: OxToolPermissionMode.full,
                      label: '完全',
                    ),
                    OxSegmentItem(
                      value: OxToolPermissionMode.custom,
                      label: '自定义',
                    ),
                  ],
                  selectedValue: pv.toolPermissionMode,
                  onChanged: (mode) {
                    if (mode == OxToolPermissionMode.custom) {
                      if (pv.customPermissionProfiles.isEmpty) {
                        _openCustomPermissionSheet(pv);
                      } else {
                        pv.setToolPermissionMode(
                          OxToolPermissionMode.custom,
                          customProfileId: pv.activeCustomPermissionProfileId
                                  .isNotEmpty
                              ? pv.activeCustomPermissionProfileId
                              : pv.customPermissionProfiles.first.id,
                        );
                        setState(() {});
                      }
                    } else {
                      pv.setToolPermissionMode(mode, agentId: _agentId);
                      setState(() {});
                    }
                  },
                ),
                AgentAutoApproval(pv, _agentId),
                if (pv.toolPermissionMode == OxToolPermissionMode.custom ||
                    pv.customPermissionProfiles.isNotEmpty) ...[
                  SizedBox(height: sp.sm),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      for (final prof in pv.customPermissionProfiles)
                        OxButton(
                          label: prof.name,
                          tone: (pv.toolPermissionMode ==
                                      OxToolPermissionMode.custom &&
                                  pv.activeCustomPermissionProfileId == prof.id)
                              ? OxButtonTone.tintedCapsule
                              : OxButtonTone.secondary,
                          size: OxButtonSize.compact,
                          onPressed: () =>
                              _openCustomPermissionSheet(pv, editing: prof),
                        ),
                      OxButton(
                        label: '新建自定义权限',
                        icon: Icons.add_rounded,
                        tone: OxButtonTone.ghost,
                        size: OxButtonSize.compact,
                        onPressed: () => _openCustomPermissionSheet(pv),
                      ),
                    ],
                  ),
                ],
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
