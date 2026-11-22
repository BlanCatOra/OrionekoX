import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/settings/ox_secret_mask.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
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

  void _exportConfigSnapshot() {
    final pv = widget.providers;
    final rt = widget.runtime;
    final snapshot = <String, dynamic>{
      'exportedAt': DateTime.now().toIso8601String(),
      'agents': pv?.agents.map((a) => {'id': a.id, 'name': a.name, 'model': a.model}).toList() ?? const [],
      'providers': pv?.providers
              .map((p) => {
                    'id': p.id,
                    'name': p.name,
                    'model': p.selectedModel,
                    'configured': p.isConfigured,
                  })
              .toList() ??
          const [],
      'sessionsCount': rt?.sessions.length ?? 0,
      'memoriesCount': pv?.memoryStore.allRecords.length ?? 0,
    };
    Clipboard.setData(
      ClipboardData(text: const JsonEncoder.withIndent('  ').convert(snapshot)),
    );
    OxToast.show(context, '已复制脱敏配置快照到剪贴板', tone: OxToastTone.success);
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

    final sessionsCount = rt?.sessions.length ?? 0;
    var messagesCount = 0;
    var attachmentsCount = 0;
    if (rt != null) {
      for (final s in rt.sessions) {
        final msgs = rt.messagesOf(s.id);
        messagesCount += msgs.length;
        for (final m in msgs) {
          attachmentsCount += m.attachments.length;
        }
      }
    }
    final memoriesCount = pv?.memoryStore.allRecords.length ?? 0;
    final configuredCreds = pv?.providers
            .where((p) => hasSecret(p.apiKey))
            .toList() ??
        const <OxProviderConfig>[];

    final sectionStyle = t.typography.label.copyWith(
      fontSize: t.typography.sp(12.5, max: 17.2),
      fontWeight: FontWeight.w600,
      color: c.contentSecondary,
    );

    return OxPageScaffold(
      title: '数据与隐私',
      children: [
        Text('本地数据', style: sectionStyle),
        SizedBox(height: sp.xs),
        OxCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              OxListTile(
                title: '会话与消息',
                trailing: Text(
                  '$sessionsCount 会话 · $messagesCount 条',
                  style: t.typography.mono.copyWith(
                    fontSize: t.typography.sp(12.5, max: 17.2),
                    color: c.contentSecondary,
                  ),
                ),
              ),
              OxListTile(
                title: '记忆库',
                trailing: Text(
                  '$memoriesCount 条',
                  style: t.typography.mono.copyWith(
                    fontSize: t.typography.sp(12.5, max: 17.2),
                    color: c.contentSecondary,
                  ),
                ),
              ),
              OxListTile(
                title: '附件引用',
                showDivider: false,
                trailing: Text(
                  '$attachmentsCount 个',
                  style: t.typography.mono.copyWith(
                    fontSize: t.typography.sp(12.5, max: 17.2),
                    color: c.contentSecondary,
                  ),
                ),
              ),
            ],
          ),
        ),
        SizedBox(height: sp.lg),
        Text('凭据保险箱', style: sectionStyle),
        SizedBox(height: sp.xs),
        OxCard(
          padding: EdgeInsets.zero,
          child: configuredCreds.isEmpty
              ? const OxListTile(
                  title: '尚未保存任何 API 密钥',
                  showDivider: false,
                )
              : Column(
                  children: [
                    for (var i = 0; i < configuredCreds.length; i++)
                      OxListTile(
                        title: configuredCreds[i].name,
                        subtitle: maskSecret(configuredCreds[i].apiKey),
                        showDivider: i < configuredCreds.length - 1,
                        trailing: const OxBadge(
                          label: '已加密',
                          tone: OxBadgeTone.success,
                        ),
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
                  title: '日志导出自动脱敏',
                  trailing: OxSwitch(
                    value: pv.redactLogs,
                    semanticLabel: '日志导出自动脱敏',
                    onChanged: pv.updateRedactLogs,
                  ),
                ),
              OxListTile(
                title: '导出脱敏配置快照',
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
