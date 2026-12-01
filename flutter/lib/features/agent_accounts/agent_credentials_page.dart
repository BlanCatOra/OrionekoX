import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/agent_accounts/ox_agent_account_models.dart';
import 'package:orionekox/core/services/agent_accounts/ox_agent_accounts_service.dart';
import 'package:orionekox/core/services/agent_accounts/ox_mastodon_client.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

class AgentCredentialsPage extends StatefulWidget {
  const AgentCredentialsPage({
    super.key,
    required this.credentials,
    required this.agentId,
    required this.agentName,
  });

  final OxAgentCredentials credentials;
  final String agentId;
  final String agentName;

  @override
  State<AgentCredentialsPage> createState() => _AgentCredentialsPageState();
}

class _AgentCredentialsPageState extends State<AgentCredentialsPage> {
  late Future<List<OxAgentCredential>> _entries;
  ModalRoute<dynamic>? _route;
  int _scope = 0;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _entries = _load();
    widget.credentials.addListener(_reload);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _route = ModalRoute.of(context);
  }

  @override
  void didUpdateWidget(covariant AgentCredentialsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.credentials != widget.credentials ||
        oldWidget.agentId != widget.agentId) {
      oldWidget.credentials.removeListener(_reload);
      widget.credentials.addListener(_reload);
      _scope++;
      _busy = false;
      _entries = _load();
    }
  }

  @override
  void dispose() {
    widget.credentials.removeListener(_reload);
    super.dispose();
  }

  Future<List<OxAgentCredential>> _load() {
    final agentId = widget.agentId;
    return Future.sync(() => widget.credentials.credentialsFor(agentId)).then(
      (entries) => entries
          .where((entry) => entry.agentId == agentId)
          .toList(growable: false),
    )..ignore();
  }

  void _reload() {
    if (!mounted || _route?.isActive == false) return;
    final entries = _load();
    setState(() {
      _entries = entries;
    });
  }

  Future<void> _refresh() async {
    _reload();
    try {
      await _entries;
    } catch (_) {
      // 页面显示读取结果并提供重试入口。
    }
  }

  Future<void> _run(Future<bool> Function(bool Function()) operation) async {
    if (!mounted || _busy || _route?.isCurrent == false) return;
    final scope = _scope;
    bool ownsPage() => mounted && _scope == scope && _route?.isActive != false;

    setState(() => _busy = true);
    var reload = false;
    try {
      reload = await operation(ownsPage);
    } catch (error) {
      reload = true;
      if (mounted && ownsPage() && _route?.isCurrent != false) {
        OxToast.show(
          context,
          _credentialError(error, '暂时无法更新凭据。请重试。'),
          tone: OxToastTone.error,
        );
      }
    } finally {
      if (ownsPage()) {
        setState(() {
          _busy = false;
          if (reload) _entries = _load();
        });
      }
    }
  }

  Future<void> _edit([OxAgentCredential? credential]) => _run((ownsPage) async {
    await OxSheet.show<void>(
      context,
      title: credential == null ? '添加凭据' : '更新凭据',
      child: _CredentialForm(
        credentials: widget.credentials,
        agentId: widget.agentId,
        ownsPage: ownsPage,
        credential: credential,
      ),
    );
    return true;
  });

  Future<void> _togglePaused(OxAgentCredential credential) => _run((_) async {
    await widget.credentials.setCredentialPaused(
      credential,
      !credential.paused,
    );
    return true;
  });

  Future<void> _revoke(OxAgentCredential credential) => _run((ownsPage) async {
    final confirmed = await OxDialog.confirm(
      context,
      title: '移除凭据？',
      message: credential.platform.supportsPublishing
          ? '「${credential.label}」将从凭据库移除。相关账号需要更换凭据。'
          : '「${credential.label}」将从凭据库移除，账号与草稿会保留。',
      confirmLabel: '确认移除',
      destructive: true,
    );
    if (!confirmed || !ownsPage() || _route?.isCurrent == false) return false;
    await widget.credentials.revokeCredential(credential);
    return true;
  });

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    return FutureBuilder<List<OxAgentCredential>>(
      key: ValueKey(_scope),
      future: _entries,
      builder: (context, snapshot) => OxPageScaffold(
        title: '账号凭据',
        onRefresh: _refresh,
        children: [
          Text(widget.agentName, style: t.typography.sectionTitle),
          SizedBox(height: t.spacing.md),
          if (snapshot.hasError)
            OxErrorState(
              whatHappened: '无法读取账号凭据',
              howToFix: _credentialError(snapshot.error!, '请重试。'),
              onRetry: _reload,
            )
          else if (snapshot.data case final entries?) ...[
            OxButton(
                key: const ValueKey('agent-credentials-add'),
                label: '添加凭据',
                onPressed: _busy ? null : _edit,
            ),
            if (entries.isNotEmpty) ...[
              SizedBox(height: t.spacing.md),
              for (final entry in entries)
                Padding(
                  key: ValueKey('agent-credential-${entry.id}'),
                  padding: EdgeInsets.only(bottom: t.spacing.sm),
                  child: OxCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _CredentialIdentity(
                          credential: entry,
                          showStatus: true,
                        ),
                        SizedBox(height: t.spacing.sm),
                        Wrap(
                          spacing: t.spacing.sm,
                          runSpacing: t.spacing.xs,
                          children: [
                            OxButton(
                              key: ValueKey(
                                'agent-credential-rotate-${entry.id}',
                              ),
                              label: entry.platform.supportsPublishing ? '更新令牌' : '更新凭据',
                              size: OxButtonSize.compact,
                              tone: OxButtonTone.secondary,
                              onPressed: _busy ? null : () => _edit(entry),
                            ),
                            OxButton(
                              key: ValueKey(
                                'agent-credential-pause-${entry.id}',
                              ),
                              label: entry.paused ? '恢复凭据' : '暂停凭据',
                              size: OxButtonSize.compact,
                              tone: OxButtonTone.secondary,
                              onPressed: _busy
                                  ? null
                                  : () => _togglePaused(entry),
                            ),
                            OxButton(
                              key: ValueKey(
                                'agent-credential-revoke-${entry.id}',
                              ),
                              label: '移除凭据',
                              size: OxButtonSize.compact,
                              tone: OxButtonTone.danger,
                              onPressed: _busy ? null : () => _revoke(entry),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ] else
            const OxLoadingState(title: '正在读取社区凭据'),
        ],
      ),
    );
  }
}

class _CredentialIdentity extends StatelessWidget {
  const _CredentialIdentity({
    required this.credential,
    this.showStatus = false,
  });

  final OxAgentCredential credential;
  final bool showStatus;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: t.spacing.sm,
          runSpacing: t.spacing.xs,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(credential.label, style: t.typography.cardTitle),
            if (showStatus)
              OxBadge(
                label: credential.paused ? '已暂停' : '可用',
                tone: credential.paused
                    ? OxBadgeTone.warning
                    : OxBadgeTone.success,
              ),
          ],
        ),
        SizedBox(height: t.spacing.xs),
        if (credential.identity.handle != credential.label)
          Text(credential.identity.handle, style: t.typography.body),
        Text(credential.platform.supportsPublishing ? credential.origin.toString() : credential.platform.labelForOrigin(credential.origin),
          style: t.typography.bodyMuted,
        ),
      ],
    );
  }
}

