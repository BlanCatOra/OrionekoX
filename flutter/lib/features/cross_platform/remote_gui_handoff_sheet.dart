import 'dart:convert';
import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/harness/harness.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:ox_motion/ox_motion.dart';

import 'remote_harness_agents.dart';

class OxRemoteGuiHandoffSheet extends StatefulWidget {
  const OxRemoteGuiHandoffSheet._(this.providers);

  final OxAppProviders providers;

  static Future<void> show(BuildContext context, OxAppProviders providers) =>
      OxSheet.show<void>(
        context,
        title: '从电脑聊天继续',
        bodyHandlesScroll: true,
        child: OxRemoteGuiHandoffSheet._(providers),
      );

  @override
  State<OxRemoteGuiHandoffSheet> createState() =>
      _OxRemoteGuiHandoffSheetState();
}

typedef _Submission = ({String id, String text, int after});
typedef _ToolActivity = ({String name, bool? failed});

enum _Disclosure { thinking, tools }

class _OxRemoteGuiHandoffSheetState extends State<OxRemoteGuiHandoffSheet> {
  final _input = TextEditingController();
  final _timeline = ScrollController(keepScrollOffset: false);
  final _reply = StringBuffer();
  final _thinking = StringBuffer();
  final _tools = <_ToolActivity>[];
  String? _agentId, _notice;
  String? _turnStatus;
  OxHarnessConnectionConfig? _config;
  OxHarnessCall? _call;
  List<OxGuiShare>? _shares;
  OxGuiShare? _share;
  List<OxHarnessContinuation> _turns = const [];
  int _nextAfter = 0;
  int? _sendAfter;
  _Submission? _submission;
  _Disclosure? _disclosure;
  bool _sent = false;
  bool _permission = false;
  bool _following = true;
  bool _canReturnToLatest = false;
  bool _scrollScheduled = false;
  bool _jumping = false;

  List<OxAgentSummary> get _agents =>
      remoteHarnessAgents(widget.providers, requireAuth: true);
  bool get _busy => _call != null;
  bool get _remoteRunning => _turns.lastOrNull?.status == 'running';
  bool get _retry => _submission != null && !_sent;

  @override
  void initState() {
    super.initState();
    widget.providers.addListener(_configurationChanged);
    _timeline.addListener(_positionChanged);
  }

  @override
  void dispose() {
    widget.providers.removeListener(_configurationChanged);
    _detach();
    _input.dispose();
    _timeline.dispose();
    super.dispose();
  }

  void _detach() {
    final call = _call;
    _call = null;
    call?.detach();
  }

  void _leaveShare() {
    _detach();
    _share = null;
    _turns = const [];
    _nextAfter = 0;
    _sendAfter = null;
    _following = true;
    _canReturnToLatest = false;
    _clearSubmission();
    _input.clear();
    _notice = null;
  }

  void _clearSubmission() {
    _submission = null;
    _sent = false;
    _clearTurnProgress();
  }

  void _clearTurnProgress() {
    _reply.clear();
    _thinking.clear();
    _tools.clear();
    _turnStatus = null;
    _permission = false;
    _disclosure = null;
  }

  void _receiveProgress(OxHarnessCall call, OxHarnessEvent event) {
    if (!_current(call) || _sent) return;
    switch (event.type) {
      case 'status' when event.state == 'thinking' || event.state == 'working':
        if (_turnStatus != event.state) {
          setState(() => _turnStatus = event.state);
        }
      case 'thinking':
        setState(() {
          _turnStatus = 'thinking';
          _thinking.write(event.text);
        });
      case 'tool_call':
        setState(() => _tools.add((name: event.name, failed: null)));
      case 'tool_result':
        setState(() {
          final index = _tools.indexWhere(
            (tool) => tool.name == event.name && tool.failed == null,
          );
          final result = (name: event.name, failed: event.isError);
          if (index < 0) {
            _tools.add(result);
          } else {
            _tools[index] = result;
          }
        });
      case 'permission':
        if (!_permission) setState(() => _permission = true);
    }
  }

  void _positionChanged() {
    if (_jumping || !_timeline.hasClients) return;
    final position = _timeline.position;
    if (!position.hasContentDimensions) return;
    _following = position.extentAfter <= 2;
    _scheduleFollow();
  }

