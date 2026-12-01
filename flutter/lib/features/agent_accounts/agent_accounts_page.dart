import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/agent_accounts/ox_agent_account_models.dart';
import 'package:orionekox/core/services/agent_accounts/ox_agent_accounts_service.dart';
import 'package:orionekox/core/services/tools/ox_credential_request_tool.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/integrations/authorization_card.dart';
import 'package:url_launcher/url_launcher.dart';

import 'agent_credentials_page.dart';

part 'agent_account_activity.dart';
part 'agent_account_settings.dart';
part 'agent_local_account.dart';
part 'agent_draft_page.dart';

Future<void> showOxAgentAccounts(
  BuildContext context, {
  required OxAgentAccounts accounts,
  required String agentId,
  required String agentName,
}) async {
  await oxPushPage<void>(
    context,
    AgentAccountsPage(
      accounts: accounts,
      agentId: agentId,
      agentName: agentName,
    ),
  );
}

class AgentAccountsPage extends StatelessWidget {
  const AgentAccountsPage({
    super.key,
    required this.accounts,
    required this.agentId,
    required this.agentName,
  });

  final OxAgentAccounts accounts;
  final String agentId;
  final String agentName;

  @override
  Widget build(BuildContext context) =>
      _AgentAccountsView(key: ValueKey((accounts, agentId)), page: this);
}

enum _AccountsTab { accounts, activity }

class _AgentAccountsView extends StatefulWidget {
  const _AgentAccountsView({super.key, required this.page});

  final AgentAccountsPage page;

  @override
  State<_AgentAccountsView> createState() => _AgentAccountsViewState();
}

class _AgentAccountsViewState extends State<_AgentAccountsView> {
  late Future<OxAgentAccountsDashboard> _dashboard;
  _AccountsTab _tab = _AccountsTab.accounts;
  OxAgentAccountActor? _activityActor;
  ModalRoute<dynamic>? _route;

  OxAgentAccounts get _accounts => widget.page.accounts;
  String get _agentId => widget.page.agentId;

  bool _ownsPage() => mounted && _route?.isActive != false;

  @override
  void initState() {
    super.initState();
    _dashboard = _load();
    _accounts.addListener(_onAccountsChanged);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _route = ModalRoute.of(context);
  }

  @override
  void dispose() {
    _accounts.removeListener(_onAccountsChanged);
    super.dispose();
  }

  Future<OxAgentAccountsDashboard> _load() =>
      Future.sync(() => _accounts.dashboard(_agentId))..ignore();

  void _onAccountsChanged() {
    if (!_ownsPage()) return;
    setState(() {
      _dashboard = _load();
    });
  }

  Future<void> _refresh() async {
    _onAccountsChanged();
    try {
      await _dashboard;
    } catch (_) {
      // FutureBuilder 显示读取失败，并提供重试入口。
    }
  }

  Future<void> _connect() async {
    if (_route?.isCurrent == false) return;
    final service = _accounts;
    if (service is OxAgentAccountsService) {
      final platform = await showOxSearchPicker(
        context,
        title: '添加账号',
        choices: {
          for (final platform in OxAgentAccountPlatform.values)
            platform.name: platform.label,
        },
        selectedId: '',
        searchHint: '搜索平台',
        emptyLabel: '暂无平台',
        showIdentifiers: false,
      );
      if (!mounted || platform == null || _route?.isCurrent == false) return;
      final selected = OxAgentAccountPlatform.values.byName(platform);
      if (!selected.supportsPublishing) {
        final account = await _showLocalAccountForm(context, service: service,
          platform: selected, agentId: _agentId, ownsPage: _ownsPage,
        );
        if (account != null) _onAccountsChanged();
        return;
      }
    }
    final connected = await _showConnectionForm(
      context,
      accounts: _accounts,
      agentId: _agentId,
      ownsPage: _ownsPage,
    );
    if (connected != null) _onAccountsChanged();
  }