class _CredentialForm extends StatefulWidget {
  const _CredentialForm({
    required this.credentials,
    required this.agentId,
    required this.ownsPage,
    this.credential,
  });

  final OxAgentCredentials credentials;
  final String agentId;
  final bool Function() ownsPage;
  final OxAgentCredential? credential;

  @override
  State<_CredentialForm> createState() => _CredentialFormState();
}

class _CredentialFormState extends State<_CredentialForm> {
  final _label = TextEditingController();
  final _instance = TextEditingController();
  final _address = TextEditingController();
  final _token = TextEditingController();
  late OxAgentAccountPlatform _platform = widget.credential?.platform ?? OxAgentAccountPlatform.mastodon;
  bool _busy = false;
  String? _labelError;
  String? _instanceError;
  String? _tokenError;
  String? _verificationError;

  @override
  void dispose() {
    _label.dispose();
    _instance.dispose();
    _address.dispose();
    _token.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final route = ModalRoute.of(context);
    bool isCurrent() =>
        mounted && route?.isCurrent != false && widget.ownsPage();
    if (_busy || !isCurrent()) return;

    final credential = widget.credential;
    final label = _label.text.trim();
    final instance = _instance.text.trim();
    final remote = _platform.supportsPublishing;
    final token = remote ? _token.text.trim() : _token.text;
    String? instanceError;
    if (credential == null && remote) {
      try {
        OxMastodonClient.instanceOrigin(instance);
      } on OxAgentAccountException catch (error) {
        instanceError = error.message;
      }
    }
    if (credential == null && _platform == OxAgentAccountPlatform.custom) {
      try {
        OxAgentAccountsService.localOrigin(_platform, address: _address.text);
      } on OxAgentAccountException catch (error) {
        instanceError = error.message;
      }
    }
    setState(() {
      _labelError = credential == null && label.isEmpty ? '请输入凭据别名。' : null;
      _instanceError = instanceError;
      _tokenError = token.trim().isEmpty ? (remote ? '请填写访问令牌。' : '请填写凭据。') : null;
      _verificationError = null;
    });
    if (_labelError != null || _instanceError != null || _tokenError != null) {
      return;
    }

    void checkCurrent() {
      if (!isCurrent()) throw const OxAgentAccountException('凭据验证已取消。');
    }

    FocusScope.of(context).unfocus();
    _token.clear();
    setState(() => _busy = true);
    try {
      final service = widget.credentials;
      if (!remote && service is OxAgentAccountsService) {
        await service.saveLocalCredential(
          agentId: widget.agentId, platform: _platform,
          handle: credential?.identity.handle ?? instance,
          serviceAddress: credential?.origin.toString() ?? _address.text,
          label: credential?.label ?? label, secret: token, replace: credential,
          checkCurrent: checkCurrent,
        );
      } else if (credential == null) {
        await widget.credentials.createMastodonCredential(
          agentId: widget.agentId,
          label: label,
          instance: instance,
          accessToken: token,
          checkCurrent: checkCurrent,
        );
      } else {
        await widget.credentials.rotateMastodonCredential(
          credential,
          token,
          checkCurrent: checkCurrent,
        );
      }
      if (mounted && isCurrent()) Navigator.of(context).pop();
    } catch (error) {
      if (!isCurrent()) return;
      final message = _credentialError(error, remote ? '暂时无法验证访问令牌。' : '无法保存凭据。');
      setState(() {
        _verificationError =
            message.replaceAll(token, '••••••••');
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final credential = widget.credential;
    final remote = _platform.supportsPublishing;
    return PopScope<void>(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) _token.clear();
      },
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (credential == null) ...[
            if (widget.credentials is OxAgentAccountsService) ...[
              OxSelectField(
                label: '平台',
                options: {for (final value in OxAgentAccountPlatform.values) value.name: value.label},
                value: _platform.name,
                searchHint: '搜索平台',
                onChanged: _busy ? null : (id) => setState(() {
                  _platform = OxAgentAccountPlatform.values.byName(id);
                  _instance.clear();
                  _address.clear();
                  _instanceError = null;
                  _token.clear();
                  _tokenError = null;
                  _verificationError = null;
                }),
              ),
              SizedBox(height: t.spacing.md),
            ],
            OxTextField(
              key: const ValueKey('agent-credential-label'),
              label: '凭据别名',
              controller: _label,
              enabled: !_busy,
              errorText: _labelError,
            ),
            SizedBox(height: t.spacing.md),
            if (_platform == OxAgentAccountPlatform.custom) ...[
              OxTextField(
                label: '网站地址',
                controller: _address,
                enabled: !_busy,
                keyboardType: TextInputType.url,
                errorText: _instanceError,
              ),
              SizedBox(height: t.spacing.md),
            ],
            OxTextField(
              key: const ValueKey('agent-credential-instance'),
              label: remote ? '实例地址（HTTPS）' : '账号标识',
              hint: remote ? 'https://social.example' : null,
              controller: _instance,
              enabled: !_busy,
              keyboardType: remote ? TextInputType.url : TextInputType.text,
              errorText: remote ? _instanceError : null,
            ),
          ] else
            _CredentialIdentity(credential: credential),
          SizedBox(height: t.spacing.md),
          OxTextField(
            key: const ValueKey('agent-credential-token'),
            label: remote ? '访问令牌' : '密码或 API Key',
            controller: _token,
            obscureText: true,
            showPasswordToggle: false,
            mono: true,
            enabled: !_busy,
            textInputAction: TextInputAction.done,
            errorText: _tokenError,
          ),
          if (credential == null && remote) ...[
            SizedBox(height: t.spacing.xs),
            Text('在 Mastodon 的「设置 → 开发」获取令牌。', style: t.typography.bodyMuted),
          ],
          if (_verificationError case final error?) ...[
            SizedBox(height: t.spacing.md),
            OxStatusBanner(
              title: remote ? '验证失败' : '保存失败',
              message: error,
              tone: OxStatusTone.error,
            ),
          ],
          SizedBox(height: t.spacing.md),
          Wrap(
            alignment: WrapAlignment.end,
            spacing: t.spacing.sm,
            runSpacing: t.spacing.xs,
            children: [
              OxButton(
                label: '取消',
                tone: OxButtonTone.secondary,
                onPressed: () => Navigator.of(context).pop(),
              ),
              OxButton(
                key: const ValueKey('agent-credential-submit'),
                label: remote ? (credential == null ? '验证并保存' : '验证并更新') : '保存凭据',
                onPressed: _submit,
                busy: _busy,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

String _credentialError(Object error, String fallback) =>
    error is OxAgentAccountException ? error.message : fallback;