  void _scheduleFollow() {
    if (_scrollScheduled) return;
    _scrollScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scrollScheduled = false;
      if (!mounted || _share == null || !_timeline.hasClients) return;
      final position = _timeline.position;
      if (!position.hasContentDimensions) return;
      if (_following &&
          !position.isScrollingNotifier.value &&
          position.extentAfter > 0) {
        _jumping = true;
        try {
          position.jumpTo(position.maxScrollExtent);
        } finally {
          _jumping = false;
        }
      }
      final canReturn = position.extentAfter > 2;
      if (canReturn != _canReturnToLatest) {
        setState(() => _canReturnToLatest = canReturn);
      }
    });
  }

  void _returnToLatest() {
    FocusScope.of(context).unfocus();
    setState(() => _following = true);
    _scheduleFollow();
  }

  void _configurationChanged() {
    final selected = widget.providers.activeAgentById(_agentId ?? '');
    if (_config != null &&
        (selected == null ||
            widget.providers.resolveHarnessConfig(selected).memoryBinding !=
                _config!.memoryBinding)) {
      setState(() {
        _leaveShare();
        _agentId = null;
        _config = null;
        _shares = null;
        _notice = '电脑连接已更改，请重新选择远端 Agent。';
      });
    } else if (_share == null) {
      setState(() {});
    }
  }

  bool _current(OxHarnessCall call) =>
      mounted && identical(call, _call) && !call.isCancelled;

  Future<void> _request(
    Future<void> Function(OxHarnessConnectionConfig, OxHarnessCall) request,
    String fallback,
  ) async {
    final config = _config;
    if (_busy || config == null) return;
    final call = OxHarnessCall();
    setState(() {
      _call = call;
      _notice = null;
    });
    try {
      await request(config, call);
    } on Exception catch (error) {
      if (_current(call)) {
        setState(
          () =>
              _notice = error is OxHarnessException ? error.message : fallback,
        );
      }
    } finally {
      if (_current(call)) setState(() => _call = null);
    }
  }

  Future<void> _chooseAgent(OxAgentSummary agent) async {
    if (_agentId == agent.id) return;
    setState(() {
      _leaveShare();
      _agentId = agent.id;
      _config = widget.providers.resolveHarnessConfig(agent);
      _shares = null;
    });
    await _listShares();
  }

  Future<void> _listShares() => _request((config, call) async {
    final shares = await widget.providers.harnessService.listGuiShares(
      config,
      call: call,
    );
    if (_current(call)) setState(() => _shares = shares);
  }, '未能读取电脑分享的聊天，请检查连接后重试。');

  Future<void> _chooseShare(OxGuiShare share) async {
    if (_busy) return;
    setState(() => _share = share);
    await _refreshHistory();
  }

  Future<void> _refreshHistory() async {
    final share = _share;
    if (_busy || share == null) return;
    setState(() => _sendAfter = null);
    await _request(
      (config, call) => _readHistory(config, share, call, after: _nextAfter),
      '未能读取电脑聊天历史，请检查连接后重试。',
    );
  }

  Future<void> _readHistory(
    OxHarnessConnectionConfig config,
    OxGuiShare share,
    OxHarnessCall call, {
    required int after,
  }) async {
    var cursor = after;
    final turns = _turns.where((turn) => turn.seq <= after).toList();
    while (_current(call)) {
      final page = await widget.providers.harnessService.readGuiHistory(
        config,
        share,
        after: cursor,
        call: call,
      );
      if (!_current(call)) return;
      if (page.hasMore && page.nextAfter <= cursor) {
        throw OxHarnessException('电脑聊天的历史游标无效，请刷新历史。');
      }
      turns.removeWhere((turn) => turn.seq <= page.retainedAfter);
      turns.addAll(page.turns);
      if (page.hasMore) {
        cursor = page.nextAfter;
        continue;
      }
      setState(() {
        _turns = turns;
        _nextAfter = page.nextAfter;
        _sendAfter = _remoteRunning ? null : page.after;
        _reconcileSubmission(page);
      });
      return;
    }
  }

  void _reconcileSubmission(OxGuiHistoryPage page) {
    final pending = _submission;
    if (pending == null) return;
    final match = _turns.where((turn) => turn.turnId == pending.id).firstOrNull;
    if (match != null && match.isTerminal) {
      if (match.status == 'completed') {
        _input.clear();
      } else {
        _notice = '电脑上的本轮未完成，已保留输入。';
      }
      _clearSubmission();
    } else if (match == null &&
        !_sent &&
        page.after > pending.after &&
        page.retainedAfter <= pending.after) {
      _notice = '电脑聊天已更新，已保留输入。';
      _clearSubmission();
    }
  }

  Future<void> _send() async {
    final share = _share;
    final text = _input.text;
    if (_busy || share == null || _sent || text.trim().isEmpty) return;
    final after = _sendAfter;
    if (_submission == null && after == null) return;
    if (_submission == null &&
        utf8.encode(jsonEncode(text)).length > 512 * 1024) {
      setState(() => _notice = '这条消息超出主机的长度上限，请缩短后发送。');
      return;
    }
    final submission =
        _submission ?? (id: _newTurnId(), text: text, after: after!);
    FocusScope.of(context).unfocus();
    setState(() {
      _submission = submission;
      _clearTurnProgress();
      _following = true;
    });
    await _request((config, call) async {
      final answer = await widget.providers.harnessService.continueGuiShare(
        config,
        share,
        after: submission.after,
        turnId: submission.id,
        text: submission.text,
        call: call,
        onText: (chunk) {
          if (_current(call) && !_sent) setState(() => _reply.write(chunk));
        },
        onEvent: (event) => _receiveProgress(call, event),
      );
      if (!_current(call)) return;
      setState(() {
        _sent = true;
        _reply
          ..clear()
          ..write(answer);
        _input.clear();
        _sendAfter = null;
      });
      try {
        await _readHistory(config, share, call, after: submission.after);
      } on Exception {
        throw OxHarnessException('电脑已完成回复，请刷新历史后继续。');
      }
    }, '连接中断，已保留输入。重试会接续同一条消息。');
  }

  String _newTurnId() {
    final random = Random.secure();
    return List.generate(
      16,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
  }

  @override
  Widget build(BuildContext context) {
    final share = _share;
    return PopScope(
      onPopInvokedWithResult: (popped, _) {
        if (popped) _detach();
      },
      child: share == null ? _chooseChat(context) : _chat(context, share),
    );
  }

  Widget _chooseChat(BuildContext context) {
    final t = OxThemeScope.of(context);
    final agents = _agents;
    return ListView(
      primary: false,
      shrinkWrap: true,
      children: [
        Text(
          agents.isEmpty
              ? '请先在 Agent 的 Harness 连接中配对电脑。'
              : '选择远端 Agent，查看电脑分享的聊天。',
          style: t.typography.body,
        ),
        for (final agent in agents)
          OxRemoteHarnessAgentTile(
            agent: agent,
            selected: agent.id == _agentId,
            onTap: () async => _chooseAgent(agent),
          ),
        if (_busy) _status(context, '正在读取共享聊天…'),
        if (_notice case final notice?) _status(context, notice),
        if (_shares?.isEmpty == true) _status(context, '电脑当前没有分享的聊天。'),
        for (final share in _shares ?? <OxGuiShare>[])
          OxListTile(
            key: ValueKey(share.id),
            title: share.title.isEmpty ? '电脑聊天' : share.title,
            subtitle: [
              oxHarnessLabel(share.harness),
              share.model,
            ].where((label) => label.isNotEmpty).join(' · '),
            onTap: _busy ? null : () async => _chooseShare(share),
          ),
        if (_config != null && !_busy)
          Align(
            alignment: Alignment.centerLeft,
            child: OxButton(
              label: '刷新分享',
              tone: OxButtonTone.ghost,
              onPressed: _listShares,
            ),
          ),
      ],
    );
  }

  Widget _chat(BuildContext context, OxGuiShare share) {
    final t = OxThemeScope.of(context);
    final submission = _submission;
    final reply = _reply.toString();
    final thinking = _thinking.toString();
    final hasProgress =
        thinking.trim().isNotEmpty || _tools.isNotEmpty || _permission;
    _scheduleFollow();
    final history = [
      for (final turn in _turns)
        Column(
          key: ValueKey(turn.turnId),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (turn.userText.isNotEmpty) _message(context, '你', turn.userText),
            if (turn.assistantText.isNotEmpty)
              _message(context, '电脑回复', turn.assistantText),
            if (!turn.isTerminal) _status(context, '电脑正在回复。'),
            if (turn.isTerminal && turn.status != 'completed')
              _status(context, '这轮未完成。'),
          ],
        ),
      if (submission != null)
        Column(
          key: ValueKey('pending:${submission.id}'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!_turns.any((turn) => turn.turnId == submission.id))
              _message(context, '你', submission.text),
            if (hasProgress) _progress(context, thinking),
            if (reply.isNotEmpty)
              _message(context, '电脑回复', reply, live: true)
            else if (!hasProgress && _busy && !_sent)
              _status(context, switch (_turnStatus) {
                'thinking' => '正在思考…',
                'working' => '正在处理…',
                _ => '等待回复…',
              }),
          ],
        ),
      if (_turns.isEmpty && submission == null && _sendAfter != null)
        _status(context, '本次分享还没有接续记录。'),
    ];
    final heading = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          share.title.isEmpty ? '电脑聊天' : share.title,
          style: t.typography.label,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        Text('临时接续 · 消息发送到电脑原聊天', style: t.typography.bodyMuted),
      ],
    );
    final composer = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_busy && (submission == null || _sent)) _status(context, '正在读取历史…'),
        if (_notice case final notice?) _status(context, notice),
        if (submission == null) ...[
          OxTextField(
            label: '下一条消息',
            controller: _input,
            enabled: !_busy,
            maxLines: 3,
            minLines: 1,
            onChanged: (_) => setState(() {}),
          ),
          SizedBox(height: t.spacing.sm),
        ],
        Wrap(
          spacing: t.spacing.sm,
          runSpacing: t.spacing.xs,
          children: [
            if (submission == null || _retry && !_busy)
              OxButton(
                label: _retry ? '重试发送' : '发送',
                onPressed:
                    !_busy &&
                        (_retry || _sendAfter != null) &&
                        _input.text.trim().isNotEmpty
                    ? _send
                    : null,
              ),
            OxButton(
              label: '刷新历史',
              tone: OxButtonTone.ghost,
              onPressed: _busy ? null : _refreshHistory,
            ),
            OxButton(
              label: '更换聊天',
              tone: OxButtonTone.ghost,
              onPressed: () {
                FocusScope.of(context).unfocus();
                setState(_leaveShare);
              },
            ),
            OxButton(
              label: '结束接续',
              tone: OxButtonTone.secondary,
              onPressed: () => Navigator.pop(context),
            ),
          ],
        ),
      ],
    );
    return LayoutBuilder(
      builder: (context, bounds) {
        final compact =
            bounds.maxHeight < 340 ||
            MediaQuery.textScalerOf(context).scale(16) > 22;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!compact) heading,
            Expanded(
              key: const ValueKey('handoff-timeline'),
              child: NotificationListener<ScrollMetricsNotification>(
                onNotification: (notification) {
                  if (notification.depth == 0) _scheduleFollow();
                  return false;
                },
                child: ListView(
                  primary: false,
                  key: ValueKey(share.id),
                  controller: _timeline,
                  padding: EdgeInsets.symmetric(vertical: t.spacing.xs),
                  children: [
                    if (compact) heading,
                    ...history,
                    if (compact) composer,
                  ],
                ),
              ),
            ),
            if (_canReturnToLatest)
              Align(
                alignment: Alignment.centerRight,
                child: OxButton(
                  label: '回到最新',
                  size: OxButtonSize.compact,
                  tone: OxButtonTone.ghost,
                  onPressed: _returnToLatest,
                ),
              ),
            if (!compact) composer,
          ],
        );
      },
    );
  }

  Widget _progress(BuildContext context, String thinking) {
    final t = OxThemeScope.of(context);
    Widget disclosure(
      _Disclosure kind,
      String title,
      Widget body, {
      String? subtitle,
    }) {
      final open = _disclosure == kind;
      return OxElasticAccordion(
        title: title,
        subtitle: open ? null : subtitle,
        expanded: open,
        onToggle: () => setState(() {
          _following = false;
          _disclosure = open ? null : kind;
        }),
        titleStyle: t.typography.label,
        subtitleStyle: t.typography.bodyMuted,
        chevronColor: t.colors.contentSecondary,
        bodyPadding: EdgeInsets.only(bottom: t.spacing.sm),
        headerPadding: EdgeInsets.symmetric(vertical: t.spacing.md),
        body: body,
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (thinking.trim().isNotEmpty)
          disclosure(
            _Disclosure.thinking,
            '公开思考',
            _LiveText(
              text: thinking,
              style: t.typography.bodyMuted,
              onSelect: () => _following = false,
            ),
          ),
        if (_tools.isNotEmpty)
          disclosure(
            _Disclosure.tools,
            '工具动态 · ${_tools.length}',
            subtitle: '${_toolName(_tools.last)} · ${_toolState(_tools.last)}',
            Column(
              children: [
                for (final tool in _tools)
                  Padding(
                    padding: EdgeInsets.symmetric(vertical: t.spacing.xs),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            _toolName(tool),
                            style: t.typography.body,
                          ),
                        ),
                        SizedBox(width: t.spacing.sm),
                        Text(_toolState(tool), style: t.typography.bodyMuted),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        if (_permission) _status(context, '请在电脑处理审批。'),
      ],
    );
  }

  String _toolName(_ToolActivity tool) =>
      tool.name.isEmpty ? '工具调用' : tool.name;

  String _toolState(_ToolActivity tool) => switch (tool.failed) {
    true => '失败',
    false => '已完成',
    null => '运行中',
  };

  Widget _status(BuildContext context, String text) {
    final t = OxThemeScope.of(context);
    return Padding(
      padding: EdgeInsets.symmetric(vertical: t.spacing.xs),
      child: Semantics(
        liveRegion: true,
        child: Text(text, style: t.typography.bodyMuted),
      ),
    );
  }

  Widget _message(
    BuildContext context,
    String label,
    String text, {
    bool live = false,
  }) {
    final t = OxThemeScope.of(context);
    return Padding(
      padding: EdgeInsets.symmetric(vertical: t.spacing.xs),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: t.typography.label),
          if (live)
            _LiveText(
              text: text,
              style: t.typography.resolvedBodyReading,
              onSelect: () => _following = false,
            )
          else
            SelectableText(text, style: t.typography.resolvedBodyReading),
        ],
      ),
    );
  }
}

