part of 'agent_accounts_page.dart';

typedef _AccountPermissions = ({bool read, bool drafts, bool workflow});

_AccountPermissions _permissionsOf(OxAgentAccount? account) => (
  read: account?.allowRead ?? false,
  drafts: account?.allowDrafts ?? false,
  workflow: account?.allowAutomation ?? false,
);

Future<OxAgentAccount?> _showConnectionForm(
  BuildContext context, {
  required OxAgentAccounts accounts,
  required String agentId,
  required bool Function() ownsPage,
  OxAgentAccount? replace,
}) => OxSheet.show<OxAgentAccount>(
  context,
  title: replace == null ? '添加 Mastodon 账号' : '更新访问令牌',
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
  });

  final OxAgentAccounts accounts;
  final String agentId;
  final bool Function() ownsPage;
  final OxAgentAccount? replace;

  @override
  State<_ConnectionForm> createState() => _ConnectionFormState();
}

class _ConnectionFormState extends State<_ConnectionForm> {
  final _instance = TextEditingController();
  final _label = TextEditingController();
  final _token = TextEditingController();
  late _AccountPermissions _permissions = _permissionsOf(widget.replace);
  bool _busy = false;
  String? _instanceError;
  String? _tokenError;
  String? _connectionError;

  @override
  void dispose() {
    _instance.dispose();
    _label.dispose();
    _token.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy || !widget.ownsPage()) return;
    final replace = widget.replace;
    final instance = replace?.origin.toString() ?? _instance.text.trim();
    final origin = Uri.tryParse(instance);
    final token = _token.text.trim();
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
    if (!validOrigin || token.isEmpty) return;

    final route = ModalRoute.of(context);
    bool isCurrent() =>
        mounted && widget.ownsPage() && route?.isCurrent != false;
    void checkCurrent() {
      if (!isCurrent()) throw const OxAgentAccountException('连接已取消。');
    }

    FocusScope.of(context).unfocus();
    _token.clear();
    setState(() => _busy = true);
    try {
      final account = await widget.accounts.connect(
        agentId: widget.agentId,
        instance: instance,
        label: replace?.label ?? _label.text.trim(),
        accessToken: token,
        allowRead: _permissions.read,
        allowDrafts: _permissions.drafts,
        allowAutomation: _permissions.workflow,
        replace: replace,
        checkCurrent: checkCurrent,
      );
      if (mounted && isCurrent()) Navigator.of(context).pop(account);
    } catch (error) {
      if (!isCurrent()) return;
      final message = _accountError(error, '暂时无法验证访问令牌。');
      setState(() {
        _connectionError =
            '${message.replaceAll(token, '••••••••')} 请重新粘贴令牌后重试。';
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;
    final replace = widget.replace;
    final submitLabel = replace == null ? '验证并连接' : '验证并更新';
    return PopScope<OxAgentAccount>(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) _token.clear();
      },
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (replace == null) ...[
            OxTextField(
              label: '实例地址（HTTPS）',
              hint: 'https://social.example',
              controller: _instance,
              keyboardType: TextInputType.url,
              errorText: _instanceError,
              enabled: !_busy,
            ),
            SizedBox(height: sp.md),
            OxTextField(label: '账号别名（选填）', controller: _label, enabled: !_busy),
            SizedBox(height: sp.lg),
            const OxSectionHeader(title: 'Agent 授权'),
            _PermissionSwitches(
              permissions: _permissions,
              onChanged: _busy
                  ? null
                  : (value) => setState(() => _permissions = value),
            ),
          ] else
            _AccountIdentity(account: replace),
          SizedBox(height: sp.lg),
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
            controller: _token,
            obscureText: true,
            showPasswordToggle: false,
            mono: true,
            enabled: !_busy,
            textInputAction: TextInputAction.done,
            errorText: _tokenError,
          ),
          if (_connectionError case final error?) ...[
            SizedBox(height: sp.md),
            OxStatusBanner(
              title: '验证失败',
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
              OxButton(label: submitLabel, onPressed: _submit, busy: _busy),
            ],
          ),
        ],
      ),
    );
  }
}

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
  const _PermissionSwitches({required this.permissions, this.onChanged});

  final _AccountPermissions permissions;
  final ValueChanged<_AccountPermissions>? onChanged;

  @override
  Widget build(BuildContext context) {
    final change = onChanged;
    return OxCard(
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          _PermissionSwitch(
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
            description: '草稿由你确认并发布。',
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

  Future<void> _replaceToken() async {
    if (_busy ||
        !widget.ownsPage() ||
        ModalRoute.isCurrentOf(context) == false) {
      return;
    }
    final updated = await _showConnectionForm(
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
    OxToast.show(context, '已更新访问令牌。', tone: OxToastTone.success);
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
    final sp = OxThemeScope.of(context).spacing;
    final pauseAction = _account.paused ? '恢复账号' : '暂停账号';
    return PopScope<void>(
      canPop: !_busy,
      child: OxPageScaffold(
        title: '账号设置',
        children: [
          OxCard(child: _AccountIdentity(account: _account, showStatus: true)),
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
          const OxSectionHeader(title: '连接管理'),
          OxCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                OxListTile(
                  title: '更新访问令牌',
                  subtitle: '••••••••',
                  leading: const Icon(Icons.key_outlined),
                  showChevron: true,
                  onTap: _busy ? null : _replaceToken,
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
                tone: account.paused
                    ? OxBadgeTone.warning
                    : OxBadgeTone.success,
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
