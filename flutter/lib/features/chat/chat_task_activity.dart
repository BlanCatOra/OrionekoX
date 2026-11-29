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
          !providers.agentUsesHarness(agent)) {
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
      final agent = providers.activeAgentById(run.agent);
      final config = agent == null || !providers.agentUsesHarness(agent)
          ? null
          : providers.resolveHarnessConfig(agent);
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
