import 'dart:async' show unawaited;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/settings/ox_secret_mask.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

/// 凭据管理：支持查看 Provider 脱敏密钥与手动添加/管理自定义安全凭据。
class CredentialsPage extends StatefulWidget {
  const CredentialsPage({super.key, this.providers});

  final OxAppProviders? providers;

  @override
  State<CredentialsPage> createState() => _CredentialsPageState();
}

class _CredentialsPageState extends State<CredentialsPage> {
  @override
  void initState() {
    super.initState();
    widget.providers?.addListener(_onChanged);
  }

  @override
  void dispose() {
    widget.providers?.removeListener(_onChanged);
    super.dispose();
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _openAddSheet() async {
    final pv = widget.providers;
    if (pv == null) return;
    await OxSheet.show<void>(
      context,
      title: '添加凭据',
      child: OxModalControllers(
        create: () => <TextEditingController>[
          TextEditingController(),
          TextEditingController(text: '通用令牌'),
          TextEditingController(),
        ],
        builder: (ctx, ctrls) {
          final nameCtrl = ctrls[0];
          final scopeCtrl = ctrls[1];
          final secretCtrl = ctrls[2];
          final sp = OxThemeScope.of(ctx).spacing;
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              OxTextField(
                label: '凭据名称',
                hint: '例如：SSH 密码 / 仓库令牌',
                controller: nameCtrl,
              ),
              SizedBox(height: sp.sm),
              OxTextField(
                label: '用途分类',
                controller: scopeCtrl,
              ),
              SizedBox(height: sp.sm),
              OxTextField(
                label: '密钥或密码',
                controller: secretCtrl,
                mono: true,
                obscureText: true,
              ),
              SizedBox(height: sp.md),
              OxButton(
                label: '保存凭据',
                expanded: true,
                onPressed: () {
                  final name = nameCtrl.text.trim();
                  final secret = secretCtrl.text.trim();
                  if (name.isEmpty || secret.isEmpty) return;
                  pv.addCustomVaultEntry(
                    OxCustomVaultEntry(
                      id: 'vault_${DateTime.now().millisecondsSinceEpoch}',
                      name: name,
                      scope: scopeCtrl.text.trim().isEmpty
                          ? '通用令牌'
                          : scopeCtrl.text.trim(),
                      secret: secret,
                      updatedAt: DateTime.now()
                          .toIso8601String()
                          .substring(0, 16)
                          .replaceFirst('T', ' '),
                    ),
                  );
                  Navigator.of(ctx).pop();
                  OxToast.show(context, '已保存「$name」', tone: OxToastTone.success);
                },
              ),
            ],
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final sp = t.spacing;
    final providers = widget.providers;
    final configured = providers?.providers
            .where((p) => hasSecret(p.apiKey))
            .toList() ??
        const <OxProviderConfig>[];
    final agentCreds = providers?.agents
            .where(
              (a) =>
                  hasSecret(a.harnessToken) ||
                  hasSecret(a.harnessCustomHeaders) ||
                  hasSecret(a.harnessKeyPool),
            )
            .toList() ??
        const <OxAgentSummary>[];
    final customEntries =
        providers?.customVaultEntries ?? const <OxCustomVaultEntry>[];
    final totalCount =
        configured.length + agentCreds.length + customEntries.length;
    final vaultError = providers?.lastCredentialError;

    return OxPageScaffold(
      title: '凭据保险箱',
      subtitle: totalCount == 0
          ? '仅存留于本机安全存储'
          : '已保存 $totalCount 项 · 默认脱敏展示',
      trailing: providers != null
          ? OxButton(
              label: '添加',
              icon: Icons.add_rounded,
              size: OxButtonSize.compact,
              onPressed: _openAddSheet,
            )
          : null,
      children: [
        if (vaultError != null && vaultError.trim().isNotEmpty) ...[
          OxErrorState(
            whatHappened: vaultError,
            howToFix: '前往对应 Provider 重新填写密钥，或清理异常条目。',
          ),
          SizedBox(height: sp.md),
        ],
        if (totalCount == 0)
          OxCard(
            child: OxEmptyState(
              title: '暂无已保存凭据',
              actionHint: '可手动添加终端密码/令牌，或在 Provider 配置 API Key。',
              icon: Icons.vpn_key_outlined,
              actionLabel: '添加凭据',
              onAction: () {
                if (providers != null) {
                  _openAddSheet();
                }
              },
            ),
          )
        else
          OxCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (var i = 0; i < configured.length; i++)
                  OxListTile(
                    leading: Icon(
                      Icons.vpn_key_outlined,
                      size: 19,
                      color: c.contentSecondary,
                    ),
                    title: configured[i].name,
                    subtitle:
                        '${maskSecret(configured[i].apiKey)} · ${configured[i].selectedModel}',
                    showDivider: i < configured.length - 1 ||
                        agentCreds.isNotEmpty ||
                        customEntries.isNotEmpty,
                    trailing: const OxBadge(
                      label: 'Provider',
                      tone: OxBadgeTone.neutral,
                    ),
                  ),
                for (var i = 0; i < agentCreds.length; i++)
                  OxListTile(
                    leading: Icon(
                      Icons.vpn_key_outlined,
                      size: 19,
                      color: c.contentSecondary,
                    ),
                    title: '${agentCreds[i].name} (${agentCreds[i].harness})',
                    subtitle:
                        '${maskSecret(hasSecret(agentCreds[i].harnessToken) ? agentCreds[i].harnessToken : agentCreds[i].harnessKeyPool)} · 桥接凭据',
                    showDivider:
                        i < agentCreds.length - 1 || customEntries.isNotEmpty,
                    trailing: const OxBadge(
                      label: '桥接',
                      tone: OxBadgeTone.neutral,
                    ),
                  ),
                for (var i = 0; i < customEntries.length; i++)
                  OxListTile(
                    leading: Icon(
                      Icons.lock_outline_rounded,
                      size: 19,
                      color: c.contentSecondary,
                    ),
                    title: customEntries[i].name,
                    subtitle:
                        '${maskSecret(customEntries[i].secret)} · ${customEntries[i].scope}',
                    showDivider: i < customEntries.length - 1,
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        OxIconButton(
                          icon: Icons.copy_rounded,
                          semanticLabel: '复制 ${customEntries[i].name}',
                          onPressed: () {
                            unawaited(
                              Clipboard.setData(
                                ClipboardData(text: customEntries[i].secret),
                              ),
                            );
                            OxToast.show(context, '已复制凭据');
                          },
                        ),
                        OxIconButton(
                          icon: Icons.delete_outline_rounded,
                          semanticLabel: '删除 ${customEntries[i].name}',
                          onPressed: () => providers
                              ?.removeCustomVaultEntry(customEntries[i].id),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}
