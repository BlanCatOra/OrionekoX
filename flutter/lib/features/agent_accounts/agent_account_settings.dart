part of 'agent_accounts_page.dart';

typedef _AccountPermissions = ({bool read, bool drafts, bool workflow});
typedef _CredentialRequest = ({
  String agentName,
  String sessionId,
  OxCredentialPurpose purpose,
  Listenable? changes,
});

_AccountPermissions _permissionsOf(OxAgentAccount? account) => (
  read: account?.allowRead ?? false,
  drafts: account?.allowDrafts ?? false,
  workflow: account?.allowAutomation ?? false,
);

enum _CredentialSource {
  account('使用已连接账号', 'mastodon-use-connected-account'),
  saved('使用已有凭据', 'mastodon-use-saved-credential'),
  manual('输入访问令牌', 'mastodon-use-access-token');

  const _CredentialSource(this.label, this.key);

  final String label;
  final String key;
}

String _credentialAction(OxAgentAccount account) =>
    account.credentialId == null ? '更新访问令牌' : '更换凭据';

Future<OxAgentAccount?> showOxCredentialRequestSheet(
  BuildContext context, {
  required OxAgentAccountsService accounts,
  required String agentId,
  required String agentName,
  required String sessionId,
  required OxCredentialPurpose purpose,
  required bool Function() stillCurrent,
  Listenable? requestChanges,
}) async {
  bool ownsRequest() => context.mounted && stillCurrent();
  if (!ownsRequest()) return null;
  final account = await OxSheet.show<OxAgentAccount>(
    context,
    title: '授权 Mastodon',
    child: _ConnectionForm(
      accounts: accounts,
      agentId: agentId,
      ownsPage: ownsRequest,
      request: (
        agentName: agentName,
        sessionId: sessionId,
        purpose: purpose,
        changes: requestChanges,
      ),
    ),
  );
  return ownsRequest() &&
          account != null &&
          account.agentId == agentId &&
          purpose.allows(account)
      ? account
      : null;
}

Future<OxAgentAccount?> _showConnectionForm(
  BuildContext context, {
  required OxAgentAccounts accounts,
  required String agentId,
  required bool Function() ownsPage,
  OxAgentAccount? replace,
}) => OxSheet.show<OxAgentAccount>(
  context,
  title: replace == null ? '添加 Mastodon 账号' : _credentialAction(replace),
  child: _ConnectionForm(
    accounts: accounts,
    agentId: agentId,
    ownsPage: ownsPage,
    replace: replace,
  ),
);

class _ConnectionForm extends StatefulWidget {
  const _ConnectionForm({
    required this.accounts,
    required this.agentId,
    required this.ownsPage,
    this.replace,
    this.request,
  });

  final OxAgentAccounts accounts;
  final String agentId;
  final bool Function() ownsPage;
  final OxAgentAccount? replace;
  final _CredentialRequest? request;

  @override
  State<_ConnectionForm> createState() => _ConnectionFormState();
}

class _ConnectionFormState extends State<_ConnectionForm> {
  final _instance = TextEditingController();
  final _label = TextEditingController();
  final _token = TextEditingController();
  late _AccountPermissions _permissions = switch (widget.request?.purpose) {
    OxCredentialPurpose.readHome => (
      read: true,
      drafts: false,
      workflow: false,
    ),
    OxCredentialPurpose.draft => (read: false, drafts: true, workflow: false),
    null => _permissionsOf(widget.replace),
  };
  late final OxAgentCredentials? _credentials = _credentialsOf(widget.accounts);
  late _CredentialSource _source;
  Future<List<OxAgentCredential>>? _savedCredentials;
  Future<List<OxAgentAccount>>? _authorizedAccounts;
  String? _selectedCredentialId;
  String? _selectedAccountId;
  ModalRoute<dynamic>? _route;
  bool _expired = false;
  bool _busy = false;
  String? _instanceError;
  String? _tokenError;
  String? _connectionError;

  bool get _usesSaved => _source == _CredentialSource.saved;
  bool get _usesAccount => _source == _CredentialSource.account;
  bool get _ownsSheet => mounted && !_expired && widget.ownsPage();

  @override
  void initState() {
    super.initState();
    _selectedCredentialId = widget.replace?.credentialId;
    _source = widget.request != null
        ? _CredentialSource.account
        : _credentials != null && _selectedCredentialId != null
        ? _CredentialSource.saved
        : _CredentialSource.manual;
    _readSource();
    _credentials?.addListener(_reloadSource);
    widget.request?.changes?.addListener(_requestChanged);
    _requestChanged();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _route = ModalRoute.of(context);
  }

