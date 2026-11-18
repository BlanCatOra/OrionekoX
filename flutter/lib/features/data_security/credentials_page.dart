import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/settings/ox_secret_mask.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

/// 凭据管理。
///
/// 列出真实 Provider 配置里已设置的密钥，只显示脱敏后的首尾字符。
/// 未传 providers 时退回两条演示条目，不暴露任何真实值。
class CredentialsPage extends StatefulWidget {
  const CredentialsPage({super.key, this.providers});

  /// 共享状态；传入后读真实 Provider 凭据。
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

  /// 演示条目：仅在没有 providers 时使用。
  static const List<(String, String)> _demo = <(String, String)>[
    ('Google Gemini Key', 'AIza••••7F2A'),
    ('Anthropic Key', 'sk-ant••••91C0'),
  ];

  @override
  Widget build(BuildContext context) {
    final sp = OxThemeScope.of(context).spacing;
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
    final totalCount = configured.length + agentCreds.length;
    final vaultError = providers?.lastCredentialError;

    return OxPageScaffold(
      title: '凭据管理',
      subtitle: providers == null
          ? '仅存留于本机安全存储'
          : (totalCount == 0
              ? '尚未配置任何密钥'
              : '已配置 $totalCount 项 · 仅显示脱敏值'),
      children: [
        if (vaultError != null && vaultError.trim().isNotEmpty) ...[
          OxErrorState(
            whatHappened: vaultError,
            howToFix: '前往对应服务商或连接配置重新填写密钥，或清理异常条目。',
          ),
          SizedBox(height: sp.md),
        ],
        if (providers != null && totalCount == 0)
          OxCard(
            child: Text(
              '还没有设置任何 Provider 密钥。到「模型与 Provider」里填写后，'
              '这里会显示脱敏后的值。',
              style: OxThemeScope.of(context).typography.bodyMuted,
            ),
          )
        else
          OxCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: providers == null
                  ? _demo
                      .map(
                        (e) => OxListTile(
                          title: e.$1,
                          subtitle: '${e.$2} · 演示数据',
                        ),
                      )
                      .toList()
                  : <Widget>[
                      ...configured.map((p) {
                        return OxListTile(
                          title: p.name,
                          subtitle:
                              '${maskSecret(p.apiKey)} · ${p.selectedModel}',
                        );
                      }),
                      ...agentCreds.map((a) {
                        final secret = hasSecret(a.harnessToken)
                            ? a.harnessToken
                            : (hasSecret(a.harnessKeyPool)
                                ? a.harnessKeyPool
                                : a.harnessCustomHeaders);
                        return OxListTile(
                          title: '${a.name} (${a.harness})',
                          subtitle: '${maskSecret(secret)} · Harness 凭据',
                        );
                      }),
                    ],
            ),
          ),
      ],
    );
  }
}