/// 流式增量追加时保留用户正在阅读或复制的选区。
class _LiveText extends StatefulWidget {
  const _LiveText({
    required this.text,
    required this.style,
    required this.onSelect,
  });

  final String text;
  final TextStyle style;
  final VoidCallback onSelect;

  @override
  State<_LiveText> createState() => _LiveTextState();
}

class _LiveTextState extends State<_LiveText> {
  late final _controller = TextEditingController(text: widget.text);
  TextSelection? _lastSelection;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_selectionChanged);
  }

  void _selectionChanged() {
    final selection = _controller.selection;
    if (_lastSelection != selection &&
        selection.isValid &&
        !selection.isCollapsed) {
      widget.onSelect();
    }
    _lastSelection = selection;
  }

  @override
  void didUpdateWidget(_LiveText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.text == oldWidget.text) return;
    final selection = _controller.selection;
    final keepSelection =
        selection.isValid &&
        selection.end <= oldWidget.text.length &&
        selection.end <= widget.text.length &&
        widget.text.startsWith(
          oldWidget.text.substring(selection.start, selection.end),
          selection.start,
        );
    _controller.value = TextEditingValue(
      text: widget.text,
      selection: keepSelection
          ? selection
          : const TextSelection.collapsed(offset: -1),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TextField(
    controller: _controller,
    readOnly: true,
    showCursor: false,
    keyboardType: TextInputType.none,
    decoration: null,
    maxLines: null,
    scrollPadding: EdgeInsets.zero,
    style: widget.style,
  );
}