  @override
  void dispose() {
    _credentials?.removeListener(_reloadSource);
    widget.request?.changes?.removeListener(_requestChanged);
    _instance.dispose();
    _label.dispose();
    _token.dispose();
    super.dispose();
  }

  void _requestChanged() {
    if (!mounted || widget.request == null || _expired) return;
    if (widget.ownsPage() || _expired) return;
    _expired = true;
    final binding = WidgetsBinding.instance;
    binding.addPostFrameCallback((_) {
      if (!mounted) return;
      _token.clear();
      final route = _route;
      final navigator = route?.navigator;
      if (route == null || navigator == null || !route.isActive) return;
      if (route.isCurrent) {
        navigator.pop<OxAgentAccount>();
      } else {
        navigator.removeRoute(route);
      }
    });
    binding.ensureVisualUpdate();
  }

  Future<List<OxAgentCredential>> _loadSavedCredentials() async {
    final agentId = widget.agentId;
    final replace = widget.replace;
    final entries = await _credentials!.credentialsFor(agentId);
    return [
      for (final entry in entries)
        if (entry.agentId == agentId &&
            entry.platform == OxAgentAccountPlatform.mastodon &&
            !entry.paused &&
            (replace == null ||
                (entry.origin == replace.origin &&
                    entry.identity.remoteId == replace.identity.remoteId)))
          entry,
    ];
  }

  Future<List<OxAgentAccount>> _loadAuthorizedAccounts() async {
    final result = await widget.accounts.dashboard(widget.agentId);
    return [
      for (final account in result.accounts)
        if (account.agentId == widget.agentId &&
            widget.request!.purpose.allows(account))
          account,
    ];
  }

  void _readSource() {
    if (_usesSaved) _savedCredentials = _loadSavedCredentials()..ignore();
    if (_usesAccount) _authorizedAccounts = _loadAuthorizedAccounts()..ignore();
  }

  void _reloadSource() {
    if (!_ownsSheet || (!_usesSaved && !_usesAccount)) return;
    setState(_readSource);
  }

  void _changeSource(_CredentialSource source) {
    if (_busy || !_ownsSheet || _source == source) return;
    FocusScope.of(context).unfocus();
    _token.clear();
    setState(() {
      _source = source;
      _instanceError = null;
      _tokenError = null;
      _connectionError = null;
      _readSource();
    });
  }

  Future<void> _pickCredential(List<OxAgentCredential> options) async {
    final route = ModalRoute.of(context);
    if (_busy || !_ownsSheet || route?.isCurrent == false) return;
    FocusScope.of(context).unfocus();
    final selected = await OxSheet.show<OxAgentCredential>(
      context,
      title: '选择已有凭据',
      child: Builder(
        builder: (context) => _credentialRows(
          options,
          onSelect: (entry) => Navigator.of(context).pop(entry),
        ),
      ),
    );
    if (selected == null || !_ownsSheet || route?.isCurrent == false) {
      return;
    }
    setState(() {
      _selectedCredentialId = selected.id;
      _connectionError = null;
    });
  }

  bool _validateManualInput(String instance, String token) {
    final origin = Uri.tryParse(instance);
    final validOrigin =
        origin != null &&
        origin.scheme == 'https' &&
        origin.host.isNotEmpty &&
        origin.userInfo.isEmpty &&
        !origin.hasQuery &&
        !origin.hasFragment &&
        (origin.path.isEmpty || origin.path == '/');
    setState(() {
      _instanceError = validOrigin ? null : '请输入以 https:// 开头的实例地址。';
      _tokenError = token.isEmpty ? '请粘贴访问令牌。' : null;
      _connectionError = null;
    });
    return validOrigin && token.isNotEmpty;
  }

  Future<OxAgentAccount> _connectManually({
    required String instance,
    required String label,
    required String token,
    required void Function() checkCurrent,
  }) {
    if (widget.request case final request?) {
      final accounts = widget.accounts as OxAgentAccountsService;
      return accounts.connectAndSaveMastodonCredential(
        agentId: widget.agentId,
        sessionId: request.sessionId,
        instance: instance,
        label: label,
        accessToken: token,
        allowRead: _permissions.read,
        allowDrafts: _permissions.drafts,
        checkCurrent: checkCurrent,
      );
    }
    return widget.accounts.connect(
      agentId: widget.agentId,
      instance: instance,
      label: label,
      accessToken: token,
      allowRead: _permissions.read,
      allowDrafts: _permissions.drafts,
      allowAutomation: _permissions.workflow,
      replace: widget.replace,
      checkCurrent: checkCurrent,
    );
  }

