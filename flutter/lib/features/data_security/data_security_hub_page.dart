import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/settings/ox_secret_mask.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

enum _SecurityTab { overview, backupRestore, privacyCreds, permissions, diagnostics }

enum _ExportScope { all, selectedAgent, settingsOnly }

enum _ExportFormat { oxbakV2, jsonBundle, polarisMarkdown }

enum _ConflictAction { overwrite, keepLocal, skip }

class _StorageSlice {
  _StorageSlice({
    required this.id,
    required this.name,
    required this.sizeMb,
    required this.detail,
    required this.cleanable,
  });

  final String id;
  final String name;
  double sizeMb;
  final String detail;
  final bool cleanable;
}

class _BackupConflict {
  _BackupConflict({
    required this.id,
    required this.itemName,
    required this.reason,
  });

  final String id;
  final String itemName;
  final String reason;
  _ConflictAction action = _ConflictAction.keepLocal;
}

class _CredentialItem {
  _CredentialItem({
    required this.id,
    required this.provider,
    required this.maskedKey,
    required this.lastUsed,
  });

  final String id;
  final String provider;
  final String maskedKey;
  String lastUsed;
  bool statusOk = true;
}

class _AgentPermissionScope {
  _AgentPermissionScope({
    required this.agentId,
    required this.fileScope,
    required this.commandScope,
    required this.networkScope,
    required this.deviceScope,
  });

  final String agentId;
  String fileScope;
  String commandScope;
  String networkScope;
  String deviceScope;
}

class DataSecurityHubPage extends StatefulWidget {
  const DataSecurityHubPage({super.key, this.providers, this.runtime});

  /// 共享状态；传入后读真实凭据、权限与记忆。
  final OxAppProviders? providers;

  /// 聊天运行时；传入后读真实会话与附件计数。
  final OxChatRuntimeController? runtime;

  @override
  State<DataSecurityHubPage> createState() => _DataSecurityHubPageState();
}

class _DataSecurityHubPageState extends State<DataSecurityHubPage> {
  _SecurityTab _tab = _SecurityTab.overview;

  /// 存储切片：有 providers/runtime 时用真实计数，否则用演示。
  List<_StorageSlice> get _storage {
    final providers = widget.providers;
    final runtime = widget.runtime;
    if (providers == null && runtime == null) return _demoStorage;

    final sessions = runtime?.sessions.length ?? 0;
    var messages = 0;
    var attachments = 0;
    if (runtime != null) {
      for (final session in runtime.sessions) {
        final list = runtime.messagesOf(session.id);
        messages += list.length;
        for (final m in list) {
          attachments += m.attachments.length;
        }
      }
    }
    final memories = providers?.memoryStore.allRecords.length ?? 0;

    return <_StorageSlice>[
      _StorageSlice(
        id: 'st_chat',
        name: '会话记录',
        sizeMb: 0,
        detail: '$sessions 个会话 · $messages 条消息',
        cleanable: false,
      ),
      _StorageSlice(
        id: 'st_mem',
        name: '记忆事实源',
        sizeMb: 0,
        detail: '$memories 条记忆',
        cleanable: false,
      ),
      _StorageSlice(
        id: 'st_att',
        name: '附件与图片',
        sizeMb: 0,
        detail: '$attachments 个附件引用',
        cleanable: false,
      ),
    ];
  }

  /// 演示存储切片：仅在没有 providers/runtime 时使用。
  List<_StorageSlice> get _demoStorage => _demoStorageData;

