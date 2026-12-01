part of 'agent_accounts_page.dart';

String _draftStatus(OxAgentDraftState state) => switch (state) {
  OxAgentDraftState.pending => '待确认',
  OxAgentDraftState.sending => '发送中',
  OxAgentDraftState.failed => '发布失败',
  OxAgentDraftState.uncertain => '发布结果未确认',
  OxAgentDraftState.published => '已发布',
  OxAgentDraftState.discarded => '已丢弃',
};

bool _canDiscard(OxAgentAccountDraft draft) => switch (draft.state) {
  OxAgentDraftState.pending ||
  OxAgentDraftState.failed ||
  OxAgentDraftState.uncertain => true,
  _ => false,
};

bool _canPublish(OxAgentDraftReview review) =>
    (review.draft.state == OxAgentDraftState.pending ||
        review.draft.state == OxAgentDraftState.failed) &&
    review.account?.platform.supportsPublishing == true &&
    review.account?.allowDrafts == true &&
    review.account?.paused == false &&
    review.account?.credentialAvailable == true;

class _AgentDraftPage extends StatefulWidget {
  const _AgentDraftPage({
    required this.accounts,
    required this.draft,
    required this.ownsPage,
    this.readOnly = false,
  });

  final OxAgentAccounts accounts;
  final OxAgentAccountDraft draft;
  final bool Function() ownsPage;
  final bool readOnly;

  @override
  State<_AgentDraftPage> createState() => _AgentDraftPageState();
}

enum _DraftAction { publish, discard }

class _AgentDraftPageState extends State<_AgentDraftPage> {
  late Future<OxAgentDraftReview> _review;
  bool _busy = false;
  bool _sending = false;
  bool _refreshPending = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _review = _read()..ignore();
    widget.accounts.addListener(_refresh);
  }

  @override
  void dispose() {
    widget.accounts.removeListener(_refresh);
    super.dispose();
  }

  Future<OxAgentDraftReview> _read() async {
    final scope = widget.draft;
    final review = await widget.accounts.reviewDraft(scope.agentId, scope.id);
    final account = review.account;
    if (review.draft.agentId != scope.agentId ||
        review.draft.id != scope.id ||
        review.draft.accountId != scope.accountId ||
        (account != null &&
            (account.agentId != scope.agentId ||
                account.id != scope.accountId))) {
      throw const OxAgentAccountException('草稿已不可用。');
    }
    return review;
  }

  void _refresh() {
    if (!mounted || !widget.ownsPage()) return;
    if (_busy) {
      _refreshPending = true;
      return;
    }
    setState(() {
      _review = _read()..ignore();
    });
  }

  Future<void> _confirm(OxAgentDraftReview review, _DraftAction action) async {
    final publish = action == _DraftAction.publish;
    final draft = review.draft;
    final account = review.account;
    final allowed = publish ? _canPublish(review) : _canDiscard(draft);
    final route = ModalRoute.of(context);
    bool isCurrent() =>
        mounted && widget.ownsPage() && route?.isCurrent != false;

    if (_busy || !allowed || !isCurrent()) return;
    setState(() {
      _busy = true;
      _error = null;
    });

    try {
      final confirmed = publish && account != null
          ? await OxDialog.confirm(
              context,
              title: '发布到 Mastodon？',
              message:
                  '使用 ${account.identity.handle}（${account.origin.host}）发布。'
                  '可见范围为${draft.visibility.label}。',
              confirmLabel: '确认发布',
            )
          : await OxDialog.confirm(
              context,
              title: '丢弃草稿？',
              message: draft.state == OxAgentDraftState.uncertain
                  ? '请先在 Mastodon 核对发布结果。丢弃原稿后仍可查看活动记录。'
                  : '草稿将从列表移除，活动记录会保留。',
              confirmLabel: '确认丢弃',
              destructive: true,
            );
      if (!confirmed || !isCurrent()) return;
      if (publish) {
        setState(() => _sending = true);
        final result = await widget.accounts.publish(review);
        if (!isCurrent()) return;
        setState(() {
          _review = Future.value((
            account: account,
            draft: result,
            text: review.text,
          ));
        });
      } else {
        await widget.accounts.discardDraft(draft);
        if (mounted && isCurrent()) Navigator.of(context).pop();
      }
    } catch (error) {
      if (!mounted || !widget.ownsPage()) return;
      setState(() {
        _error = _accountError(error, '暂时无法完成操作。请查看草稿状态。');
        _refreshPending = true;
      });
    } finally {
      if (mounted && widget.ownsPage()) {
        setState(() {
          _sending = false;
          _busy = false;
          if (_refreshPending && route?.isActive != false) {
            _review = _read()..ignore();
          }
          _refreshPending = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => PopScope<void>(
    canPop: !_busy,
    child: FutureBuilder<OxAgentDraftReview>(
      future: _review,
      builder: (context, snapshot) {
        final review = snapshot.data;
        return OxPageScaffold(
          title: '发帖草稿',
          children: [
            if (snapshot.hasError)
              OxErrorState(
                whatHappened: '无法读取草稿',
                howToFix: _accountError(snapshot.error!, '请重试。'),
                onRetry: _refresh,
              )
            else if (review == null)
              const OxLoadingState(title: '正在读取草稿')
            else
              ..._reviewSections(
                context,
                review,
                ready:
                    snapshot.connectionState == ConnectionState.done && !_busy,
              ),
          ],
        );
      },
    ),
  );

  List<Widget> _reviewSections(
    BuildContext context,
    OxAgentDraftReview review, {
    required bool ready,
  }) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;
    final account = review.account;
    final draft = review.draft;
    final state = _sending ? OxAgentDraftState.sending : draft.state;
    final showPublish = !widget.readOnly && _canPublish(review);
    final showDiscard = !widget.readOnly && _canDiscard(draft);
    final local = !draft.platform.supportsPublishing;
    final blockReason = local ? null : switch (account) {
      null => '发布账号已移除。',
      OxAgentAccount(paused: true) => '恢复账号后可发布此草稿。',
      OxAgentAccount(credentialAvailable: false) => '凭据不可用。恢复或更换凭据后可发布此草稿。',
      OxAgentAccount(allowDrafts: false) => '开启「起草帖子」授权后可发布。',
      _ => null,
    };

    return [
      OxSectionHeader(title: local ? '所属账号' : '发布账号'),
      OxCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (account != null)
              _AccountIdentity(account: account)
            else
              Text(draft.accountLabel, style: t.typography.cardTitle),
            if (!local) ...[
              SizedBox(height: sp.sm),
              Text('可见范围 · ${draft.visibility.label}', style: t.typography.body),
            ],
          ],
        ),
      ),
      SizedBox(height: sp.md),
      _DraftOutcome(draft: draft, state: state),
      if (!widget.readOnly &&
          blockReason != null &&
          (account == null ||
              state == OxAgentDraftState.pending ||
              state == OxAgentDraftState.failed)) ...[
        SizedBox(height: sp.sm),
        Text(blockReason, style: t.typography.bodyMuted),
      ],
      SizedBox(height: sp.lg),
      const OxSectionHeader(title: '正文'),
      OxCard(child: SelectableText(review.text, style: t.typography.body)),
      if (local) ...[
        SizedBox(height: sp.sm),
        OxButton(
          label: '复制草稿',
          icon: Icons.copy_outlined,
          tone: OxButtonTone.secondary,
          onPressed: !ready ? null : () async {
            await Clipboard.setData(ClipboardData(text: review.text));
            if (context.mounted) OxToast.show(context, '已复制草稿');
          },
        ),
      ],
      if (_error case final error?) ...[
        SizedBox(height: sp.md),
        OxStatusBanner(
          title: '操作未完成',
          message: error,
          tone: OxStatusTone.error,
        ),
      ],
      if (showPublish || showDiscard) ...[
        SizedBox(height: sp.lg),
        Wrap(
          spacing: sp.sm,
          runSpacing: sp.sm,
          alignment: WrapAlignment.end,
          children: [
            if (showDiscard)
              OxButton(
                label: state == OxAgentDraftState.uncertain ? '丢弃原稿' : '丢弃草稿',
                tone: OxButtonTone.secondary,
                onPressed: ready
                    ? () => _confirm(review, _DraftAction.discard)
                    : null,
              ),
            if (showPublish)
              OxButton(
                label: '发布帖子',
                busy: _sending,
                onPressed: ready
                    ? () => _confirm(review, _DraftAction.publish)
                    : null,
              ),
          ],
        ),
      ],
    ];
  }
}