  Future<void> _submit(
    OxAgentCredential? credential,
    OxAgentAccount? connected,
  ) async {
    if (_busy ||
        (_usesSaved && credential == null) ||
        (_usesAccount && connected == null)) {
      return;
    }
    final route = ModalRoute.of(context);
    bool isCurrent() => _ownsSheet && route?.isCurrent != false;
    void checkCurrent() {
      if (!isCurrent()) {
        _requestChanged();
        throw const OxAgentAccountException('连接已取消。');
      }
    }

    if (!isCurrent()) {
      _requestChanged();
      return;
    }
    final replace = widget.replace;
    final instance = replace?.origin.toString() ?? _instance.text.trim();
    final token = _source == _CredentialSource.manual
        ? _token.text.trim()
        : null;
    if (token != null && !_validateManualInput(instance, token)) return;
    final label = replace?.label ?? _label.text.trim();
    FocusScope.of(context).unfocus();
    _token.clear();
    setState(() {
      _busy = true;
      _connectionError = null;
    });
    try {
      final OxAgentAccount account;
      if (connected != null) {
        final rows = await _loadAuthorizedAccounts();
        checkCurrent();
        final current = rows
            .where(
              (row) =>
                  row.id == connected.id && row.revision == connected.revision,
            )
            .firstOrNull;
        if (current == null) throw const OxAgentAccountException('所选账号的授权已变更。');
        account = current;
      } else {
        account = token != null
            ? await _connectManually(
                instance: instance,
                label: label,
                token: token,
                checkCurrent: checkCurrent,
              )
            : await _credentials!.connectWithCredential(
                agentId: widget.agentId,
                credential: credential!,
                label: label,
                allowRead: _permissions.read,
                allowDrafts: _permissions.drafts,
                allowAutomation: _permissions.workflow,
                replace: replace,
                checkCurrent: checkCurrent,
              );
      }
      if (!mounted) return;
      checkCurrent();
      Navigator.of(context).pop(account);
    } catch (error) {
      if (!isCurrent()) {
        _requestChanged();
        return;
      }
      setState(() {
        if (_usesAccount) {
          _connectionError = '所选账号当前不可用，请重新选择。';
          _selectedAccountId = null;
          _readSource();
        } else if (token == null) {
          const fallback = '暂时无法使用所选凭据。请重试，或输入访问令牌。';
          _connectionError = widget.request == null
              ? _accountError(error, fallback)
              : fallback;
          _readSource();
        } else {
          const fallback = '暂时无法验证访问令牌。';
          final message = widget.request == null
              ? _accountError(error, fallback)
              : fallback;
          _connectionError =
              '${message.replaceAll(token, '••••••••')} 请重新粘贴令牌后重试。';
        }
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => _usesAccount
      ? FutureBuilder<List<OxAgentAccount>>(
          future: _authorizedAccounts,
          builder: (context, accounts) => _buildForm(
            context,
            const AsyncSnapshot.nothing(),
            accounts: accounts,
          ),
        )
      : FutureBuilder<List<OxAgentCredential>>(
          future: _usesSaved ? _savedCredentials : null,
          builder: _buildForm,
        );

  Widget _buildForm(
    BuildContext context,
    AsyncSnapshot<List<OxAgentCredential>> snapshot, {
    AsyncSnapshot<List<OxAgentAccount>> accounts =
        const AsyncSnapshot.nothing(),
  }) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;
    final replace = widget.replace;
    final request = widget.request;
    final options = snapshot.connectionState == ConnectionState.done
        ? snapshot.data
        : null;
    final selected = options
        ?.where((entry) => entry.id == _selectedCredentialId)
        .firstOrNull;
    final eligible = accounts.connectionState == ConnectionState.done
        ? accounts.data
        : null;
    final connected = eligible
        ?.where((entry) => entry.id == _selectedAccountId)
        .firstOrNull;
    final submitLabel = request != null
        ? (_usesAccount ? '使用此账号' : '授权')
        : replace == null
        ? '验证并连接'
        : '验证并更新';
    return PopScope<OxAgentAccount>(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) _token.clear();
      },
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (request != null) ...[
            OxAuthorizationCard(
              label: request.agentName,
              statusLabel: request.purpose.label,
              statusIcon: Icons.lock_outline_rounded,
              detail: request.purpose == OxCredentialPurpose.draft
                  ? '草稿由你确认后发布。'
                  : '',
            ),
            SizedBox(height: sp.md),
          ],
          if (replace != null) ...[
            _AccountIdentity(account: replace),
            SizedBox(height: sp.lg),
          ],
          if (_credentials != null) ...[
            Wrap(
              spacing: sp.sm,
              runSpacing: sp.xs,
              children: [
                for (final source in _CredentialSource.values)
                  if (request != null || source != _CredentialSource.account)
                    Semantics(
                      selected: _source == source,
                      child: OxButton(
                        key: ValueKey(source.key),
                        label: source.label,
                        size: OxButtonSize.compact,
                        tone: _source == source
                            ? OxButtonTone.tintedCapsule
                            : OxButtonTone.secondary,
                        onPressed: _busy ? null : () => _changeSource(source),
                      ),
                    ),
              ],
            ),
            SizedBox(height: sp.md),
          ],
          if (_usesAccount)
            _authorizedAccountField(context, accounts, eligible)
          else if (_usesSaved)
            _savedCredentialField(context, snapshot, options, selected)
          else if (replace == null)
            OxTextField(
              label: '实例地址（HTTPS）',
              hint: 'https://social.example',
              controller: _instance,
              keyboardType: TextInputType.url,
              errorText: _instanceError,
              enabled: !_busy,
            ),
          if (replace == null && !_usesAccount) ...[
            SizedBox(height: sp.md),
            OxTextField(label: '账号别名（选填）', controller: _label, enabled: !_busy),
            if (request == null) ...[
              SizedBox(height: sp.lg),
              const OxSectionHeader(title: 'Agent 授权'),
              _PermissionSwitches(
                permissions: _permissions,
                onChanged: _busy
                    ? null
                    : (value) => setState(() => _permissions = value),
              ),
            ],
          ],
          if (_source == _CredentialSource.manual) ...[
            if (replace == null) SizedBox(height: sp.lg),
            Text(
              '在 Mastodon 的「设置 → 开发」创建应用，按下列权限生成访问令牌。',
              style: t.typography.bodyMuted,
            ),
            SizedBox(height: sp.xs),
            _TokenScopes(permissions: _permissions),
            SizedBox(height: sp.md),
            OxTextField(
              key: const ValueKey('mastodon-access-token'),
              label: '访问令牌',
              hint: '粘贴访问令牌',
              helperText: request == null ? null : '令牌将加密保存到凭据库。',
              controller: _token,
              obscureText: true,
              showPasswordToggle: false,
              mono: true,
              enabled: !_busy,
              textInputAction: TextInputAction.done,
              errorText: _tokenError,
            ),
          ],
          if (_connectionError case final error?) ...[
            SizedBox(height: sp.md),
            OxStatusBanner(
              title: _usesAccount
                  ? '未能使用账号'
                  : _usesSaved
                  ? '未能绑定凭据'
                  : '验证失败',
              message: error,
              tone: OxStatusTone.error,
            ),
          ],
          SizedBox(height: sp.md),
          Wrap(
            alignment: WrapAlignment.end,
            spacing: sp.sm,
            runSpacing: sp.sm,
            children: [
              OxButton(
                label: '取消',
                tone: OxButtonTone.secondary,
                onPressed: () => Navigator.of(context).pop(),
              ),
              OxButton(
                label: submitLabel,
                onPressed:
                    (_usesSaved && selected == null) ||
                        (_usesAccount && connected == null)
                    ? null
                    : () => _submit(selected, connected),
                busy: _busy,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _authorizedAccountField(
    BuildContext context,
    AsyncSnapshot<List<OxAgentAccount>> snapshot,
    List<OxAgentAccount>? eligible,
  ) {
    if (snapshot.connectionState == ConnectionState.done && snapshot.hasError) {
      return OxStatusBanner(
        title: '无法读取账号',
        message: '请重试，或选择其他授权方式。',
        tone: OxStatusTone.error,
        actionLabel: '重试',
        onAction: _reloadSource,
      );
    }
    if (eligible == null) {
      return Text(
        '正在读取账号',
        style: OxThemeScope.of(context).typography.bodyMuted,
      );
    }
    if (eligible.isEmpty) {
      return const OxStatusBanner(
        title: '暂无符合本次授权的账号',
        message: '可使用已有凭据，或输入访问令牌。',
      );
    }
    return OxCard(
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          for (final (index, account) in eligible.indexed)
            OxListTile(
              key: ValueKey('mastodon-request-account-${account.id}'),
              title: _accountName(account),
              subtitle:
                  '${account.identity.handle} · ${account.origin.authority}',
              subtitleMaxLines: null,
              leading: const Icon(Icons.account_circle_outlined),
              selected: account.id == _selectedAccountId,
              showDivider: index < eligible.length - 1,
              onTap: _busy
                  ? null
                  : () {
                      if (!_ownsSheet) return;
                      setState(() {
                        _selectedAccountId = account.id;
                        _connectionError = null;
                      });
                    },
            ),
        ],
      ),
    );
  }

  Widget _savedCredentialField(
    BuildContext context,
    AsyncSnapshot<List<OxAgentCredential>> snapshot,
    List<OxAgentCredential>? options,
    OxAgentCredential? selected,
  ) {
    if (snapshot.connectionState == ConnectionState.done && snapshot.hasError) {
      return OxStatusBanner(
        title: '无法读取凭据',
        message: '请重试，或输入访问令牌。',
        tone: OxStatusTone.error,
        actionLabel: '重试',
        onAction: _reloadSource,
      );
    }
    if (options == null) {
      return Text(
        '正在读取凭据',
        style: OxThemeScope.of(context).typography.bodyMuted,
      );
    }
    if (options.isEmpty) {
      return OxStatusBanner(
        title: widget.replace == null ? '暂无可用凭据' : '暂无匹配的凭据',
        message: '请在凭据库检查凭据，或输入访问令牌。',
      );
    }
    if (widget.request != null) {
      return _credentialRows(
        options,
        onSelect: (entry) {
          if (!_ownsSheet) return;
          setState(() {
            _selectedCredentialId = entry.id;
            _connectionError = null;
          });
        },
      );
    }
    return OxCard(
      padding: EdgeInsets.zero,
      child: OxListTile(
        key: const ValueKey('mastodon-select-credential'),
        title: '选择凭据',
        subtitle: selected == null
            ? (_selectedCredentialId == null ? null : '已选凭据不可用')
            : '${selected.label} · ${_credentialIdentity(selected)}',
        leading: const Icon(Icons.key_outlined),
        showDivider: false,
        showChevron: true,
        onTap: _busy ? null : () => _pickCredential(options),
      ),
    );
  }

  Widget _credentialRows(
    List<OxAgentCredential> options, {
    required ValueChanged<OxAgentCredential> onSelect,
  }) => OxCard(
    padding: EdgeInsets.zero,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (index, entry) in options.indexed)
          OxListTile(
            key: ValueKey('mastodon-credential-${entry.id}'),
            title: entry.label,
            subtitle: _credentialIdentity(entry),
            leading: const Icon(Icons.key_outlined),
            selected: entry.id == _selectedCredentialId,
            showDivider: index < options.length - 1,
            onTap: _busy ? null : () => onSelect(entry),
          ),
      ],
    ),
  );
}

String _credentialIdentity(OxAgentCredential credential) =>
    '${credential.identity.handle} · ${credential.origin.authority}';

class _TokenScopes extends StatelessWidget {
  const _TokenScopes({required this.permissions});