  Future<void> _openCredentials(OxAgentCredentials credentials) async {
    if (_route?.isCurrent == false) return;
    await oxPushPage<void>(
      context,
      AgentCredentialsPage(
        credentials: credentials,
        agentId: _agentId,
        agentName: widget.page.agentName,
      ),
    );
    _onAccountsChanged();
  }

  Future<void> _openSettings(OxAgentAccount account) async {
    if (_route?.isCurrent == false || account.agentId != _agentId) return;
    await oxPushPage<void>(
      context,
      _AccountSettingsPage(
        accounts: _accounts,
        account: account,
        ownsPage: _ownsPage,
      ),
    );
    _onAccountsChanged();
  }

  Future<void> _openDraft(OxAgentAccountDraft draft) async {
    if (_route?.isCurrent == false || draft.agentId != _agentId) return;
    await oxPushPage<void>(
      context,
      _AgentDraftPage(accounts: _accounts, draft: draft, ownsPage: _ownsPage),
    );
    _onAccountsChanged();
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final credentials = _credentialsOf(_accounts);
    return FutureBuilder<OxAgentAccountsDashboard>(
      future: _dashboard,
      builder: (context, snapshot) => OxPageScaffold(
        title: '账号与活动',
        trailing: credentials == null
            ? null
            : OxButton(
                key: const ValueKey('agent-credentials-library'),
                label: '凭据库',
                tone: OxButtonTone.ghost,
                size: OxButtonSize.compact,
                onPressed: () => _openCredentials(credentials),
              ),
        onRefresh: _refresh,
        children: [
          Text(widget.page.agentName, style: t.typography.sectionTitle),
          SizedBox(height: t.spacing.md),
          OxSegmentedControl<_AccountsTab>(
            items: const [
              OxSegmentItem(value: _AccountsTab.accounts, label: '账号'),
              OxSegmentItem(value: _AccountsTab.activity, label: '活动'),
            ],
            selectedValue: _tab,
            onChanged: (value) => setState(() => _tab = value),
          ),
          SizedBox(height: t.spacing.lg),
          if (snapshot.hasError)
            OxErrorState(
              whatHappened: switch (_tab) {
                _AccountsTab.accounts => '无法读取账号和草稿',
                _AccountsTab.activity => '无法读取活动',
              },
              howToFix: '请重试。',
              onRetry: _onAccountsChanged,
            )
          else if (snapshot.data case final dashboard?)
            ...switch (_tab) {
              _AccountsTab.accounts => _accountSections(context, dashboard),
              _AccountsTab.activity => _activitySection(context, dashboard),
            }
          else
            OxLoadingState(
              title: _tab == _AccountsTab.accounts ? '正在读取账号' : '正在读取活动',
            ),
        ],
      ),
    );
  }