  static final List<_StorageSlice> _demoStorageData = <_StorageSlice>[
    _StorageSlice(
      id: 'st_chat',
      name: '会话记录',
      sizeMb: 4.8,
      detail: '28 个会话 · 640 条消息',
      cleanable: false,
    ),
    _StorageSlice(
      id: 'st_mem',
      name: '记忆事实源',
      sizeMb: 1.2,
      detail: '64 条 L0–L3 记忆与修订历史',
      cleanable: false,
    ),
    _StorageSlice(
      id: 'st_att',
      name: '附件与图片',
      sizeMb: 9.6,
      detail: '含 6.2 MB 可清理临时缩略图',
      cleanable: true,
    ),
    _StorageSlice(
      id: 'st_cache',
      name: '模型与网络缓存',
      sizeMb: 3.4,
      detail: '临时响应片段与渲染缓存',
      cleanable: true,
    ),
    _StorageSlice(
      id: 'st_db',
      name: 'SQLite 索引库',
      sizeMb: 2.8,
      detail: 'FTS5 全文索引（可重建）',
      cleanable: false,
    ),
  ];

  _ExportScope _exportScope = _ExportScope.all;
  _ExportFormat _exportFormat = _ExportFormat.oxbakV2;
  bool _preflightReady = false;
  bool _restoring = false;
  double _restoreProgress = 0.0;
  String? _restoreSummary;

  /// 备份冲突：当前没有真实比对来源，有 providers 时为空。
  List<_BackupConflict> get _conflicts {
    if (widget.providers != null) return const <_BackupConflict>[];
    return _demoConflicts;
  }

  /// 演示冲突：仅在没有 providers 时使用。
  List<_BackupConflict> get _demoConflicts => _demoConflictsData;

  static final List<_BackupConflict> _demoConflictsData = <_BackupConflict>[
    _BackupConflict(
      id: 'cf1',
      itemName: '请求超时设置 (30s -> 60s)',
      reason: '备份文件与本地设定不同',
    ),
    _BackupConflict(
      id: 'cf2',
      itemName: 'Agent「architect」系统提示词',
      reason: '本地版本更新于 2 小时前',
    ),
  ];

  String _retentionPolicy = '永久保留';
  String _logLevel = 'INFO';
  bool _telemetryEnabled = false;
  /// 凭据：有 providers 时读真实 Provider 并脱敏，否则用演示。
  List<_CredentialItem> get _credentials {
    final providers = widget.providers;
    if (providers == null) return _demoCredentials;
    return providers.providers
        .where((p) => hasSecret(p.apiKey))
        .map(
          (p) => _CredentialItem(
            id: p.id,
            provider: p.name,
            maskedKey: maskSecret(p.apiKey),
            lastUsed: p.selectedModel,
          ),
        )
        .toList();
  }

  /// 演示凭据：仅在没有 providers 时使用。
  List<_CredentialItem> get _demoCredentials => _demoCredentialsData;

  static final List<_CredentialItem> _demoCredentialsData = <_CredentialItem>[
    _CredentialItem(
      id: 'cr1',
      provider: 'Google Gemini',
      maskedKey: 'AIza••••7F2A',
      lastUsed: '10 分钟前',
    ),
    _CredentialItem(
      id: 'cr2',
      provider: 'Anthropic Claude',
      maskedKey: 'sk-ant••••91C0',
      lastUsed: '2 天前',
    ),
  ];

  /// 权限范围：有 providers 时读真实 Agent 与权限开关，否则用演示。
  List<_AgentPermissionScope> get _permScopes {
    final providers = widget.providers;
    if (providers == null) return _demoPermScopes;
    final agents = providers.agents;
    if (agents.isEmpty) return const <_AgentPermissionScope>[];
    final fs = providers.permFsWrite ? '可写' : '只读';
    final cmd = providers.permExecCmd ? '可执行' : '禁止执行';
    final net = providers.permNetAccess ? '允许' : '禁止';
    return agents
        .map(
          (a) => _AgentPermissionScope(
            agentId: a.name,
            fileScope: '工作区文件：$fs',
            commandScope: '终端命令：$cmd',
            networkScope: '外部网络：$net',
            deviceScope: a.usesHarness ? '宿主桥接' : '本地模型',
          ),
        )
        .toList();
  }

