import 'package:orionekox/features/chat/chat_export_sheet.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/memory/ox_harness_memory.dart';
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
    final pv = widget.providers;
    _titleCtrl = TextEditingController(text: rt?.activeSession.title ?? '新会话');
    if (rt != null) {
      _sessionId = rt.activeSessionId;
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
    final providerModels = _resolveAvailableModels();
    final modelChoices = <String>['', ...providerModels];
    final keepRecent = pv?.compactKeepRecent ?? 6;
    final memorySession = rt?.sessions
        .where((session) => session.id == _sessionId)
        .firstOrNull;
    final terminal = memorySession?.usesDesktopSettings == true;
    final memoryAgent = memorySession == null
        ? null
        : pv?.resolveAgent(memorySession.agentId);
    final canShareMemory = pv != null &&
        memoryAgent != null &&
        memoryAgent.id == memorySession?.agentId &&
        pv.agentUsesHarness(memoryAgent) &&
        pv.resolveHarnessConfig(memoryAgent).isConfigured;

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
                      FocusScope.of(context).unfocus();
                      if (_sessionId != null) rt?.renameSession(_sessionId!, trimmed);
                      OxToast.show(context, '已保存会话名称');
                    },
                  ),
                ],
              ),
            ],
          ),
        ),
        SizedBox(height: sp.md),
        if (terminal) _desktopSettings(memorySession!),
        if (!terminal)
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
                      pv.setToolPermissionMode(mode);
                      setState(() {});
                    }
                  },
                ),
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
                if (!terminal) SizedBox(height: sp.xs),
                if (!terminal) Text(
                  '一键导出或保留最近 $keepRecent 条压缩上下文',
                  style: t.typography.bodyMuted,
                ),
                if (!terminal && pv != null) ...[
                  SizedBox(height: sp.sm),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '压缩保留原文条数',
                          style: t.typography.body,
                        ),
                      ),
                      OxSpringStepper(
                        value: keepRecent,
                        min: 2,
                        max: 30,
                        step: 1,
                        formatValue: (v) => '$v 条',
                        surfaceColor: c.surfaceSubtle,
                        buttonColor: c.surface,
                        borderColor: c.borderDefault,
                        foregroundColor: c.contentPrimary,
                        accentColor: c.brandPrimary,
                        disabledColor: c.contentSecondary.withValues(alpha: 0.35),
                        valueStyle: t.typography.mono.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                        minValueWidth: 58,
                        semanticLabel: '压缩保留原文条数',
                        onValueTap: () async {
                          final edited = await OxDialog.promptInt(
                            context,
                            title: '压缩保留原文条数',
                            initialValue: keepRecent,
                            min: 2,
                            max: 30,
                            unit: '条',
                          );
                          if (edited != null && mounted) {
                            pv.updateCompactKeepRecent(edited);
                            setState(() {});
                          }
                        },
                        onChanged: (next) {
                          pv.updateCompactKeepRecent(next);
                          setState(() {});
                        },
                      ),
                    ],
                  ),
                ],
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
                    OxButton(
                      label: rt.isGeneratingLocalSummary ? '取消摘要生成' : '压缩上下文',
                      icon: Icons.compress_rounded,
                      tone: OxButtonTone.secondary,
                      size: OxButtonSize.compact,
                      onPressed: terminal ? () async {
                        final message = await rt.runHarnessCompact();
                        if (context.mounted) OxToast.show(context, message);
                      } : rt.isGeneratingLocalSummary ? rt.cancelLocalSummary : () async {
                        final revision = rt.sessionSelectionRevision;
                        final pending = rt.requestLocalSessionCompaction(
                          keepRecent: keepRecent,
                        );
                        setState(() {});
                        final res = await pending;
                        if (!context.mounted || rt.sessionSelectionRevision != revision) return;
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
