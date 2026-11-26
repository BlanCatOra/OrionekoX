import 'dart:async' show unawaited;
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/memory/ox_memory_store.dart';
import 'package:orionekox/core/services/settings/ox_app_version.dart';
import 'package:orionekox/core/services/settings/ox_secret_mask.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/backup/backup_page.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

class DataSecurityHubPage extends StatefulWidget {
  const DataSecurityHubPage({super.key, this.providers, this.runtime});

  final OxAppProviders? providers;
  final OxChatRuntimeController? runtime;

  @override
  State<DataSecurityHubPage> createState() => _DataSecurityHubPageState();
}

class _DataSecurityHubPageState extends State<DataSecurityHubPage> {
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

  Future<void> _openAddCredentialSheet() async {
    final pv = widget.providers;
    if (pv == null) return;
    await OxSheet.show<void>(
      context,
      title: '添加凭据',
      child: OxModalControllers(
        create: () => <TextEditingController>[
          TextEditingController(),
          TextEditingController(text: 'SSH / 终端密码'),
          TextEditingController(),
        ],
        builder: (ctx, ctrls) {
          final nameCtrl = ctrls[0];
          final scopeCtrl = ctrls[1];
          final secretCtrl = ctrls[2];
          final t = OxThemeScope.of(ctx);
          final sp = t.spacing;
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              OxTextField(
                label: '凭据名称',
                hint: '例如：服务器 sudo 密码、GitHub Token',
                controller: nameCtrl,
              ),
              SizedBox(height: sp.sm),
              OxTextField(
                label: '用途分类',
                hint: '例如：终端密码 / API 密钥 / 令牌',
                controller: scopeCtrl,
              ),
              SizedBox(height: sp.sm),
              OxTextField(
                label: '密钥或密码内容',
                hint: '仅加密保存在本机安全存储中',
                controller: secretCtrl,
                mono: true,
                obscureText: true,
              ),
              SizedBox(height: sp.md),
              OxButton(
                label: '保存到凭据保险箱',
                expanded: true,
                onPressed: () {
                  final name = nameCtrl.text.trim();
                  final secret = secretCtrl.text.trim();
                  if (name.isEmpty || secret.isEmpty) {
                    OxToast.show(ctx, '请填写凭据名称和内容');
                    return;
                  }
                  pv.addCustomVaultEntry(
                    OxCustomVaultEntry(
                      id: 'vault_${DateTime.now().millisecondsSinceEpoch}',
                      name: name,
                      scope: scopeCtrl.text.trim().isEmpty
                          ? '通用凭据'
                          : scopeCtrl.text.trim(),
                      secret: secret,
                      updatedAt: DateTime.now()
                          .toIso8601String()
                          .substring(0, 16)
                          .replaceFirst('T', ' '),
                    ),
                  );
                  Navigator.of(ctx).pop();
                  OxToast.show(
                    context,
                    '已安全保存「$name」',
                    tone: OxToastTone.success,
                  );
                },
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _openVaultEntryActions(OxCustomVaultEntry entry) async {
    var revealed = false;
    await OxSheet.show<void>(
      context,
      title: entry.name,
      child: StatefulBuilder(
        builder: (ctx, setSheetState) {
            final t = OxThemeScope.of(ctx);
            final sp = t.spacing;
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '${entry.scope} · 更新于 ${entry.updatedAt}',
                  style: t.typography.bodyMuted,
                ),
                SizedBox(height: sp.sm),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: t.colors.surfaceSubtle,
                    borderRadius: t.radius.controlBorderRadius,
                    border: Border.all(color: t.colors.borderDefault),
                  ),
                  child: SelectableText(
                    revealed ? entry.secret : maskSecret(entry.secret),
                    style: t.typography.mono,
                  ),
                ),
                SizedBox(height: sp.md),
                Row(
                  children: [
                    Expanded(
                      child: OxButton(
                        label: revealed ? '隐藏明文' : '查看明文',
                        tone: OxButtonTone.secondary,
                        size: OxButtonSize.compact,
                        expanded: true,
                        onPressed: () =>
                            setSheetState(() => revealed = !revealed),
                      ),
                    ),
                    SizedBox(width: sp.sm),
                    Expanded(
                      child: OxButton(
                        label: '复制内容',
                        tone: OxButtonTone.secondary,
                        size: OxButtonSize.compact,
                        expanded: true,
                        onPressed: () {
                          unawaited(
                            Clipboard.setData(
                              ClipboardData(text: entry.secret),
                            ),
                          );
                          OxToast.show(ctx, '已复制到剪贴板');
                        },
                      ),
                    ),
                  ],
                ),
                SizedBox(height: sp.sm),
                OxButton(
                  label: '删除此凭据',
                  tone: OxButtonTone.danger,
                  expanded: true,
                  onPressed: () {
                    widget.providers?.removeCustomVaultEntry(entry.id);
                    Navigator.of(ctx).pop();
                    OxToast.show(context, '已删除「${entry.name}」');
                  },
                ),
              ],
            );
          },
        ),
      );
  }