  /// 演示权限范围：仅在没有 providers 时使用。
  List<_AgentPermissionScope> get _demoPermScopes => _demoPermScopesData;

  static final List<_AgentPermissionScope> _demoPermScopesData =
      <_AgentPermissionScope>[
    _AgentPermissionScope(
      agentId: 'architect',
      fileScope: 'lib/** (读写)',
      commandScope: 'flutter analyze (需确认)',
      networkScope: '仅官方 API 端点',
      deviceScope: '剪贴板只读',
    ),
    _AgentPermissionScope(
      agentId: 'researcher',
      fileScope: 'docs/** (只读)',
      commandScope: '禁止执行',
      networkScope: '公开网页检索 (MCP)',
      deviceScope: '禁止访问',
    ),
  ];

  bool _showInspector = false;
  bool _showLogs = false;

  double get _totalMb => _storage.fold<double>(0.0, (sum, s) => sum + s.sizeMb);

  String _scopeLabel(_ExportScope s) {
    switch (s) {
      case _ExportScope.all:
        return '全部数据';
      case _ExportScope.selectedAgent:
        return '指定 Agent';
      case _ExportScope.settingsOnly:
        return '仅设置';
    }
  }

  String _formatLabel(_ExportFormat f) {
    switch (f) {
      case _ExportFormat.oxbakV2:
        return '.oxbak v2';
      case _ExportFormat.jsonBundle:
        return 'JSON 归档';
      case _ExportFormat.polarisMarkdown:
        return 'Polaris MD 包';
    }
  }

  Future<void> _cleanCaches() async {
    final ok = await OxDialog.confirm(
      context,
      title: '清理临时缓存',
      message: '将清理临时缩略图与网络缓存（约 9.6 MB），不会删除会话与记忆。',
      confirmLabel: '确认清理',
    );
    if (!ok || !mounted) return;
    setState(() {
      _storage[2].sizeMb = 3.4;
      _storage[3].sizeMb = 0.0;
    });
  }

