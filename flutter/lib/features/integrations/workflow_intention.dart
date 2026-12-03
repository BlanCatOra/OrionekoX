part of 'workflow_runtime.dart';

extension OxWorkflowIntention on OxWorkflowRuntime {
  String _executeContact(
    String agent,
    String session,
    String turn,
    Map<String, dynamic> args,
  ) {
    final owner = chat.appProviders?.activeAgentById(agent);
    final last = chat
        .messagesOf(session)
        .where((m) => m.isUser && !m.inputSource.isBackground)
        .lastOrNull;
    final rule = store.ownedContact(agent, session);
    if (_closed ||
        _headless ||
        rule == null ||
        owner == null ||
        last == null ||
        last.fromTranscript ||
        last.id != turn ||
        !owner.allowsAppToolCalls ||
        !chat.sessions.any(
          (s) =>
              s.id == session && s.agentId == agent && !s.usesDesktopSettings,
        ) ||
        !chat.appProviders!
            .toolsForAgent(owner, sessionId: session)
            .any((t) => t.name == OxAgentContactTool.name)) {
      throw StateError('只可在已授权的收件会话中安排主动联系。');
    }
    final request = OxAgentContactTool.parse(args);
    if (request.action == 'view') return jsonEncode(store.viewContact(rule));
    final plan = store.changeContact(
      agent,
      session,
      request.version,
      request.action,
      at: request.at,
      feeling: request.feeling,
      topic: request.topic,
    );
    _intentChanged(rule.id);
    return jsonEncode(plan);
  }

  void skipContact(OxWorkflowRule rule, String version) {
    store.changeContact(rule.agent, rule.session!, version, 'skip');
    _intentChanged(rule.id);
  }

  bool _contactFeedback(String agent, String session) {
    final rule = store.ownedContact(agent, session);
    if (rule == null) return false;
    if (store.contactFeedback(agent, session)) _intentChanged(rule.id);
    return true;
  }

  void _intentChanged(String rule) {
    final current = _current;
    if (current != null && current.rule == rule) {
      _stop(current.id, OxWorkflowStatus.skipped, '联系计划已更新。');
    }
    _scheduleChanged();
    unawaited(automation.rearm());
  }

  Future<void> _checkIntention(OxWorkflowRun run) async {
    final version = store.contactVersion(store.rule(run.rule)!);
    final sent = await chat.considerContact(
      _task(run),
      run.message!,
      store.contactPlan(run.rule),
      permitted: () =>
          !_closed &&
          _current?.id == run.id &&
          automation._composing != run.session &&
          store.maySendIntention(run, version),
      bindCancel: (cancel) => _cancelIntention = cancel,
      record: (feeling, topic, send) =>
          store.recordIntention(run, version, feeling, topic, send),
    );
    if (!sent && !_closed && _current?.id == run.id) {
      _stop(run.id, OxWorkflowStatus.skipped, '本次没有想发送的消息。');
    }
  }
}