  List<Widget> _accountSections(
    BuildContext context,
    OxAgentAccountsDashboard dashboard,
  ) {
    final t = OxThemeScope.of(context);
    final accounts = dashboard.accounts.where(
      (entry) => entry.agentId == _agentId,
    );
    final accountOrigins = {for (final account in accounts) account.id: account.origin};
    final drafts = dashboard.drafts.where(
      (entry) =>
          entry.agentId == _agentId &&
          entry.state != OxAgentDraftState.discarded,
    );

    return [
      if (accounts.isEmpty) ...[
        Text('暂无账号', style: t.typography.bodyMuted),
        SizedBox(height: t.spacing.sm),
        OxButton(label: '添加账号', icon: Icons.person_add_alt_1_outlined, onPressed: _connect),
      ] else ...[
        OxSectionHeader(
          title: '我的账号',
          trailing: OxButton(
            label: '添加账号',
            size: OxButtonSize.compact,
            tone: OxButtonTone.secondary,
            onPressed: _connect,
          ),
        ),
        OxCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              for (final (index, account) in accounts.indexed)
                OxListTile(
                  key: ValueKey(account.id),
                  title: _accountName(account),
                  subtitle: _accountSubtitle(account),
                  leading: Icon(
                    account.paused
                        ? Icons.pause_circle_outline_rounded
                        : account.credentialAvailable
                        ? Icons.account_circle_outlined
                        : Icons.warning_amber_rounded,
                  ),
                  showDivider: index < accounts.length - 1,
                  showChevron: true,
                  onTap: () => _openSettings(account),
                ),
            ],
          ),
        ),
      ],
      SizedBox(height: t.spacing.lg),
      const OxSectionHeader(title: '发帖草稿'),
      if (drafts.isEmpty)
        const _AccountEmptyRow('暂无草稿')
      else
        OxCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              for (final (index, draft) in drafts.indexed)
                OxListTile(
                  key: ValueKey(draft.id),
                  title: draft.accountLabel,
                  subtitle:
                      '${draft.platform.labelForOrigin(accountOrigins[draft.accountId])} · '
                      '${_draftStatus(draft.state)} · '
                      '${_activityTime(context, draft.createdAtMs)}',
                  leading: const Icon(Icons.article_outlined),
                  showDivider: index < drafts.length - 1,
                  showChevron: true,
                  onTap: () => _openDraft(draft),
                ),
            ],
          ),
        ),
    ];
  }

  List<Widget> _activitySection(
    BuildContext context,
    OxAgentAccountsDashboard dashboard,
  ) {
    final t = OxThemeScope.of(context);
    if (dashboard.activity.isEmpty) return [const _AccountEmptyRow('暂无活动')];
    final entries = dashboard.activity.where(
      (entry) => _activityActor == null || entry.actor == _activityActor,
    );
    return [
      OxChoiceChipGroup<OxAgentAccountActor?>(
        items: [
          const OxSegmentItem(value: null, label: '全部'),
          for (final actor in OxAgentAccountActor.values)
            OxSegmentItem(value: actor, label: actor.label),
        ],
        selectedValue: _activityActor,
        onChanged: (value) => setState(() => _activityActor = value),
      ),
      SizedBox(height: t.spacing.md),
      if (entries.isEmpty)
        const _AccountEmptyRow('此来源暂无活动')
      else
        for (final entry in entries)
          Padding(
            key: ValueKey(entry.id),
            padding: EdgeInsets.only(bottom: t.spacing.sm),
            child: _ActivityCard(entry: entry),
          ),
    ];
  }
}

class _AccountEmptyRow extends StatelessWidget {
  const _AccountEmptyRow(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    return OxCard(child: Text(label, style: t.typography.bodyMuted));
  }
}

String _activityTime(BuildContext context, int atMs) {
  final date = DateTime.fromMillisecondsSinceEpoch(atMs);
  final locale = MaterialLocalizations.of(context);
  final clock = locale.formatTimeOfDay(
    TimeOfDay.fromDateTime(date),
    alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
  );
  return '${locale.formatCompactDate(date)} $clock';
}

String _accountName(OxAgentAccount account) =>
    account.label.trim().isEmpty ? account.identity.handle : account.label;

const _credentialUnavailable = '凭据不可用';

String _accountStatus(OxAgentAccount account) {
  if (account.paused) return '已暂停';
  if (!account.platform.supportsPublishing) return '本机资料';
  return account.credentialAvailable ? '已连接' : _credentialUnavailable;
}

String _accountSubtitle(OxAgentAccount account) => [
  account.platform.labelForOrigin(account.origin),
  _accountStatus(account),
  if (account.paused && !account.credentialAvailable) _credentialUnavailable,
  ?account.credentialLabel,
].join(' · ');

OxAgentCredentials? _credentialsOf(OxAgentAccounts accounts) =>
    accounts is OxAgentCredentials ? accounts as OxAgentCredentials : null;

String _accountError(Object error, String fallback) =>
    error is OxAgentAccountException ? error.message : fallback;