  final _AccountPermissions permissions;

  @override
  Widget build(BuildContext context) {
    final style = OxThemeScope.of(context).typography.body;
    return Text(
      [
        '验证账号需 profile 或 read:accounts',
        if (permissions.read) '阅读关注流需 read:statuses',
        if (permissions.drafts) '确认发布需 write:statuses',
      ].join('\n'),
      style: style,
    );
  }
}

class _PermissionSwitches extends StatelessWidget {
  const _PermissionSwitches({required this.permissions, this.onChanged, this.local = false});

  final _AccountPermissions permissions;
  final ValueChanged<_AccountPermissions>? onChanged;
  final bool local;

  @override
  Widget build(BuildContext context) {
    final change = onChanged;
    return OxCard(
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          if (!local) _PermissionSwitch(
            label: '阅读关注流',
            description: '读取关注流内公开和未列出的帖子。',
            value: permissions.read,
            onChanged: change == null
                ? null
                : (read) => change((
                    read: read,
                    drafts: permissions.drafts,
                    workflow: permissions.workflow,
                  )),
          ),
          _PermissionSwitch(
            label: '起草帖子',
            description: local ? '草稿保存在此账号下。' : '草稿由你确认并发布。',
            value: permissions.drafts,
            onChanged: change == null
                ? null
                : (drafts) => change((
                    read: permissions.read,
                    drafts: drafts,
                    workflow: permissions.workflow,
                  )),
          ),
          _PermissionSwitch(
            label: '工作流使用',
            description: '工作流可使用此账号已开启的授权。',
            value: permissions.workflow,
            showDivider: false,
            onChanged: change == null
                ? null
                : (workflow) => change((
                    read: permissions.read,
                    drafts: permissions.drafts,
                    workflow: workflow,
                  )),
          ),
        ],
      ),
    );
  }
}

