import 'dart:convert';
import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/harness/harness.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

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

class _OxRemoteGuiHandoffSheetState extends State<OxRemoteGuiHandoffSheet> {
  final _input = TextEditingController();
  final _reply = StringBuffer();
  String? _agentId, _notice;
  OxHarnessConnectionConfig? _config;
  OxHarnessCall? _call;
  List<OxGuiShare>? _shares;
  OxGuiShare? _share;
  List<OxHarnessContinuation> _turns = const [];
  int _nextAfter = 0;
  int? _sendAfter;
  _Submission? _submission;
  bool _sent = false;

  List<OxAgentSummary> get _agents =>
      remoteHarnessAgents(widget.providers, requireAuth: true);
  bool get _busy => _call != null;
  bool get _remoteRunning => _turns.lastOrNull?.status == 'running';
  bool get _retry => _submission != null && !_sent;

  @override
  void initState() {
    super.initState();
    widget.providers.addListener(_configurationChanged);
  }

  @override
  void dispose() {
    widget.providers.removeListener(_configurationChanged);
    _detach();
    _input.dispose();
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
    _clearSubmission();
    _input.clear();
    _notice = null;
  }

  void _clearSubmission() {
    _submission = null;
    _sent = false;
    _reply.clear();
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
      _reply.clear();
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
          if (_current(call)) setState(() => _reply.write(chunk));
        },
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
        if (_busy) const LinearProgressIndicator(),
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
    final history = [
      if (submission != null) ...[
        if (reply.isNotEmpty) _message(context, '电脑回复', reply),
        if (!_turns.any((turn) => turn.turnId == submission.id))
          _message(context, '你', submission.text),
      ],
      for (final turn in _turns.reversed)
        Column(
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
        if (_busy) const LinearProgressIndicator(),
        if (_notice case final notice?) _status(context, notice),
        OxTextField(
          label: '下一条消息',
          controller: _input,
          enabled: !_busy && _submission == null,
          maxLines: 3,
          minLines: 1,
          onChanged: (_) => setState(() {}),
        ),
        SizedBox(height: t.spacing.sm),
        Wrap(
          spacing: t.spacing.sm,
          runSpacing: t.spacing.xs,
          children: [
            OxButton(
              label: _retry && !_busy ? '重试发送' : '发送',
              onPressed:
                  !_busy &&
                      !_sent &&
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
        if (bounds.maxHeight < 340 ||
            MediaQuery.textScalerOf(context).scale(16) > 22) {
          return ListView(
            primary: false,
            reverse: true,
            key: ValueKey(share.id),
            children: [composer, heading, ...history],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            heading,
            Expanded(
              child: ListView(
                primary: false,
                reverse: true,
                key: ValueKey(share.id),
                children: history,
              ),
            ),
            composer,
          ],
        );
      },
    );
  }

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

  Widget _message(BuildContext context, String label, String text) {
    final t = OxThemeScope.of(context);
    return Padding(
      padding: EdgeInsets.symmetric(vertical: t.spacing.xs),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: t.typography.label),
          SelectableText(text, style: t.typography.resolvedBodyReading),
        ],
      ),
    );
  }
}
