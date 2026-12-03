part of 'chat_runtime_state.dart';

extension on OxChatRuntimeController {
  void _beginHarnessActivity(
    int token,
    String agent,
    OxHarnessConnectionConfig config, {
    int? lastSyncedAtMs,
  }) {
    _harnessReply?._markAgentTaskStage(null);
    _harnessActivityRun = (
      token: token,
      agent: agent,
      binding: config.memoryBinding,
      usesContainer: config.usesContainer,
      lastSyncedAtMs: lastSyncedAtMs,
    );
  }

  void _recordRemoteHarnessSync(int token, {OxHarnessReplay? confirmed}) {
    final run = _harnessActivityRun;
    if (run == null || run.usesContainer || run.token != token) return;
    final at = DateTime.now();
    final lastSyncedAtMs = math.max(
      run.lastSyncedAtMs ?? 0,
      at.millisecondsSinceEpoch,
    );
    final replay = confirmed ?? _harnessReplay ?? _desktopWatchReplay;
    if (replay != null &&
        replay.turn.isNotEmpty &&
        replay.owner == _harnessSessionId &&
        replay.reply == _harnessReply?.id) {
      replay.noteSync(DateTime.fromMillisecondsSinceEpoch(lastSyncedAtMs));
    }
    _harnessActivityRun = (
      token: run.token,
      agent: run.agent,
      binding: run.binding,
      usesContainer: false,
      lastSyncedAtMs: lastSyncedAtMs,
    );
  }

  void _syncAgentTaskActivity() {
    final providers = _appProviders;
    if (_disposed || providers == null) return;
    final remoteTasks = <OxAgentRemoteTask>[];
    final localTasks = <OxAgentConversationTask>[];

    OxChatTaskRef taskRef(OxChatSessionMeta session, OxChatMessage reply) => (
      agent: session.agentId,
      session: session.id,
      message: reply.id,
      turn: reply.turnId,
    );

    void addRemote(
      OxChatSessionMeta session,
      OxChatMessage reply,
      OxAgentRemotePhase phase,
      int? lastSyncedAtMs,
    ) {
      remoteTasks.add((
        task: taskRef(session, reply),
        sessionTitle: session.title,
        phase: phase,
        stage: phase == OxAgentRemotePhase.running
            ? reply._agentTaskStage
            : null,
        lastSyncedAtMs: lastSyncedAtMs,
      ));
    }

    void addLocal(
      OxChatSessionMeta session,
      OxChatMessage reply,
      OxAgentConversationSource source,
    ) {
      localTasks.add((
        task: taskRef(session, reply),
        sessionTitle: session.title,
        source: source,
        stage: reply._agentTaskStage,
        updatedAtMs: reply._agentTaskUpdatedAtMs,
      ));
    }

    final api = _streamingTarget;
    final owner = api?._apiActivityOwner;
    if (api != null &&
        owner != null &&
        phase == OxStreamPhase.streaming &&
        _activeStreamToken != null &&
        streamingSessionId == owner.sessionId &&
        api.deliveryState == 'streaming' &&
        api.turnId.isNotEmpty &&
        _sessionMessages[owner.sessionId]?.contains(api) == true) {
      final session = sessions
          .where(
            (row) => row.id == owner.sessionId && row.agentId == owner.agentId,
          )
          .firstOrNull;
      final agent = providers.activeAgentById(owner.agentId);
      if (session != null &&
          agent != null &&
          harnessConfigForSession(session) == null) {
        addLocal(session, api, OxAgentConversationSource.api);
      }
    }

    final run = _harnessActivityRun;
    final reply = _harnessReply;
    final active = sessions.where((s) => s.id == _harnessSessionId).firstOrNull;
    if (run != null &&
        run.token == _activeStreamToken &&
        reply != null &&
        reply.deliveryState == 'streaming' &&
        reply.turnId.isNotEmpty &&
        active != null &&
        active.agentId == run.agent &&
        _sessionMessages[active.id]?.contains(reply) == true) {
      final config = harnessConfigForSession(active);
      if (config != null &&
          config.isConfigured &&
          config.usesContainer == run.usesContainer &&
          config.memoryBinding == run.binding &&
          (!active.usesDesktopSettings || _terminalTarget(active) != null)) {
        if (run.usesContainer) {
          if (phase == OxStreamPhase.streaming) {
            addLocal(active, reply, OxAgentConversationSource.ubuntu);
          }
        } else {
          final remotePhase = switch ((
            phase,
            _harnessApproval,
            run.lastSyncedAtMs,
          )) {
            (OxStreamPhase.reconnecting, _, _) =>
              OxAgentRemotePhase.reconnecting,
            (_, final approval?, _)
                when approval.messageId == reply.id &&
                    reply.approvalStatus == OxApprovalStatus.pending =>
              OxAgentRemotePhase.awaitingApproval,
            (_, _, _?) => OxAgentRemotePhase.running,
            _ => OxAgentRemotePhase.connecting,
          };
          addRemote(active, reply, remotePhase, run.lastSyncedAtMs);
        }
      }
    }

    for (final session in sessions) {
      if (identical(session, active) || session._endingTerminalReplay) continue;
      final saved = _harnessReplay;
      final replay =
          session._parkedTerminalReplay ??
          (saved?.owner == session.id ? saved : null);
      if (replay == null || !_matchesReplayOwner(replay)) continue;
      final original = _savedReplayReply(replay);
      if (original != null) {
        addRemote(
          session,
          original,
          OxAgentRemotePhase.waitingToResume,
          replay.lastSyncedAtMs,
        );
      }
    }
    providers.agentPresence.updateConversationTasks(this, localTasks);
    providers.agentPresence.updateRemoteTasks(this, remoteTasks);
  }
}

