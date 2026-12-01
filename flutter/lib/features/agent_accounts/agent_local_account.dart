part of 'agent_accounts_page.dart';

Future<OxAgentAccount?> _showLocalAccountForm(
  BuildContext context, {
  required OxAgentAccountsService service,
  required OxAgentAccountPlatform platform,
  required String agentId,
  required bool Function() ownsPage,
  OxAgentAccount? account,
}) async {
  List<OxAgentCredential> credentials;
  try {
    credentials = await service.credentialsFor(agentId);
  } on OxAgentAccountException catch (error) {
    if (context.mounted && ownsPage()) OxToast.show(context, error.message);
    return null;
  }
  if (!context.mounted ||
      !ownsPage() ||
      ModalRoute.of(context)?.isCurrent == false)
    return null;
  return OxSheet.show<OxAgentAccount>(
    context,
    title: '${account == null ? '添加' : '编辑'} ${platform.label} 账号',
    child: _LocalAccountForm(
      service: service,
      platform: platform,
      agentId: agentId,
      ownsPage: ownsPage,
      account: account,
      credentials: credentials
          .where((item) => item.platform == platform && !item.paused)
          .toList(),
    ),
  );
}

class _LocalAccountForm extends StatefulWidget {
  const _LocalAccountForm({
    required this.service,
    required this.platform,
    required this.agentId,
    required this.ownsPage,
    required this.account,
    required this.credentials,
  });

  final OxAgentAccountsService service;
  final OxAgentAccountPlatform platform;
  final String agentId;
  final bool Function() ownsPage;
  final OxAgentAccount? account;
  final List<OxAgentCredential> credentials;

  @override
  State<_LocalAccountForm> createState() => _LocalAccountFormState();
}

class _LocalAccountFormState extends State<_LocalAccountForm> {
  late final _address = TextEditingController(
    text: widget.account?.origin.toString(),
  );
  late final _handle = TextEditingController(
    text: widget.account?.identity.handle,
  );
  late final _label = TextEditingController(text: widget.account?.label);
  late String _credentialId = widget.account?.credentialId ?? '';
  late bool _drafts = widget.account?.allowDrafts ?? true;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _address.dispose();
    _handle.dispose();
    _label.dispose();
    super.dispose();
  }

  Iterable<OxAgentCredential> get _matchingCredentials {
    final Uri origin;
    try {
      origin = OxAgentAccountsService.localOrigin(
        widget.platform,
        address: _address.text,
      );
    } on OxAgentAccountException {
      return const [];
    }
    return widget.credentials.where(
      (item) =>
          item.origin == origin &&
          (widget.account == null || item.identity.handle == _handle.text),
    );
  }

  Future<void> _save() async {
    final route = ModalRoute.of(context);
    bool active() => mounted && route?.isCurrent != false && widget.ownsPage();
    if (_saving || !active()) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final account = await widget.service.saveLocalAccount(
        agentId: widget.agentId,
        platform: widget.platform,
        handle: _handle.text,
        label: _label.text,
        serviceAddress: _address.text,
        credential: _matchingCredentials
            .where((item) => item.id == _credentialId)
            .firstOrNull,
        allowDrafts: _drafts,
        replace: widget.account,
        checkCurrent: () {
          if (!active()) throw const OxAgentAccountException('账号编辑已结束。');
        },
      );
      if (active()) Navigator.of(context).pop(account);
    } on OxAgentAccountException catch (error) {
      if (active()) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final editing = widget.account != null;
    final credentials = _matchingCredentials;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.platform == OxAgentAccountPlatform.custom) ...[
          OxTextField(
            label: '网站地址',
            hint: 'https://social.example',
            controller: _address,
            keyboardType: TextInputType.url,
            enabled: !editing && !_saving,
            onChanged: (_) => setState(() => _credentialId = ''),
          ),
          SizedBox(height: t.spacing.md),
        ],
        OxTextField(
          label: '账号标识',
          controller: _handle,
          enabled: !editing && !_saving,
          onChanged: (_) {
            if (_credentialId.isNotEmpty) setState(() => _credentialId = '');
          },
        ),
        if (!editing) ...[
          SizedBox(height: t.spacing.md),
          OxTextField(label: '账号别名', controller: _label, enabled: !_saving),
        ],
        if (credentials.isNotEmpty || _credentialId.isNotEmpty) ...[
          SizedBox(height: t.spacing.md),
          OxSelectField(
            label: '关联凭据',
            options: {
              '': '未关联',
              for (final item in credentials) item.id: item.label,
            },
            value: _credentialId,
            onChanged: _saving
                ? null
                : (id) => setState(() {
                    _credentialId = id;
                    final credential = credentials
                        .where((item) => item.id == id)
                        .firstOrNull;
                    if (!editing && credential != null)
                      _handle.text = credential.identity.handle;
                  }),
          ),
        ],
        SizedBox(height: t.spacing.md),
        OxListTile(
          title: '允许起草',
          horizontalPadding: 0,
          showDivider: false,
          trailing: OxSwitch(
            value: _drafts,
            semanticLabel: '允许起草',
            onChanged: _saving
                ? null
                : (value) => setState(() => _drafts = value),
          ),
        ),
        if (_error case final message?)
          Text(message, style: t.typography.bodyMuted),
        SizedBox(height: t.spacing.sm),
        OxButton(label: '保存账号', busy: _saving, onPressed: _save),
      ],
    );
  }
}