  Future<void> _exportConfigSnapshot() async {
    final pv = widget.providers;
    final rt = widget.runtime;
    final now = DateTime.now();
    final memories = pv?.memoryStore.allRecords ?? const <OxMemoryRecord>[];
    final snapshot = <String, dynamic>{
      'schema': 'orionekox.sanitized_snapshot.v2',
      'appVersion': oxAppVersionLabel,
      'exportedAt': now.toIso8601String(),
      'redacted': true,
      'appearance': {
        'theme': pv?.themeController.value.name ?? 'paperInk',
        'brightnessMode': pv?.themeController.brightnessMode.name ?? 'system',
        'fontScale': pv?.fontScale ?? 1.0,
        'wallpaperPreset': pv?.wallpaperPreset ?? '纸张纹理',
        'wallpaperScope': pv?.wallpaperScope ?? 'global',
        'preferredRefreshRate': pv?.preferredRefreshRate ?? 0,
      },
      'providers': pv?.visibleProviders
              .map(
                (p) => <String, dynamic>{
                  'id': p.id,
                  'name': p.name,
                  'protocol': p.protocol,
                  'endpoint': p.endpoint,
                  'apiKey': hasSecret(p.apiKey) ? maskSecret(p.apiKey) : '',
                  'selectedModel': p.selectedModel,
                  'modelsCount': p.models.length,
                  'configured': p.isConfigured,
                  'timeoutSec': p.timeoutSec,
                  'maxRetries': p.maxRetries,
                },
              )
              .toList() ??
          const [],
      'agents': pv?.agents
              .map(
                (a) => <String, dynamic>{
                  'id': a.id,
                  'name': a.name,
                  'model': a.model,
                },
              )
              .toList() ??
          const [],
      'promptModules': pv?.promptModules
              .map(
                (m) => <String, dynamic>{
                  'id': m.id,
                  'title': m.title,
                  'category': m.category,
                  'enabled': m.enabled,
                  'chars': m.content.length,
                },
              )
              .toList() ??
          const [],
      'terminal': {
        'fontSize': pv?.terminalFontSize ?? 13.0,
        'cursor': pv?.terminalCursor ?? 'block',
        'scrollback': pv?.terminalScrollback ?? 5000,
        'shortcutsCount': pv?.terminalShortcuts.length ?? 0,
      },
      'permissions': {
        'mode': pv?.toolPermissionMode.name ?? 'readOnly',
        'fsWrite': pv?.permFsWrite ?? false,
        'netAccess': pv?.permNetAccess ?? true,
        'execCmd': pv?.permExecCmd ?? false,
      },
      'vaultSummary': {
        'providerKeysCount':
            pv?.providers.where((p) => hasSecret(p.apiKey)).length ?? 0,
        'customEntriesCount': pv?.customVaultEntries.length ?? 0,
      },
      'stats': {
        'sessionsCount': rt?.sessions.length ?? 0,
        'memoryL0': memories.where((m) => m.layer == OxMemoryLayer.l0).length,
        'memoryL1': memories.where((m) => m.layer == OxMemoryLayer.l1).length,
        'memoryL2': memories.where((m) => m.layer == OxMemoryLayer.l2).length,
        'memoryL3': memories.where((m) => m.layer == OxMemoryLayer.l3).length,
      },
    };

    final prettyJson = const JsonEncoder.withIndent('  ').convert(snapshot);
    final bytes = utf8.encode(prettyJson);
    String? savedPath;
    try {
      final stamp = now
          .toIso8601String()
          .replaceAll(':', '-')
          .replaceAll('.', '-')
          .substring(0, 19);
      final dir = Directory('${Directory.systemTemp.path}/orionekox_snapshots');
      if (!dir.existsSync()) {
        dir.createSync(recursive: true);
      }
      final file = File('${dir.path}/orionekox-snapshot-$stamp.json');
      await file.writeAsBytes(bytes, flush: true);
      savedPath = file.path;
    } catch (_) {
      savedPath = null;
    }

    await Clipboard.setData(ClipboardData(text: prettyJson));
    if (!mounted) return;

    await OxSheet.show<void>(
      context,
      title: '脱敏配置快照已生成',
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 460),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              OxStatusBanner(
                tone: OxStatusTone.success,
                title: '已脱敏导出（${bytes.length} 字节）并复制到剪贴板',
                message: savedPath != null
                    ? '本地归档路径：$savedPath'
                    : '所有 API 密钥与私密凭据均已脱敏掩码处理。',
              ),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: OxThemeScope.of(context).colors.surfaceSubtle,
                  borderRadius:
                      OxThemeScope.of(context).radius.controlBorderRadius,
                  border: Border.all(
                    color: OxThemeScope.of(context).colors.borderDefault,
                  ),
                ),
                child: SelectableText(
                  prettyJson,
                  style: OxThemeScope.of(context).typography.mono.copyWith(
                    fontSize: 11.2,
                    height: 1.45,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              OxButton(
                label: '再次复制 JSON',
                icon: Icons.copy_rounded,
                tone: OxButtonTone.secondary,
                expanded: true,
                onPressed: () {
                  unawaited(Clipboard.setData(ClipboardData(text: prettyJson)));
                  OxToast.show(context, '已复制脱敏配置快照', tone: OxToastTone.success);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _confirmClearSessions() async {
    final rt = widget.runtime;
    if (rt == null) return;
    final ok = await OxDialog.confirm(
      context,
      title: '清空全部会话消息',
      message: '将删除当前所有本地会话记录，模型配置与密钥不受影响。',
      confirmLabel: '确认清空',
      destructive: true,
    );
    if (!ok || !mounted) return;
    final ids = rt.sessions.map((s) => s.id).toList();
    for (final id in ids) {
      rt.deleteSession(id);
    }
    OxToast.show(context, '已清空本地会话记录');
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final sp = t.spacing;
    final pv = widget.providers;
    final rt = widget.runtime;

    final configuredCreds = pv?.providers
            .where((p) => hasSecret(p.apiKey))
            .toList() ??
        const <OxProviderConfig>[];
    final customCreds = pv?.customVaultEntries ?? const <OxCustomVaultEntry>[];
    final hasAnyCreds = configuredCreds.isNotEmpty || customCreds.isNotEmpty;

    final sectionStyle = t.typography.label.copyWith(
      fontSize: t.typography.sp(12.5, max: 17.2),
      fontWeight: FontWeight.w600,
      color: c.contentSecondary,
    );

    return OxPageScaffold(
      title: '数据与隐私',
      children: [
        Row(
          children: [
            Expanded(child: Text('凭据保险箱', style: sectionStyle)),
            if (pv != null)
              OxButton(
                label: '+ 添加凭据',
                tone: OxButtonTone.ghost,
                size: OxButtonSize.compact,
                onPressed: _openAddCredentialSheet,
              ),
          ],
        ),
        SizedBox(height: sp.xs),
        OxCard(
          padding: EdgeInsets.zero,
          child: !hasAnyCreds
              ? const OxListTile(
                  title: '尚未保存任何密钥或凭据',
                  subtitle: '点击右上角「+ 添加凭据」或在 Provider 中填写 API Key',
                  showDivider: false,
                )
              : Column(
                  children: [
                    for (var i = 0; i < configuredCreds.length; i++)
                      OxListTile(
                        title: configuredCreds[i].name,
                        subtitle: maskSecret(configuredCreds[i].apiKey),
                        showDivider: i < configuredCreds.length - 1 ||
                            customCreds.isNotEmpty,
                        trailing: const OxBadge(
                          label: 'Provider',
                          tone: OxBadgeTone.success,
                        ),
                      ),
                    for (var i = 0; i < customCreds.length; i++)
                      OxListTile(
                        title: customCreds[i].name,
                        subtitle:
                            '${maskSecret(customCreds[i].secret)} · ${customCreds[i].scope}',
                        showDivider: i < customCreds.length - 1,
                        showChevron: true,
                        onTap: () => _openVaultEntryActions(customCreds[i]),
                      ),
                  ],
                ),
        ),
        SizedBox(height: sp.lg),
        Text('隐私与备份', style: sectionStyle),
        SizedBox(height: sp.xs),
        OxCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              if (pv != null)
                OxListTile(
                  title: '备份与导入导出',
                  showChevron: true,
                  onTap: () => Navigator.of(context).push(
                    OxPageRoute<void>(
                      builder: (_) => BackupPage(providers: pv),
                    ),
                  ),
                ),
              if (pv != null)
                OxListTile(
                  title: '日志导出自动脱敏',
                  trailing: OxSwitch(
                    value: pv.redactLogs,
                    semanticLabel: '日志导出自动脱敏',
                    onChanged: pv.updateRedactLogs,
                  ),
                ),
              OxListTile(
                title: '导出脱敏配置快照',
                subtitle: '生成真实 JSON 文件并同步到剪贴板，自动掩码全部密钥',
                showChevron: true,
                showDivider: rt != null,
                onTap: _exportConfigSnapshot,
              ),
              if (rt != null)
                OxListTile(
                  title: '清空本地会话记录',
                  destructive: true,
                  showDivider: false,
                  onTap: _confirmClearSessions,
                ),
            ],
          ),
        ),
      ],
    );
  }
}