typedef OxPendingNotice = ({
  OxChatTaskRef task,
  Object request,
  String stage,
  String tool,
  String summary,
  bool actionable,
  bool busy,
});

/// Match a live request, including separate calls in the same reply.
extension OxPendingTaskNotices on OxChatRuntimeController {
  Iterable<OxPendingNotice> get pendingNotices sync* {
    if (_pendingUserQuestion != null || _pendingMcpConnection != null ||
        _pendingCredentialRequest != null || _pendingMcpElicitation != null) {
      for (final item in _agentRequests()) {
        if (item.kind == OxAgentRequestKind.approval) continue;
        final reply = notificationMessage(item.task);
        if (reply == null) continue;
        yield (
          task: item.task, request: reply, stage: item.kind.label, tool: '',
          summary: switch (item.kind) {
            OxAgentRequestKind.credential => '凭据授权',
            OxAgentRequestKind.connection => '连接服务',
            _ => '返回对话回答',
          },
          actionable: false, busy: true,
        );
      }
    }
    for (final entry in _pendingApprovals.values) {
      final task = (agent: entry.toolContext.agentId, session: entry.sessionId,
          message: entry.reply.id, turn: entry.reply.turnId);
      if (!identical(notificationMessage(task), entry.reply) ||
          entry.reply.approvalStatus != OxApprovalStatus.pending ||
          entry.conversation.pet?.active == false) continue;
      final trace = entry.roundCalls[entry.pendingIndex].trace;
      final summary = trace.mcpLabel.isEmpty
          ? approvalNoticeSummary(trace.toolName, trace.argsSummary)
          : null;
      yield (
        task: task, request: entry, stage: '待审批',
        tool: trace.mcpLabel.isEmpty ? trace.toolName : trace.mcpLabel,
        summary: summary ?? '', actionable: summary != null,
        busy: _activeOperationToken != null || _activeCompactToken != null,
      );
    }
    final remote = _harnessApproval;
    final reply = _harnessReply;
    if (remote == null || reply == null || remote.messageId != reply.id ||
        reply.approvalStatus != OxApprovalStatus.pending ||
        phase == OxStreamPhase.reconnecting) return;
    final session = sessions.where((s) => s.id == _harnessSessionId).firstOrNull;
    if (session == null) return;
    final task = (agent: session.agentId, session: session.id, message: reply.id, turn: reply.turnId);
    if (!identical(notificationMessage(task), reply)) return;
    yield (
      task: task, request: remote, stage: '待审批', tool: '终端工具',
      summary: remote.error == null ? '' : '提交失败，请重试',
      actionable: false, busy: remote.submitting,
    );
  }
}

String? approvalNoticeSummary(String tool, String arguments) {
  if (arguments.length > 512) return null;
  try {
    final args = jsonDecode(arguments);
    if (args is! Map) return null;
    final action = args['action'];
    final value = args['value'];
    final enabled = args['enabled'];
    String? target(String? label, Object? value) {
      if (label == null || value is! String || value.isEmpty ||
          value.runes.length > 50 ||
          RegExp(r'[\x00-\x1f\x7f\u202a-\u202e\u2066-\u2069]').hasMatch(value)) return null;
      return '$label · $value';
    }
    if (tool == OxAgentIdentityTool.update) {
      return target('更新资料', OxAgentIdentityTool.previewUpdate(arguments)
          .replaceAll('\n', ' · '));
    }
    if (tool == OxAgentIdentityTool.read) {
      return args['view'] == true ? '查看自己的头像' : '读取自己的资料';
    }
    if (tool == 'phone_files') {
      return switch (action) {
        'list' => target('查看目录', args['path'] == '' ? '/' : args['path'] ?? '/'),
        'read' => target('读取文件', args['path']),
        _ => null,
      };
    }
    if (tool != 'phone_system') return null;
    return switch (action) {
      'set_media_volume' when value is int => '媒体音量调至 $value%',
      'set_brightness' when value is int => '屏幕亮度调至 $value%',
      'set_auto_brightness' when enabled is bool =>
        enabled ? '开启自动亮度' : '关闭自动亮度',
      'set_flashlight' when enabled is bool => enabled ? '打开手电筒' : '关闭手电筒',
      'open_app' => target('打开应用', args['query'] ?? args['package_name']),
      'find_app' => target('查找应用', args['query']),
      'status' => '查看设备状态',
      'internet' => '打开网络设置',
      'bluetooth' => '打开蓝牙设置',
      'display' => '打开显示设置',
      'volume' => '打开音量设置',
      'battery' => '打开电池设置',
      'home' => '返回桌面',
      'back' => '返回上一页',
      'recents' => '查看最近任务',
      'quick_settings' => '展开快捷设置',
      _ => null,
    };
  } on FormatException {
    return null;
  }
}
