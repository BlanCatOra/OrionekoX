part of 'chat_runtime_state.dart';

extension on OxChatRuntimeController {
  void _beginRemoteHarnessActivity(
    int token,
    String agent,
    OxHarnessConnectionConfig config, {
    int? lastSyncedAtMs,
  }) {
    _remoteHarnessRun = config.usesContainer
        ? null
        : (
            token: token,
            agent: agent,
            binding: config.memoryBinding,
            lastSyncedAtMs: lastSyncedAtMs,
          );
  }

  void _recordRemoteHarnessSync(int token, {OxHarnessReplay? confirmed}) {
    final run = _remoteHarnessRun;
    if (run == null || run.token != token) return;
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
    _remoteHarnessRun = (
      token: run.token,
      agent: run.agent,
      binding: run.binding,
      lastSyncedAtMs: lastSyncedAtMs,
    );
  }

  void _syncRemoteHarnessActivity() {
    final providers = _appProviders;
    if (_disposed || providers == null) return;
    final tasks = <OxAgentRemoteTask>[];

    void add(
      OxChatSessionMeta session,
      OxChatMessage reply,
      OxAgentRemotePhase phase,
      int? lastSyncedAtMs,
    ) {
      tasks.add((
        task: (
          agent: session.agentId,
          session: session.id,
          message: reply.id,
          turn: reply.turnId,
        ),
        sessionTitle: session.title,
        phase: phase,
        lastSyncedAtMs: lastSyncedAtMs,
      ));
    }

    final run = _remoteHarnessRun;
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
          config.memoryBinding == run.binding &&
          (!active.usesDesktopSettings || _terminalTarget(active) != null)) {
        final remotePhase = switch ((
          phase,
          _harnessApproval,
          run.lastSyncedAtMs,
        )) {
          (OxStreamPhase.reconnecting, _, _) => OxAgentRemotePhase.reconnecting,
          (_, final approval?, _)
              when approval.messageId == reply.id &&
                  reply.approvalStatus == OxApprovalStatus.pending =>
            OxAgentRemotePhase.awaitingApproval,
          (_, _, _?) => OxAgentRemotePhase.running,
          _ => OxAgentRemotePhase.connecting,
        };
        add(active, reply, remotePhase, run.lastSyncedAtMs);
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
        add(
          session,
          original,
          OxAgentRemotePhase.waitingToResume,
          replay.lastSyncedAtMs,
        );
      }
    }
    providers.agentPresence.updateRemoteTasks(this, tasks);
  }
}