class _PermissionSwitch extends StatelessWidget {
  const _PermissionSwitch({
    required this.label,
    required this.description,
    required this.value,
    this.onChanged,
    this.showDivider = true,
  });

  final String label;
  final String description;
  final bool value;
  final ValueChanged<bool>? onChanged;
  final bool showDivider;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;
    return Column(
      children: [
        Padding(
          padding: EdgeInsets.symmetric(horizontal: sp.md, vertical: sp.sm),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label, style: t.typography.body),
                    SizedBox(height: sp.xs),
                    Text(description, style: t.typography.bodyMuted),
                  ],
                ),
              ),
              SizedBox(width: sp.sm),
              OxSwitch(
                value: value,
                onChanged: onChanged,
                semanticLabel: label,
              ),
            ],
          ),
        ),
        if (showDivider) Divider(height: 1, color: t.colors.borderSubtle),
      ],
    );
  }
}

class _AccountSettingsPage extends StatefulWidget {
  const _AccountSettingsPage({
    required this.accounts,
    required this.account,
    required this.ownsPage,
  });

  final OxAgentAccounts accounts;
  final OxAgentAccount account;
  final bool Function() ownsPage;

  @override
  State<_AccountSettingsPage> createState() => _AccountSettingsPageState();
}

class _AccountSettingsPageState extends State<_AccountSettingsPage> {
  late OxAgentAccount _account = widget.account;
  late _AccountPermissions _permissions = _permissionsOf(widget.account);
  bool _busy = false;
  String? _error;