class _DraftOutcome extends StatelessWidget {
  const _DraftOutcome({required this.draft, required this.state});

  final OxAgentAccountDraft draft;
  final OxAgentDraftState state;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final tone = switch (state) {
      OxAgentDraftState.pending ||
      OxAgentDraftState.sending => OxBadgeTone.accent,
      OxAgentDraftState.failed => OxBadgeTone.danger,
      OxAgentDraftState.uncertain => OxBadgeTone.warning,
      OxAgentDraftState.published => OxBadgeTone.success,
      OxAgentDraftState.discarded => OxBadgeTone.neutral,
    };
    return Semantics(
      liveRegion: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          OxBadge(label: _draftStatus(state), tone: tone),
          if (state == OxAgentDraftState.failed ||
              state == OxAgentDraftState.uncertain)
            if (draft.detail case final detail?
                when detail.trim().isNotEmpty) ...[
              SizedBox(height: t.spacing.xs),
              Text(detail, style: t.typography.body),
            ],
          if (state == OxAgentDraftState.uncertain) ...[
            SizedBox(height: t.spacing.xs),
            Text('请先在 Mastodon 核对这条帖子的发布结果。', style: t.typography.body),
          ],
          if (state == OxAgentDraftState.published &&
              draft.remoteId != null) ...[
            SizedBox(height: t.spacing.xs),
            SelectableText(
              '远端帖子 ID ${draft.remoteId}',
              style: t.typography.bodyMuted,
            ),
          ],
        ],
      ),
    );
  }
}
