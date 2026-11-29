part of 'agent_accounts_page.dart';

String oxAgentAccountActivityTitle(OxAgentAccountActivity entry) =>
    entry.action.label;

String oxAgentAccountActivitySubtitle(OxAgentAccountActivity entry) =>
    '${entry.actor.label} · ${entry.accountLabel}';

(String, OxBadgeTone) oxAgentAccountActivityStatus(
  OxAgentAccountResult result,
) => switch (result) {
  OxAgentAccountResult.succeeded => ('成功', OxBadgeTone.success),
  OxAgentAccountResult.rejected => ('未完成', OxBadgeTone.danger),
  OxAgentAccountResult.uncertain => ('结果未确认', OxBadgeTone.warning),
};

Future<void> showOxAgentAccountActivity(
  BuildContext context, {
  required OxAgentAccountsService accounts,
  required String agentId,
  required String activityId,
}) async {
  if (ModalRoute.of(context)?.isCurrent == false) return;
  await oxPushPage<void>(
    context,
    _AgentAccountActivityPage(
      accounts: accounts,
      agentId: agentId,
      activityId: activityId,
    ),
  );
}

class _AgentAccountActivityPage extends StatefulWidget {
  const _AgentAccountActivityPage({
    required this.accounts,
    required this.agentId,
    required this.activityId,
  });

  final OxAgentAccountsService accounts;
  final String agentId;
  final String activityId;

  @override
  State<_AgentAccountActivityPage> createState() =>
      _AgentAccountActivityPageState();
}

class _AgentAccountActivityPageState extends State<_AgentAccountActivityPage> {
  late Future<OxAgentAccountActivityDetail?> _detail;
  ModalRoute<dynamic>? _route;

  bool _ownsPage() => mounted && _route?.isActive != false;

  @override
  void initState() {
    super.initState();
    _detail = _load();
    widget.accounts.addListener(_reload);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _route = ModalRoute.of(context);
  }

  @override
  void dispose() {
    widget.accounts.removeListener(_reload);
    super.dispose();
  }

  Future<OxAgentAccountActivityDetail?> _load() =>
      widget.accounts.activityById(widget.agentId, widget.activityId)..ignore();

  void _reload() {
    if (!_ownsPage()) return;
    final detail = _load();
    setState(() {
      _detail = detail;
    });
  }

  Future<void> _openDraft(OxAgentAccountDraft draft) async {
    if (_route?.isCurrent == false || draft.agentId != widget.agentId) return;
    await oxPushPage<void>(
      context,
      _AgentDraftPage(
        accounts: widget.accounts,
        draft: draft,
        ownsPage: _ownsPage,
        readOnly: true,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final spacing = OxThemeScope.of(context).spacing;
    return FutureBuilder<OxAgentAccountActivityDetail?>(
      future: _detail,
      builder: (context, snapshot) => OxPageScaffold(
        title: '活动详情',
        children: [
          if (snapshot.connectionState != ConnectionState.done)
            const OxLoadingState(title: '正在读取活动')
          else if (snapshot.hasError)
            OxErrorState(
              whatHappened: '无法读取活动',
              howToFix: _accountError(snapshot.error!, '请重试。'),
              onRetry: _reload,
            )
          else if (snapshot.data case final detail?) ...[
            _ActivityCard(entry: detail.activity),
            if (detail.draft case final draft?) ...[
              SizedBox(height: spacing.md),
              OxButton(
                label: detail.activity.action == OxAgentAccountAction.draft
                    ? '查看草稿'
                    : '查看原稿',
                tone: OxButtonTone.secondary,
                onPressed: () => _openDraft(draft),
              ),
            ],
          ] else
            const _AccountEmptyRow('找不到这条活动'),
        ],
      ),
    );
  }
}

class _ActivityCard extends StatelessWidget {
  const _ActivityCard({required this.entry});

  final OxAgentAccountActivity entry;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final (status, tone) = oxAgentAccountActivityStatus(entry.result);
    return OxCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: t.spacing.sm,
            runSpacing: t.spacing.xs,
            children: [
              Text(
                oxAgentAccountActivityTitle(entry),
                style: t.typography.cardTitle,
              ),
              OxBadge(label: status, tone: tone),
            ],
          ),
          SizedBox(height: t.spacing.xs),
          Text(oxAgentAccountActivitySubtitle(entry), style: t.typography.body),
          Text(
            _activityTime(context, entry.atMs),
            style: t.typography.bodyMuted,
          ),
          if (entry.detail case final detail?
              when detail.trim().isNotEmpty) ...[
            SizedBox(height: t.spacing.sm),
            Text(detail, style: t.typography.body),
          ],
          if (entry.remoteId case final remoteId?) ...[
            SizedBox(height: t.spacing.sm),
            SelectableText('远端帖子 ID $remoteId', style: t.typography.bodyMuted),
          ],
        ],
      ),
    );
  }
}
