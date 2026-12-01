import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/agent_accounts/ox_agent_account_models.dart';
import 'package:orionekox/core/services/agents/ox_agent_day_timeline.dart';
import 'package:orionekox/core/services/agents/ox_agent_presence.dart';
import 'package:orionekox/core/services/harness/harness.dart'
    show OxGuiActivityStatus, OxGuiActivityTurn;
import 'package:orionekox/core/services/harness/ox_gui_activity_monitor.dart';
import 'package:orionekox/core/services/ox_notification_sync_service.dart';
import 'package:orionekox/core/services/workflows/ox_workflow_store.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/agent/agent_reading_page.dart';
import 'package:orionekox/features/agent/agent_activity_status.dart';
import 'package:orionekox/features/agent_accounts/agent_accounts_page.dart';
import 'package:orionekox/features/agent_diary/agent_diary_page.dart';
import 'package:orionekox/features/cross_platform/remote_gui_handoff_sheet.dart';
import 'package:orionekox/features/integrations/automation_rules_page.dart';
import 'package:orionekox/features/integrations/workflow_runtime.dart';
import 'package:orionekox/features/workspace/workspace_page.dart';

Future<void> showOxAgentToday(
  BuildContext context, {
  required OxAppProviders providers,
  required String agentId,
  OxWorkflowRuntime? workflows,
  void Function(OxChatTaskRef)? openChat,
  OxDiaryConversationSharing? diarySharing,
}) async {
  await oxPushPage<void>(
    context,
    AgentTodayPage(
      providers: providers,
      agentId: agentId,
      workflows: workflows,
      openChat: openChat,
      diarySharing: diarySharing,
    ),
  );
}

class AgentTodayPage extends StatefulWidget {
  const AgentTodayPage({
    super.key,
    required this.providers,
    required this.agentId,
    this.workflows,
    this.openChat,
    this.diarySharing,
    this.clock,
  });

  final OxAppProviders providers;
  final String agentId;
  final OxWorkflowRuntime? workflows;
  final void Function(OxChatTaskRef)? openChat;
  final OxDiaryConversationSharing? diarySharing;
  final DateTime Function()? clock;

  @override
  State<AgentTodayPage> createState() => _AgentTodayPageState();
}

