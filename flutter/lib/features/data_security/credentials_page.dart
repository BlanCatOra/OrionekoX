import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/credentials/ox_credential_vault.dart';
import 'package:orionekox/core/services/settings/ox_secret_mask.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

class CredentialsPage extends StatelessWidget {
  const CredentialsPage({super.key, this.providers});

  final OxAppProviders? providers;

  @override
  Widget build(BuildContext context) => OxPageScaffold(
    title: '凭据保险箱',
    children: [OxCredentialsPanel(providers: providers, embedded: false)],
  );
}

class OxCredentialsPanel extends StatelessWidget {
  const OxCredentialsPanel({super.key, this.providers, this.embedded = true});

  final OxAppProviders? providers;
  final bool embedded;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([providers]),
    builder: (context, _) {
      final t = OxThemeScope.of(context);
      final pv = providers;
      final models =
          pv?.providers
              .where((provider) => hasSecret(provider.apiKey))
              .toList() ??
          [];
      final agents =
          pv?.agents
              .where(
                (agent) =>
                    hasSecret(agent.harnessToken) ||
                    hasSecret(agent.harnessKeyPool) ||
                    hasSecret(agent.harnessCustomHeaders),
              )
              .toList() ??
          [];
      final entries = pv?.customVaultEntries ?? [];
      final error = pv?.lastCredentialError;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              if (embedded)
                Expanded(child: Text('凭据保险箱', style: t.typography.label))
              else
                const Spacer(),
              if (pv != null)
                OxButton(
                  label: '添加凭据',
                  icon: Icons.add_rounded,
                  size: OxButtonSize.compact,
                  tone: OxButtonTone.ghost,
                  onPressed: () => _edit(context, pv),
                ),
            ],
          ),
          SizedBox(height: t.spacing.xs),
          if (error != null && error.isNotEmpty) ...[
            OxErrorState(whatHappened: error, howToFix: '可重新填写受影响的凭据'),
            SizedBox(height: t.spacing.sm),
          ],
          OxCard(
            padding: EdgeInsets.zero,
            child: entries.isEmpty && models.isEmpty && agents.isEmpty
                ? const OxListTile(title: '尚未保存任何密钥或凭据', showDivider: false)
                : Column(
                    children: [
                      for (final (index, entry) in entries.indexed)
                        OxListTile(
                          title: entry.name,
                          subtitle: [
                            entry.scope,
                            hasSecret(entry.secret)
                                ? maskSecret(entry.secret)
                                : '待补填',
                          ].join(' · '),
                          leading: const Icon(
                            Icons.lock_outline_rounded,
                            size: 19,
                          ),
                          showChevron: true,
                          showDivider:
                              index + 1 < entries.length ||
                              models.isNotEmpty ||
                              agents.isNotEmpty,
                          onTap: pv == null
                              ? null
                              : () => _showEntry(context, pv, entry),
                        ),
                      for (final (index, provider) in models.indexed)
                        OxListTile(
                          title: provider.name,
                          subtitle: maskSecret(provider.apiKey),
                          subtitleMaxLines: 1,
                          trailing: const OxBadge(label: 'Provider'),
                          showDivider:
                              index + 1 < models.length || agents.isNotEmpty,
                        ),
                      for (final (index, agent) in agents.indexed)
                        OxListTile(
                          title: agent.name,
                          subtitleMaxLines: 1,
                          subtitle: [
                            if (hasSecret(agent.harnessToken))
                              maskSecret(agent.harnessToken),
                            if (hasSecret(agent.harnessKeyPool)) 'Key Pool',
                            if (hasSecret(agent.harnessCustomHeaders)) '自定义请求头',
                          ].join(' · '),
                          trailing: const OxBadge(label: 'Harness'),
                          showDivider: index + 1 < agents.length,
                        ),
                    ],
                  ),
          ),
        ],
      );
    },
  );

  Future<void> _edit(
    BuildContext context,
    OxAppProviders providers, {
    OxCustomVaultEntry? entry,
  }) async {
    var busy = false;
    String? error;
    await OxSheet.show<void>(
      context,
      title: entry == null ? '添加凭据' : '编辑凭据',
      child: OxModalControllers(
        create: () => [
          TextEditingController(text: entry?.name),
          TextEditingController(text: entry?.scope),
          TextEditingController(),
        ],
        builder: (context, fields) => StatefulBuilder(
          builder: (sheet, update) {
            final t = OxThemeScope.of(sheet);
            Future<void> save() async {
              final name = fields[0].text.trim();
              final scope = fields[1].text.trim();
              final input = fields[2].text;
              if (name.isEmpty || (entry == null && input.trim().isEmpty)) {
                update(() => error = '请填写名称和凭据');
                return;
              }
              final now = DateTime.now();
              update(() {
                busy = true;
                error = null;
              });
              String? failure;
              final saved = await providers.saveCustomVaultEntry(
                OxCustomVaultEntry(
                  id: entry?.id ?? 'vault_${now.microsecondsSinceEpoch}',
                  name: name,
                  scope: scope.isEmpty ? '通用凭据' : scope,
                  secret: input.trim().isEmpty ? entry?.secret ?? '' : input,
                  updatedAt: now
                      .toIso8601String()
                      .substring(0, 16)
                      .replaceFirst('T', ' '),
                ),
                expected: entry,
                onFailure: (message) => failure = message,
              );
              if (!sheet.mounted) return;
              if (saved && ModalRoute.of(sheet)?.isCurrent == true) {
                Navigator.of(sheet).pop();
              } else {
                update(() {
                  busy = false;
                  error = failure;
                });
              }
            }

            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                OxTextField(label: '名称', controller: fields[0], enabled: !busy),
                SizedBox(height: t.spacing.sm),
                OxTextField(label: '用途', controller: fields[1], enabled: !busy),
                SizedBox(height: t.spacing.sm),
                OxTextField(
                  label: entry == null ? '密码或密钥' : '替换密码或密钥',
                  hint: entry == null ? null : '留空保留原值',
                  controller: fields[2],
                  obscureText: true,
                  mono: true,
                  enabled: !busy,
                ),
                if (error != null) ...[
                  SizedBox(height: t.spacing.sm),
                  Text(
                    error!,
                    style: t.typography.label.copyWith(color: t.colors.danger),
                  ),
                ],
                SizedBox(height: t.spacing.md),
                OxButton(
                  label: '保存',
                  busy: busy,
                  onPressed: busy ? null : save,
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Future<void> _showEntry(
    BuildContext context,
    OxAppProviders providers,
    OxCustomVaultEntry entry,
  ) async {
    final action = await OxSheet.show<_VaultAction>(
      context,
      title: entry.name,
      child: ListenableBuilder(
        listenable: providers,
        builder: (context, _) {
          final current = providers.currentCustomVaultEntry(entry);
          if (current == null) return const Text('凭据已变更，请重新打开。');
          return _VaultEntrySheet(entry: current, providers: providers);
        },
      ),
    );
    if (!context.mounted || action == null) return;
    if (action == _VaultAction.edit) {
      final current = providers.currentCustomVaultEntry(entry);
      if (current != null) await _edit(context, providers, entry: current);
      return;
    }
    final confirmed = await OxDialog.confirm(
      context,
      title: '删除凭据',
      message: entry.name,
      destructive: true,
      confirmLabel: '删除',
    );
    if (!confirmed || !context.mounted) return;
    final removed = await providers.deleteCustomVaultEntry(entry);
    if (context.mounted) OxToast.show(context, removed ? '凭据已删除' : '删除失败，请重试');
  }
}

enum _VaultAction { edit, delete }

class _VaultEntrySheet extends StatefulWidget {
  const _VaultEntrySheet({required this.entry, required this.providers});

  final OxCustomVaultEntry entry;
  final OxAppProviders providers;

  @override
  State<_VaultEntrySheet> createState() => _VaultEntrySheetState();
}

class _VaultEntrySheetState extends State<_VaultEntrySheet>
    with WidgetsBindingObserver {
  bool _visible = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed && _visible) {
      setState(() => _visible = false);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final entry = widget.entry;
    final hasValue = hasSecret(entry.secret) && !isOxVaultWrapped(entry.secret);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          [
            entry.scope,
            if (entry.updatedAt.isNotEmpty) entry.updatedAt,
          ].join(' · '),
          style: t.typography.label,
        ),
        SizedBox(height: t.spacing.sm),
        OxCard(
          child: Row(
            children: [
              Expanded(
                child: Text(
                  hasValue
                      ? (_visible ? entry.secret : maskSecret(entry.secret))
                      : '待补填',
                  maxLines: _visible ? 6 : 1,
                  overflow: TextOverflow.ellipsis,
                  style: t.typography.mono,
                ),
              ),
              if (hasValue) ...[
                OxIconButton(
                  icon: _visible
                      ? Icons.visibility_off_outlined
                      : Icons.visibility_outlined,
                  semanticLabel: _visible ? '隐藏凭据' : '显示凭据',
                  onPressed: () => setState(() => _visible = !_visible),
                ),
                OxIconButton(
                  icon: Icons.content_copy_rounded,
                  semanticLabel: '复制凭据',
                  onPressed: () async {
                    if (!widget.providers.customVaultEntries.any(
                      (value) => identical(value, entry),
                    )) {
                      OxToast.show(context, '凭据已变更，请重新打开');
                      return;
                    }
                    final copied = await OxPlatformVaultClient.copySecret(
                      entry.secret,
                    );
                    if (context.mounted) {
                      OxToast.show(context, copied ? '已复制' : '复制失败');
                    }
                  },
                ),
              ],
            ],
          ),
        ),
        SizedBox(height: t.spacing.sm),
        OxListTile(
          title: '编辑凭据',
          leading: const Icon(Icons.edit_outlined, size: 18),
          onTap: () => Navigator.of(context).pop(_VaultAction.edit),
        ),
        OxListTile(
          title: '删除凭据',
          leading: Icon(
            Icons.delete_outline_rounded,
            color: t.colors.danger,
            size: 18,
          ),
          destructive: true,
          showDivider: false,
          onTap: () => Navigator.of(context).pop(_VaultAction.delete),
        ),
      ],
    );
  }
}