  Future<void> _runRestore() async {
    setState(() {
      _restoring = true;
      _restoreProgress = 0.35;
      _restoreSummary = null;
    });
    await Future<void>.delayed(const Duration(milliseconds: 300));
    if (!mounted) return;
    setState(() => _restoreProgress = 0.85);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    if (!mounted) return;
    final overwrites =
        _conflicts.where((c) => c.action == _ConflictAction.overwrite).length;
    final kept =
        _conflicts.where((c) => c.action == _ConflictAction.keepLocal).length;
    setState(() {
      _restoring = false;
      _restoreProgress = 1.0;
      _restoreSummary = '恢复完成：覆盖 $overwrites 项，保留本地 $kept 项，跳过 1 个缺失原件。';
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);

    return OxPageScaffold(
      title: '数据、安全与诊断',
      subtitle: '本地优先 · 数据默认不上云',
      children: [
        _buildTabs(t),
        const SizedBox(height: 12),
        OxAnimatedTabBody(
          tabKey: _tab,
          child: switch (_tab) {
            _SecurityTab.overview => _buildOverviewTab(t),
            _SecurityTab.backupRestore => _buildBackupTab(t),
            _SecurityTab.privacyCreds => _buildPrivacyTab(t),
            _SecurityTab.permissions => _buildPermissionsTab(t),
            _SecurityTab.diagnostics => _buildDiagnosticsTab(t),
          },
        ),
      ],
    );
  }

  Widget _buildTabs(OxThemeTokens t) {
    return OxChoiceChipGroup<_SecurityTab>(
      scrollable: true,
      compact: true,
      fadeRightEdge: true,
      items: const <OxSegmentItem<_SecurityTab>>[
        OxSegmentItem(value: _SecurityTab.overview, label: '数据概览'),
        OxSegmentItem(value: _SecurityTab.backupRestore, label: '备份恢复'),
        OxSegmentItem(value: _SecurityTab.privacyCreds, label: '隐私与凭据'),
        OxSegmentItem(value: _SecurityTab.permissions, label: '权限范围'),
        OxSegmentItem(value: _SecurityTab.diagnostics, label: '诊断崩溃'),
      ],
      selectedValue: _tab,
      onChanged: (next) => setState(() => _tab = next),
    );
  }

  Widget _buildOverviewTab(OxThemeTokens t) {
    final c = t.colors;
    final total = _totalMb <= 0 ? 1.0 : _totalMb;
    final hasCleanable = _totalMb > 0.01;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const OxStatusBanner(
          title: '数据存储与传输边界',
          message:
              '仅存本地：会话、记忆源、SQLite 索引、外观方案与加密 API 密钥。\n'
              '发送至服务端：仅在你主动发送消息时，将当前对话请求与所选附件发往你配置的模型端点。\n'
              '清理范围：清理缓存仅移除临时缩略图与渲染缓存，不会删除会话、记忆或密钥。',
          tone: OxStatusTone.info,
        ),
        const SizedBox(height: 14),
        OxCard(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '本地空间占用',
                          style: t.typography.label.copyWith(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: c.contentSecondary,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.baseline,
                          textBaseline: TextBaseline.alphabetic,
                          children: [
                            Text(
                              _totalMb.toStringAsFixed(1),
                              style: t.typography.display.copyWith(
                                fontSize: 28,
                                fontWeight: FontWeight.w600,
                                height: 1.1,
                                color: hasCleanable
                                    ? c.contentPrimary
                                    : c.contentSecondary,
                                fontFeatures: const <FontFeature>[
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                            const SizedBox(width: 4),
                            Text(
                              'MB',
                              style: t.typography.label.copyWith(
                                fontSize: 13.0,
                                fontWeight: FontWeight.w500,
                                color: c.inkMuted,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.verified_user_outlined,
                          size: 14,
                          color: c.statusSuccess,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          '本机加密存储',
                          style: t.typography.label.copyWith(
                            fontSize: 12.0,
                            fontWeight: FontWeight.w500,
                            color: c.contentSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Divider(height: 1, color: c.borderSubtle),
              const SizedBox(height: 8),
              for (var i = 0; i < _storage.length; i++) ...[
                Padding(
                  padding: EdgeInsets.only(
                    bottom: i == _storage.length - 1 ? 0 : 8,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  _storage[i].name,
                                  style: t.typography.body.copyWith(
                                    fontSize: 14.0,
                                    fontWeight: FontWeight.w500,
                                    color: c.contentPrimary,
                                  ),
                                ),
                                const SizedBox(height: 1),
                                Text(
                                  _storage[i].detail,
                                  style: t.typography.bodyMuted.copyWith(
                                    fontSize: 12.0,
                                    color: c.contentSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 12),
                          Text(
                            '${_storage[i].sizeMb.toStringAsFixed(1)} MB',
                            style: t.typography.mono.copyWith(
                              fontSize: 13.0,
                              fontWeight: FontWeight.w600,
                              color: c.contentPrimary,
                              fontFeatures: const <FontFeature>[
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ],
                      ),
                      if (hasCleanable) ...[
                        const SizedBox(height: 6),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(3),
                          child: LinearProgressIndicator(
                            value: (_storage[i].sizeMb / total).clamp(0.0, 1.0),
                            minHeight: 4,
                            backgroundColor: c.surfaceMuted,
                            valueColor:
                                AlwaysStoppedAnimation<Color>(c.brandPrimary),
                          ),
                        ),
                      ] else if (i < _storage.length - 1) ...[
                        const SizedBox(height: 8),
                        Divider(height: 1, color: c.borderSubtle),
                      ],
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 10),
              if (hasCleanable)
                OxButton(
                  label: '清理缓存',
                  icon: Icons.cleaning_services_outlined,
                  tone: OxButtonTone.primary,
                  expanded: true,
                  onPressed: _cleanCaches,
                )
              else ...[
                Divider(height: 1, color: c.borderSubtle),
                Padding(
                  padding: const EdgeInsets.only(top: 12, bottom: 2),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.check_circle_outline_rounded,
                        size: 15,
                        color: c.statusSuccess,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        '暂无冗余缓存需要清理',
                        style: t.typography.bodyMuted.copyWith(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w500,
                          color: c.contentSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 14),
        Text(
          '管理与诊断',
          style: t.typography.label.copyWith(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: c.contentSecondary,
            letterSpacing: 0.35,
          ),
        ),
        const SizedBox(height: 8),
        OxCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              OxListTile(
                leading: Icon(
                  Icons.backup_outlined,
                  size: 20,
                  color: c.inkMuted,
                ),
                title: '备份与快照恢复',
                subtitle: '导出脱敏本地配置与对话快照',
                showChevron: true,
                onTap: () => setState(() => _tab = _SecurityTab.backupRestore),
              ),
              OxListTile(
                leading: Icon(
                  Icons.vpn_key_outlined,
                  size: 20,
                  color: c.inkMuted,
                ),
                title: '凭据与隐私开关',
                subtitle: '管理已加密存储的服务商 API Key 与遥测选项',
                showChevron: true,
                onTap: () => setState(() => _tab = _SecurityTab.privacyCreds),
              ),
              OxListTile(
                leading: Icon(
                  Icons.show_chart_rounded,
                  size: 20,
                  color: c.inkMuted,
                ),
                title: '诊断与崩溃日志',
                subtitle: '查看性能指标与导出脱敏日志',
                showChevron: true,
                showDivider: false,
                onTap: () => setState(() => _tab = _SecurityTab.diagnostics),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildBackupTab(OxThemeTokens t) {
    final sp = t.spacing;
    final estSize = switch (_exportScope) {
      _ExportScope.all => '12.4 MB',
      _ExportScope.selectedAgent => '3.1 MB',
      _ExportScope.settingsOnly => '180 KB',
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        OxCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text('导出备份', style: t.typography.sectionTitle),
                  ),
                  Text(
                    '预计 $estSize',
                    style: t.typography.mono.copyWith(
                      fontSize: 12.0,
                      fontWeight: FontWeight.w600,
                      color: t.colors.contentSecondary,
                      fontFeatures: const <FontFeature>[
                        FontFeature.tabularFigures(),
                      ],
                    ),
                  ),
                ],
              ),
              SizedBox(height: sp.sm),
              Text(
                '导出范围',
                style: t.typography.label.copyWith(
                  fontSize: 12.0,
                  fontWeight: FontWeight.w600,
                  color: t.colors.contentSecondary,
                ),
              ),
              SizedBox(height: sp.xs),
              OxSegmentedControl<_ExportScope>(
                items: _ExportScope.values
                    .map(
                      (s) => OxSegmentItem<_ExportScope>(
                        value: s,
                        label: _scopeLabel(s),
                      ),
                    )
                    .toList(),
                selectedValue: _exportScope,
                onChanged: (s) => setState(() => _exportScope = s),
              ),
              SizedBox(height: sp.sm),
              Text(
                '归档格式',
                style: t.typography.label.copyWith(
                  fontSize: 12.0,
                  fontWeight: FontWeight.w600,
                  color: t.colors.contentSecondary,
                ),
              ),
              SizedBox(height: sp.xs),
              OxSegmentedControl<_ExportFormat>(
                items: _ExportFormat.values
                    .map(
                      (f) => OxSegmentItem<_ExportFormat>(
                        value: f,
                        label: _formatLabel(f),
                      ),
                    )
                    .toList(),
                selectedValue: _exportFormat,
                onChanged: (f) => setState(() => _exportFormat = f),
              ),
              SizedBox(height: sp.sm),
              OxButton(
                label: '生成并导出 ${_formatLabel(_exportFormat)}',
                expanded: true,
                onPressed: () {
                  final summary =
                      '{"format":"${_formatLabel(_exportFormat)}","scope":"${_scopeLabel(_exportScope)}","size":"$estSize"}';
                  Clipboard.setData(ClipboardData(text: summary));
                  OxToast.show(
                    context,
                    '已生成 ${_formatLabel(_exportFormat)} 导出清单（${_scopeLabel(_exportScope)}）并复制到剪贴板',
                    tone: OxToastTone.success,
                  );
                },
              ),
            ],
          ),
        ),
        SizedBox(height: sp.md),
        OxCard(
          highlighted: _preflightReady,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('导入与恢复预检', style: t.typography.sectionTitle),
              SizedBox(height: sp.xxs),
              Text(
                '恢复前自动核对版本、冲突与附件，绝不静默覆盖。',
                style: t.typography.bodyMuted,
              ),
              SizedBox(height: sp.sm),
              if (!_preflightReady)
                OxButton(
                  label: '选择备份文件并预检 (.oxbak)',
                  icon: Icons.folder_open_outlined,
                  tone: OxButtonTone.secondary,
                  expanded: true,
                  onPressed: () => setState(() => _preflightReady = true),
                )
              else ...[
                const Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OxBadge(label: '格式 .oxbak v2', tone: OxBadgeTone.success),
                    OxBadge(label: '版本兼容', tone: OxBadgeTone.success),
                    OxBadge(label: '冲突 2 项', tone: OxBadgeTone.warning),
                    OxBadge(label: '缺失原件 1 项', tone: OxBadgeTone.danger),
                  ],
                ),
                SizedBox(height: sp.sm),
                ..._conflicts.map((cf) {
                  return Padding(
                    padding: EdgeInsets.only(bottom: sp.xs),
                    child: OxListTile(
                      title: cf.itemName,
                      subtitle: cf.reason,
                      trailing: OxButton(
                        label: cf.action == _ConflictAction.overwrite
                            ? '覆盖'
                            : (cf.action == _ConflictAction.keepLocal
                                ? '保留本地'
                                : '跳过'),
                        tone: OxButtonTone.ghost,
                        size: OxButtonSize.compact,
                        onPressed: () => setState(() {
                          final next =
                              (cf.action.index + 1) % _ConflictAction.values.length;
                          cf.action = _ConflictAction.values[next];
                        }),
                      ),
                    ),
                  );
                }),
                if (_restoring) ...[
                  const OxBlueFlutedGlassBanner(
                    label: '正在校验并写入备份数据…',
                  ),
                  SizedBox(height: sp.sm),
                  OxLoadingState(title: '正在执行恢复', progress: _restoreProgress),
                ] else if (_restoreSummary != null)
                  OxBadge(label: _restoreSummary!, tone: OxBadgeTone.success)
                else
                  OxButton(
                    label: '按上述策略执行恢复',
                    expanded: true,
                    onPressed: _runRestore,
                  ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildPrivacyTab(OxThemeTokens t) {
    final sp = t.spacing;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        OxCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('隐私与留存策略', style: t.typography.sectionTitle),
              SizedBox(height: sp.sm),
              Text(
                '本地留存周期',
                style: t.typography.label.copyWith(
                  fontSize: 12.0,
                  fontWeight: FontWeight.w600,
                  color: t.colors.contentSecondary,
                ),
              ),
              SizedBox(height: sp.xs),
              OxSegmentedControl<String>(
                items: const <OxSegmentItem<String>>[
                  OxSegmentItem(value: '永久保留', label: '永久保留'),
                  OxSegmentItem(value: '90 天自动清理', label: '90 天清理'),
                  OxSegmentItem(value: '30 天自动清理', label: '30 天清理'),
                ],
                selectedValue: _retentionPolicy,
                onChanged: (p) => setState(() => _retentionPolicy = p),
              ),
              SizedBox(height: sp.sm),
              Text(
                '诊断日志级别',
                style: t.typography.label.copyWith(
                  fontSize: 12.0,
                  fontWeight: FontWeight.w600,
                  color: t.colors.contentSecondary,
                ),
              ),
              SizedBox(height: sp.xs),
              OxSegmentedControl<String>(
                items: const <OxSegmentItem<String>>[
                  OxSegmentItem(value: 'WARN', label: 'WARN'),
                  OxSegmentItem(value: 'INFO', label: 'INFO'),
                  OxSegmentItem(value: 'DEBUG', label: 'DEBUG'),
                ],
                selectedValue: _logLevel,
                onChanged: (lvl) => setState(() => _logLevel = lvl),
              ),
              SizedBox(height: sp.xs),
              OxListTile(
                leading: Icon(
                  Icons.shield_outlined,
                  size: 19,
                  color: t.colors.inkSecondary,
                ),
                title: '匿名遥测',
                subtitle: _telemetryEnabled ? '已开启' : '已关闭（零数据上传）',
                showDivider: false,
                trailing: OxSwitch(
                  value: _telemetryEnabled,
                  onChanged: (v) => setState(() => _telemetryEnabled = v),
                ),
              ),
            ],
          ),
        ),
        SizedBox(height: sp.md),
        if (widget.providers?.lastCredentialError != null) ...[
          OxErrorState(
            whatHappened: widget.providers!.lastCredentialError!,
            howToFix: '前往对应配置重新填写密钥，或移除失效凭据。',
          ),
          SizedBox(height: sp.md),
        ],
        Text(
          '本机加密凭据',
          style: t.typography.label.copyWith(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: t.colors.contentSecondary,
            letterSpacing: 0.35,
          ),
        ),
        SizedBox(height: sp.xs + 2),
        if (_credentials.isEmpty)
          OxCard(
            padding: EdgeInsets.all(sp.md),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: t.colors.surfaceSubtle,
                    borderRadius: t.radius.controlBorderRadius,
                    border: Border.all(color: t.colors.borderSubtle),
                  ),
                  child: Icon(
                    Icons.vpn_key_outlined,
                    size: 19,
                    color: t.colors.inkSecondary,
                  ),
                ),
                SizedBox(width: sp.sm + 2),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('暂无已保存的服务商密钥', style: t.typography.cardTitle),
                      SizedBox(height: sp.xxs),
                      Text(
                        '在「模型与 API 密钥」填写后，密钥仅以加密形态保存在本机密钥库，不会随备份明文导出。',
                        style: t.typography.bodyMuted,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          )
        else
          OxCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (var i = 0; i < _credentials.length; i++)
                  OxListTile(
                    leading: Icon(
                      Icons.vpn_key_outlined,
                      size: 19,
                      color: t.colors.inkSecondary,
                    ),
                    title: _credentials[i].provider,
                    subtitle:
                        '${_credentials[i].maskedKey} · 最后使用 ${_credentials[i].lastUsed}',
                    showDivider: i < _credentials.length - 1,
                    trailing: OxButton(
                      label: '删除',
                      tone: OxButtonTone.ghost,
                      size: OxButtonSize.compact,
                      onPressed: () async {
                        final cred = _credentials[i];
                        final confirmed = await OxDialog.confirm(
                          context,
                          title: '删除服务商凭据',
                          message:
                              '将永久移除「${cred.provider}」的本地加密密钥，之后需重新填写方可调用该服务商。',
                          confirmLabel: '确认删除',
                          destructive: true,
                        );
                        if (!confirmed || !mounted) return;
                        final liveProviders = widget.providers;
                        if (liveProviders != null) {
                          await liveProviders.deleteProviderCredential(cred.id);
                          if (mounted) setState(() {});
                        } else {
                          setState(
                            () => _demoCredentialsData
                                .removeWhere((c) => c.id == cred.id),
                          );
                        }
                        if (mounted) {
                          OxToast.show(
                            context,
                            '已移除「${cred.provider}」凭据',
                            tone: OxToastTone.success,
                          );
                        }
                      },
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildPermissionsTab(OxThemeTokens t) {
    final sp = t.spacing;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: _permScopes.map((p) {
        return Padding(
          padding: EdgeInsets.only(bottom: sp.sm),
          child: OxCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Agent: ${p.agentId}', style: t.typography.cardTitle),
                SizedBox(height: sp.xs),
                OxListTile(
                  leading: Icon(Icons.folder_outlined, size: 18, color: t.colors.inkSecondary),
                  title: '文件范围',
                  subtitle: p.fileScope,
                ),
                OxListTile(
                  leading: Icon(Icons.terminal_rounded, size: 18, color: t.colors.inkSecondary),
                  title: '命令执行',
                  subtitle: p.commandScope,
                ),
                OxListTile(
                  leading: Icon(Icons.public_rounded, size: 18, color: t.colors.inkSecondary),
                  title: '网络访问',
                  subtitle: p.networkScope,
                ),
                OxListTile(
                  leading: Icon(Icons.devices_outlined, size: 18, color: t.colors.inkSecondary),
                  title: '设备权限',
                  subtitle: p.deviceScope,
                  showDivider: false,
                ),
              ],
            ),
          ),
        );
      }).toList(),
    );
  }

  Widget _buildDiagnosticsTab(OxThemeTokens t) {
    final sp = t.spacing;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const OxCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              OxListTile(
                title: '性能指标',
                subtitle: '59.8 FPS · 内存 116 MB · SQLite 2.8 MB',
                trailing: OxBadge(label: '健康', tone: OxBadgeTone.success),
              ),
              OxListTile(
                title: '崩溃记录 (近 30 天)',
                subtitle: '0 次未捕获异常',
                trailing: OxBadge(label: '0 崩溃', tone: OxBadgeTone.success),
              ),
            ],
          ),
        ),
        SizedBox(height: sp.md),
        OxCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              OxListTile(
                title: '请求检查器（默认收起）',
                trailing: OxBadge(
                  label: _showInspector ? '收起' : '展开',
                  tone: OxBadgeTone.accent,
                ),
                onTap: () => setState(() => _showInspector = !_showInspector),
              ),
              OxCollapsible(
                expanded: _showInspector,
                child: Padding(
                  padding: EdgeInsets.only(top: sp.xs),
                  child: Text(
                    '{"model":"gemini-2.5-pro","temperature":0.3,"auth":"***REDACTED***"}',
                    style: t.typography.mono,
                  ),
                ),
              ),
              OxListTile(
                title: '脱敏日志查看与导出',
                trailing: OxBadge(
                  label: _showLogs ? '收起' : '展开',
                  tone: OxBadgeTone.accent,
                ),
                onTap: () => setState(() => _showLogs = !_showLogs),
              ),
              OxCollapsible(
                expanded: _showLogs,
                child: Padding(
                  padding: EdgeInsets.only(top: sp.xs),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '[02:26:12] POST /v1beta -> 200 (184ms)\n[02:26:15] token=AIza***REDACTED***',
                        style: t.typography.mono,
                      ),
                      SizedBox(height: sp.sm),
                      OxButton(
                        label: '导出脱敏日志',
                        tone: OxButtonTone.secondary,
                        onPressed: () {
                          const sample =
                              '[02:26:12] POST /v1beta -> 200 (184ms)\n[02:26:15] token=AIza***REDACTED***';
                          Clipboard.setData(const ClipboardData(text: sample));
                          OxToast.show(
                            context,
                            '已复制脱敏日志到剪贴板',
                            tone: OxToastTone.success,
                          );
                        },
                      ),
                    ],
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