class _AgentTodayPageState extends State<AgentTodayPage>
    with WidgetsBindingObserver {
  final _scroll = ScrollController();
  late Listenable _sources;
  late DateTime _day;
  late DateTime _today;
  OxAgentSummary? _agent;
  OxAgentDayTimeline? _timeline;
  Timer? _midnight;
  int _request = 0;
  bool _clockActive = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _bind();
  }

  @override
  void didUpdateWidget(covariant AgentTodayPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.providers != widget.providers ||
        oldWidget.agentId != widget.agentId ||
        oldWidget.workflows != widget.workflows ||
        oldWidget.clock != widget.clock) {
      _unbind(oldWidget);
      _bind();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _clockActive = state == AppLifecycleState.resumed;
    if (_clockActive) {
      _checkDate();
    } else {
      _midnight?.cancel();
    }
  }

  DateTime _now() => (widget.clock?.call() ?? DateTime.now()).toLocal();

  void _bind() {
    final providers = widget.providers;
    _agent = providers.activeAgentById(widget.agentId);
    _today = DateUtils.dateOnly(_now());
    _day = _today;
    _sources = Listenable.merge([
      providers.workspaceStore,
      providers.agentDiaryStore,
      providers.agentAccounts,
      providers.agentReading,
    ])..addListener(_onSourceChanged);
    providers.addListener(_onAgentChanged);
    providers.agentPresence.addListener(_onActivityChanged);
    providers.guiActivity.addListener(_onActivityChanged);
    widget.workflows?.addListener(_onActivityChanged);
    _scheduleMidnight();
    unawaited(_read());
  }

  void _unbind(AgentTodayPage bound) {
    _sources.removeListener(_onSourceChanged);
    bound.providers.removeListener(_onAgentChanged);
    bound.providers.agentPresence.removeListener(_onActivityChanged);
    bound.providers.guiActivity.removeListener(_onActivityChanged);
    bound.workflows?.removeListener(_onActivityChanged);
    _midnight?.cancel();
    _request++;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _unbind(widget);
    _scroll.dispose();
    super.dispose();
  }

  void _onSourceChanged() => unawaited(_read());

  void _onAgentChanged() {
    final next = widget.providers.activeAgentById(widget.agentId);
    if (identical(next, _agent)) return;
    setState(() => _agent = next);
    unawaited(_read());
  }

  void _onActivityChanged() {
    if (_day == _today && _agent != null) setState(() {});
  }

  void _scheduleMidnight() {
    _midnight?.cancel();
    if (!_clockActive) return;
    final now = _now();
    final nextDay = DateTime(now.year, now.month, now.day + 1);
    _midnight = Timer(nextDay.difference(now), _checkDate);
  }

  void _checkDate() {
    final today = DateUtils.dateOnly(_now());
    setState(() {
      if (_day == _today || _day.isAfter(today)) _day = today;
      _today = today;
    });
    _scheduleMidnight();
    unawaited(_read());
  }

  Future<void> _read() async {
    final request = ++_request;
    final day = _day;
    final providers = widget.providers;
    setState(() => _timeline = null);
    if (_agent == null) return;
    final timeline = await OxAgentDayTimeline.read(
      agentId: widget.agentId,
      day: day,
      workspace: providers.workspaceStore,
      diary: providers.agentDiaryStore,
      accounts: providers.agentAccounts,
      reading: providers.agentReading,
    );
    if (!mounted || request != _request) return;
    setState(() => _timeline = timeline);
  }

  void _goTo(DateTime date) {
    final day = DateUtils.dateOnly(date.toLocal());
    if (day == _day || day.isAfter(_today)) return;
    if (_scroll.hasClients) _scroll.jumpTo(0);
    setState(() => _day = day);
    unawaited(_read());
  }

  Future<void> _pickDay() async {
    final result = await showDatePicker(
      context: context,
      initialDate: _day,
      firstDate: DateTime(1970),
      lastDate: _today,
      currentDate: _today,
      helpText: '选择日期',
      cancelText: '取消',
      confirmText: '查看',
    );
    if (mounted && result != null) _goTo(result);
  }

  String _time(BuildContext context, DateTime date) =>
      MaterialLocalizations.of(context).formatTimeOfDay(
        TimeOfDay.fromDateTime(date.toLocal()),
        alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
      );

  String _date(DateTime date) =>
      '${date.year == _today.year ? '' : '${date.year}年'}${date.month}月${date.day}日';

  Future<void> _openDiary(BuildContext context, {String? entryId}) =>
      showOxAgentDiary(
        context,
        providers: widget.providers,
        agentId: widget.agentId,
        entryId: entryId,
        day: _day,
        sharing: widget.diarySharing,
      );

  void _openWorkflowChat(OxChatTaskRef task) {
    final openChat = widget.openChat;
    if (openChat == null || !mounted) return;
    if (Navigator.canPop(context)) Navigator.pop(context);
    openChat(task);
  }

  Widget _openEvent(BuildContext context, OxAgentDayEvent event) {
    final time = _time(
      context,
      DateTime.fromMillisecondsSinceEpoch(event.atMs),
    );
    return switch (event) {
      OxAgentDayArtifact(:final file, :final publication) => OxListTile(
        title: file.path,
        subtitle: '$time · ${file.status.usable ? '发布作品' : file.status.label}',
        leading: const Icon(Icons.description_outlined, size: 19),
        showChevron: true,
        onTap: () => showOxWorkspaceArtifact(
          context,
          providers: widget.providers,
          path: file.path,
          publicationId: publication.id,
          expectedSource: file.artifactSource,
        ),
      ),
      OxAgentDayDiary(:final stamp) => OxListTile(
        title: stamp.isPrivate ? '写了一篇私密日记' : '写了一篇日记',
        subtitle: time,
        leading: const Icon(Icons.book_outlined, size: 19),
        showChevron: true,
        onTap: () => _openDiary(context, entryId: stamp.id),
      ),
      OxAgentDayCommunity(:final activity) => OxListTile(
        title: oxAgentAccountActivityTitle(activity),
        subtitle:
            '$time · ${oxAgentAccountActivitySubtitle(activity)}'
            '${activity.result == OxAgentAccountResult.succeeded ? '' : ' · ${oxAgentAccountActivityStatus(activity.result).$1}'}',
        leading: const Icon(Icons.public_outlined, size: 19),
        showChevron: true,
        onTap: () => showOxAgentAccountActivity(
          context,
          accounts: widget.providers.agentAccounts,
          agentId: widget.agentId,
          activityId: activity.id.toString(),
        ),
      ),
      OxAgentDayReading(:final event) => OxListTile(
        title: event.item.title,
        subtitle: '$time · ${event.finished ? '读完' : '开始阅读'}',
        leading: const Icon(Icons.menu_book_outlined, size: 19),
        showChevron: true,
        onTap: () => showOxAgentReadingNote(
          context,
          providers: widget.providers,
          agentId: widget.agentId,
          itemId: event.item.id,
        ),
      ),
    };
  }

  List<Widget> _liveSections(BuildContext context) {
    if (_day != _today) return const [];
    final agentId = widget.agentId;
    final presence = widget.providers.agentPresence;
    final remoteByTask = {
      for (final remote in presence.remoteTasksFor(agentId))
        remote.task: remote,
    };
    final remoteTasks = remoteByTask.values;
    final remoteApprovals = <OxChatTaskRef>{
      for (final remote in remoteTasks)
        if (remote.phase == OxAgentRemotePhase.awaitingApproval) remote.task,
    };
    final requests = presence.requestsFor(agentId);
    final pendingTasks = {for (final request in requests) request.task};
    final conversations = {
      for (final task in presence.conversationTasksFor(agentId))
        if (!pendingTasks.contains(task.task) &&
            !remoteByTask.containsKey(task.task))
          task.task: task,
    };
    final runtime = widget.workflows;
    final overview = runtime?.todayOverview(agentId, now: _now());
    final guiPending = <Widget>[];
    final guiTasks = <Widget>[];
    for (final source in widget.providers.guiActivity.sourcesFor(agentId)) {
      if (source.state != OxGuiActivitySourceState.live) {
        guiTasks.add(_guiTaskRow(context, source));
        continue;
      }
      final turns = [...source.turns]
        ..sort((a, b) => b.sequence.compareTo(a.sequence));
      final active = turns.where(
        (turn) => switch (turn.status) {
          OxGuiActivityStatus.running ||
          OxGuiActivityStatus.waitingForApproval ||
          OxGuiActivityStatus.stopping => true,
          _ => false,
        },
      );
      if (active.isEmpty) {
        final latest = turns
            .where(
              (turn) => DateUtils.isSameDay(
                DateTime.fromMillisecondsSinceEpoch(turn.updatedAtMs),
                _today,
              ),
            )
            .firstOrNull;
        guiTasks.add(_guiTaskRow(context, source, latest));
      } else {
        for (final turn in active) {
          final target =
              turn.status == OxGuiActivityStatus.waitingForApproval &&
                  turn.canApprove
              ? guiPending
              : guiTasks;
          target.add(_guiTaskRow(context, source, turn));
        }
      }
    }
    final pending = <Widget>[
      for (final remote in remoteTasks)
        if (remote.phase == OxAgentRemotePhase.awaitingApproval)
          _remoteTaskRow(context, remote),
      ...guiPending,
      for (final request in requests)
        if (request.kind != OxAgentRequestKind.approval ||
            !remoteApprovals.contains(request.task))
          OxListTile(
            key: ValueKey((request.task, request.kind)),
            title: oxAgentRequestLabel(request),
            wrapTitle: true,
            subtitle: request.sessionTitle,
            subtitleMaxLines: null,
            leading: Icon(oxAgentRequestIcon(request.kind), size: 19),
            showChevron: widget.openChat != null,
            onTap: widget.openChat == null
                ? null
                : () => _openWorkflowChat(request.task),
          ),
    ];
    final activities = [
      for (final activity in presence.activitiesFor(agentId))
        _activityRow(context, activity),
    ];
    final workflowTasks = <Widget>[];
    for (final run in overview?.active ?? const <OxWorkflowTodayRun>[]) {
      final stored =
          run.status == OxWorkflowStatus.running && conversations.isNotEmpty
          ? runtime!.store.run(run.id)
          : null;
      final task = stored == null ? null : runtime!.chatTarget(stored);
      final conversation = conversations.remove(task);
      final since = run.startedAt;
      final time = since == null ? null : _time(context, since);
      final subtitle = switch ((run.isFollowUp, conversation)) {
        (true, _) => [
          oxFollowUpCheckStatusLabel(run.status),
          ?time,
        ].join(' · '),
        (false, final conversation?) => _conversationSubtitle(
          context,
          conversation,
          prefix: '工作流 · ',
        ),
        _ => ['工作流', run.status.label, ?time].join(' · '),
      };
      workflowTasks.add(
        OxListTile(
          key: ValueKey(run.id),
          title: run.name,
          wrapTitle: true,
          subtitle: subtitle,
          subtitleMaxLines: null,
          leading: Icon(
            run.isFollowUp ? Icons.update_rounded : Icons.play_circle_outline,
            size: 19,
          ),
          showChevron: true,
          onTap: () => AutomationRulesPage.showRunDetails(
            context,
            runtime: runtime!,
            agentId: agentId,
            runId: run.id,
            openChat: widget.openChat == null ? null : _openWorkflowChat,
          ),
        ),
      );
    }
    final tasks = <Widget>[
      for (final conversation in conversations.values)
        _conversationTaskRow(context, conversation),
      for (final remote in remoteTasks)
        if (remote.phase != OxAgentRemotePhase.awaitingApproval)
          _remoteTaskRow(context, remote),
      ...guiTasks,
      ...workflowTasks,
    ];
    final upcoming = <Widget>[
      if (overview?.next case final next?)
        OxListTile(
          title: next.name,
          wrapTitle: next.isFollowUp,
          subtitle:
              '${next.isFollowUp ? '下次检查 ' : ''}'
              '${_date(next.scheduledAt.toLocal())} '
              '${_time(context, next.scheduledAt)}',
          leading: const Icon(Icons.schedule_rounded, size: 19),
          showDivider: false,
          showChevron: true,
          onTap: () => AutomationRulesPage.showRuleDetails(
            context,
            runtime: runtime!,
            agentId: agentId,
            ruleId: next.id,
            openChat: widget.openChat == null ? null : _openWorkflowChat,
          ),
        ),
    ];
    return [
      for (final (title, rows) in [
        ('等你处理', pending),
        ('个人活动', activities),
        ('任务进度', tasks),
        ('接下来', upcoming),
      ])
        if (rows.isNotEmpty) ...[
          OxSectionHeader(title: title, bottomPadding: 0),
          OxCard(
            padding: EdgeInsets.zero,
            child: Column(children: rows),
          ),
        ],
    ];
  }

  Widget _conversationTaskRow(
    BuildContext context,
    OxAgentConversationTask conversation,
  ) => OxListTile(
    key: ValueKey(conversation.task),
    title: conversation.sessionTitle,
    wrapTitle: true,
    subtitle: _conversationSubtitle(context, conversation),
    subtitleMaxLines: null,
    leading: Icon(
      oxAgentConversationSourceIcon(
        conversation.source,
        stage: conversation.stage,
      ),
      size: 19,
    ),
    showChevron: widget.openChat != null,
    onTap: widget.openChat == null
        ? null
        : () => _openWorkflowChat(conversation.task),
  );

  String _conversationSubtitle(
    BuildContext context,
    OxAgentConversationTask conversation, {
    String prefix = '',
  }) => [
    '$prefix${conversation.source.label} · '
        '${oxAgentConversationTaskLabel(conversation)}',
    if (conversation.updatedAtMs case final updatedAt?)
      _updatedLabel(context, updatedAt),
  ].join('\n');

  Widget _remoteTaskRow(BuildContext context, OxAgentRemoteTask remote) {
    final syncedAt = remote.lastSyncedAtMs;
    final syncLabel = syncedAt == null
        ? '同步时间未知'
        : '最近同步 ${_timeWithDate(context, DateTime.fromMillisecondsSinceEpoch(syncedAt))}';
    return OxListTile(
      key: ValueKey(remote.task),
      title: remote.sessionTitle,
      wrapTitle: true,
      subtitle: '电脑续聊 · ${oxAgentRemoteTaskLabel(remote)}\n$syncLabel',
      subtitleMaxLines: null,
      leading: Icon(
        oxAgentRemotePhaseIcon(remote.phase, stage: remote.stage),
        size: 19,
      ),
      showChevron: widget.openChat != null,
      onTap: widget.openChat == null
          ? null
          : () => _openWorkflowChat(remote.task),
    );
  }

  String _updatedLabel(BuildContext context, int updatedAtMs) {
    final updatedAt = DateTime.fromMillisecondsSinceEpoch(updatedAtMs);
    return '更新于 ${_timeWithDate(context, updatedAt)}';
  }

  String _timeWithDate(BuildContext context, DateTime at) {
    final date = at.toLocal();
    final time = _time(context, date);
    return DateUtils.isSameDay(date, _today) ? time : '${_date(date)} $time';
  }

  Widget _guiTaskRow(
    BuildContext context,
    OxGuiActivitySource source, [
    OxGuiActivityTurn? turn,
  ]) {
    final (label, icon) = oxAgentSharedTaskStatus(source.state, turn);
    return OxListTile(
      key: ValueKey((source.shareId, turn?.turnId)),
      title: source.title.isEmpty ? '电脑聊天' : source.title,
      wrapTitle: true,
      subtitle: [
        '电脑共享 · $label',
        if (turn != null)
          _updatedLabel(context, turn.updatedAtMs)
        else if (source.lastSyncedAt case final syncedAt?)
          '最近同步 ${_timeWithDate(context, syncedAt)}',
      ].join('\n'),
      subtitleMaxLines: null,
      leading: Icon(icon, size: 19),
      showChevron: true,
      onTap: () => OxRemoteGuiHandoffSheet.show(
        context,
        widget.providers,
        agentId: source.agentId,
        shareId: source.shareId,
        turnId: turn?.turnId,
      ),
    );
  }

  Widget _activityRow(BuildContext context, OxAgentActivity activity) {
    final reading = activity.reading;
    final task = activity.task;
    final VoidCallback? open = reading != null
        ? () => showOxAgentReadingNote(
            context,
            providers: widget.providers,
            agentId: activity.agentId,
            itemId: reading.id,
          )
        : task != null && widget.openChat != null
        ? () => _openWorkflowChat(task)
        : null;
    final time = reading == null ? _time(context, activity.startedAt) : null;
    return Semantics(
      label: activity.label,
      value: time,
      button: open != null,
      onTap: open,
      excludeSemantics: true,
      child: OxListTile(
        title: activity.label,
        subtitle: time,
        leading: Icon(oxAgentActivityIcon(activity.kind), size: 19),
        showChevron: open != null,
        onTap: open,
      ),
    );
  }

  Widget _dateHeader(BuildContext context) {
    final t = OxThemeScope.of(context);
    final weekday = const [
      '周一',
      '周二',
      '周三',
      '周四',
      '周五',
      '周六',
      '周日',
    ][_day.weekday - 1];
    return OxCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: OxFadeSlideIn(
                  key: ValueKey(_day),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _day == _today ? '今天' : _date(_day),
                        style: t.typography.display,
                      ),
                      Text(
                        _day == _today ? '${_date(_day)} · $weekday' : weekday,
                        style: t.typography.label,
                      ),
                    ],
                  ),
                ),
              ),
              OxIconButton(
                icon: Icons.calendar_month_outlined,
                semanticLabel: '选择日期',
                tooltip: '选择日期',
                onPressed: _pickDay,
              ),
            ],
          ),
          SizedBox(height: t.spacing.sm),
          Row(
            children: [
              OxIconButton(
                icon: Icons.chevron_left_rounded,
                semanticLabel: '前一天',
                tooltip: '前一天',
                onPressed: _day.isAfter(DateTime(1970))
                    ? () => _goTo(DateUtils.addDaysToDate(_day, -1))
                    : null,
              ),
              Expanded(
                child: Center(
                  child: _day == _today
                      ? null
                      : OxButton(
                          label: '回到今天',
                          tone: OxButtonTone.secondary,
                          size: OxButtonSize.compact,
                          onPressed: () => _goTo(_today),
                        ),
                ),
              ),
              OxIconButton(
                icon: Icons.chevron_right_rounded,
                semanticLabel: '后一天',
                tooltip: '后一天',
                onPressed: _day == _today
                    ? null
                    : () => _goTo(DateUtils.addDaysToDate(_day, 1)),
              ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final agent = _agent;
    if (agent == null) {
      return const OxPageScaffold(
        title: '个人空间',
        children: [Text('Agent 资料已不可用。')],
      );
    }
    final t = OxThemeScope.of(context);
    final timeline = _timeline;
    final live = _liveSections(context);
    final rows = <Widget>[
      _dateHeader(context),
      ...live,
      OxCard(
        padding: EdgeInsets.zero,
        child: OxListTile(
          title: '阅读清单',
          leading: const Icon(Icons.menu_book_outlined, size: 19),
          showChevron: true,
          showDivider: false,
          onTap: () => showOxAgentReading(
            context,
            providers: widget.providers,
            agentId: agent.id,
            workflows: widget.workflows,
          ),
        ),
      ),
      if (timeline == null)
        const LinearProgressIndicator(semanticsLabel: '正在读取活动'),
      if (timeline != null) ...[
        if (timeline.events.isNotEmpty) const OxSectionHeader(title: '活动记录'),
        if (timeline.diaryProtected)
          OxListTile(
            title: '日记已加锁',
            leading: const Icon(Icons.lock_outline, size: 19),
            showDivider: false,
            showChevron: true,
            onTap: () => _openDiary(context),
          ),
        if (!timeline.diaryAvailable ||
            !timeline.communityAvailable ||
            !timeline.readingAvailable)
          Text(
            [
              if (!timeline.diaryAvailable) '日记暂不可读取',
              if (!timeline.communityAvailable) '社区活动暂不可读取',
              if (!timeline.readingAvailable) '阅读活动暂不可读取',
            ].join(' · '),
            style: t.typography.bodyMuted,
          ),
        if (live.isEmpty &&
            timeline.events.isEmpty &&
            timeline.diaryAvailable &&
            timeline.communityAvailable &&
            timeline.readingAvailable &&
            !timeline.diaryProtected)
          Text('这一天暂无活动', style: t.typography.bodyMuted),
      ],
    ];
    final events = timeline?.events ?? const <OxAgentDayEvent>[];
    return OxPageScaffold(
      title: '个人空间',
      subtitle: agent.name,
      showSubtitle: true,
      onRefresh: _read,
      scrollController: _scroll,
      listDelegate: SliverChildBuilderDelegate((context, index) {
        final content = index < rows.length
            ? Padding(
                padding: EdgeInsets.only(bottom: t.spacing.sm),
                child: rows[index],
              )
            : OxFadeSlideIn(
                key: ObjectKey(events[index - rows.length]),
                delayMs: ((index - rows.length) * 25).clamp(0, 125),
                child: _openEvent(context, events[index - rows.length]),
              );
        return Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: content,
          ),
        );
      }, childCount: rows.length + events.length),
    );
  }
}