  Future<void> _editCredential() async {
    if (_busy ||
        !widget.ownsPage() ||
        ModalRoute.isCurrentOf(context) == false) {
      return;
    }
    final service = widget.accounts;
    final updated = service is OxAgentAccountsService && !_account.platform.supportsPublishing
        ? await _showLocalAccountForm(context, service: service, platform: _account.platform,
            agentId: _account.agentId, ownsPage: () => mounted && widget.ownsPage(), account: _account,
          )
        : await _showConnectionForm(
      context,
      accounts: widget.accounts,
      agentId: _account.agentId,
      replace: _account,
      ownsPage: () => mounted && widget.ownsPage(),
    );
    if (updated == null || !mounted || !widget.ownsPage()) return;
    setState(() {
      _account = updated;
      _error = null;
    });
    OxToast.show(
      context,
      !updated.platform.supportsPublishing ? '已更新账号。' :
      updated.credentialId == null ? '已更新访问令牌。' : '已绑定凭据。',
      tone: OxToastTone.success,
    );
  }

  Future<void> _run(Future<bool> Function() operation, String success) async {
    if (_busy || !widget.ownsPage()) return;
    final route = ModalRoute.of(context);
    if (route?.isCurrent == false) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final changed = await operation();
      if (!mounted ||
          !widget.ownsPage() ||
          route?.isCurrent == false ||
          !changed) {
        return;
      }
      OxToast.show(context, success, tone: OxToastTone.success);
      Navigator.of(context).pop();
    } catch (error) {
      if (!mounted || !widget.ownsPage()) return;
      setState(() => _error = _accountError(error, '暂时无法更新账号。请重试。'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _savePermissions() => _run(() async {
    await widget.accounts.updatePermissions(
      _account,
      allowRead: _permissions.read,
      allowDrafts: _permissions.drafts,
      allowAutomation: _permissions.workflow,
    );
    return true;
  }, '已保存授权。');

  Future<void> _togglePaused() => _run(() async {
    await widget.accounts.setPaused(_account, !_account.paused);
    return true;
  }, _account.paused ? '已恢复账号。' : '已暂停账号。');

  Future<void> _remove() => _run(() async {
    final route = ModalRoute.of(context);
    final authorized = await OxDialog.confirm(
      context,
      title: '移除账号？',
      message: '将从此 Agent 移除 ${_accountName(_account)} 的连接。草稿和活动可继续查看。',
      confirmLabel: '移除账号',
      destructive: true,
    );
    if (!authorized ||
        !mounted ||
        !widget.ownsPage() ||
        route?.isCurrent == false) {
      return false;
    }
    await widget.accounts.revoke(_account);
    return true;
  }, '已移除账号。');

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;
    final pauseAction = _account.paused ? '恢复账号' : '暂停账号';
    final local = !_account.platform.supportsPublishing;
    return PopScope<void>(
      canPop: !_busy,
      child: OxPageScaffold(
        title: '账号设置',
        children: [
          OxCard(child: _AccountIdentity(account: _account, showStatus: true)),
          if (!_account.credentialAvailable) ...[
            SizedBox(height: sp.sm),
            Text('请在凭据库恢复凭据，或更换账号凭据。', style: t.typography.bodyMuted),
          ],
          if (_error case final error?) ...[
            SizedBox(height: sp.md),
            OxStatusBanner(
              title: '操作未完成',
              message: error,
              tone: OxStatusTone.error,
            ),
          ],
          SizedBox(height: sp.lg),
          const OxSectionHeader(title: 'Agent 授权'),
          _PermissionSwitches(
            permissions: _permissions,
            local: local,
            onChanged: _busy
                ? null
                : (value) => setState(() => _permissions = value),
          ),
          SizedBox(height: sp.sm),
          OxButton(
            label: '保存授权',
            onPressed: _busy || _permissions == _permissionsOf(_account)
                ? null
                : _savePermissions,
          ),
          SizedBox(height: sp.lg),
          OxSectionHeader(title: local ? '账号管理' : '连接管理'),
          OxCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                if (local)
                  OxListTile(
                    title: '打开网站',
                    subtitle: _account.origin.host,
                    leading: const Icon(Icons.open_in_new_rounded),
                    onTap: _busy ? null : () async {
                      try {
                        if (await launchUrl(
                          _account.origin,
                          mode: LaunchMode.externalApplication,
                        )) return;
                      } on PlatformException {
                        // 系统可能没有可处理 HTTPS 链接的应用。
                      }
                      if (context.mounted) {
                        OxToast.show(context, '无法打开网站');
                      }
                    },
                  ),
                OxListTile(
                  key: const ValueKey('mastodon-edit-credential'),
                  title: local ? '关联凭据' : _credentialAction(_account),
                  subtitle: _account.credentialLabel ?? (local ? '未关联' : '••••••••'),
                  leading: const Icon(Icons.key_outlined),
                  showChevron: true,
                  onTap: _busy ? null : _editCredential,
                ),
                OxListTile(
                  title: pauseAction,
                  leading: Icon(
                    _account.paused
                        ? Icons.play_arrow_rounded
                        : Icons.pause_rounded,
                  ),
                  onTap: _busy ? null : _togglePaused,
                ),
                OxListTile(
                  title: '移除账号',
                  leading: const Icon(Icons.link_off_rounded),
                  showDivider: false,
                  destructive: true,
                  onTap: _busy ? null : _remove,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _AccountIdentity extends StatelessWidget {
  const _AccountIdentity({required this.account, this.showStatus = false});

  final OxAgentAccount account;
  final bool showStatus;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final name = _accountName(account);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: t.spacing.sm,
          runSpacing: t.spacing.xs,
          children: [
            Text(name, style: t.typography.cardTitle),
            if (showStatus)
              OxBadge(
                label: _accountStatus(account),
                tone: account.paused || !account.credentialAvailable
                    ? OxBadgeTone.warning
                    : OxBadgeTone.success,
              ),
            if (showStatus && account.paused && !account.credentialAvailable)
              const OxBadge(
                label: _credentialUnavailable,
                tone: OxBadgeTone.warning,
              ),
          ],
        ),
        SizedBox(height: t.spacing.xs),
        if (account.identity.handle != name)
          Text(account.identity.handle, style: t.typography.body),
        SelectableText(
          account.origin.toString(),
          style: t.typography.bodyMuted,
        ),
      ],
    );
  }
}
