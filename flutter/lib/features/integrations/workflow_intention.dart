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
    final viewed = _contactReads[last];
    final request = OxAgentContactTool.parse({
      if (args['action'] != 'view' && viewed != null) 'version': viewed,
      ...args,
    });
    if (request.action == 'view') {
      final snapshot = store.viewContact(rule);
      _contactReads[last] = snapshot['version'] as String;
      return jsonEncode(snapshot);
    }
    final plan = store.changeContact(
      agent,
      session,
      request.version,
      request.action,
      at: request.at,
      feeling: request.feeling,
      topic: request.topic,
      intent: request.intent,
    );
    _contactReads[last] = null;
    _intentChanged(rule.id);
    return jsonEncode(plan);
  }

  void skipContact(OxWorkflowRule rule, String version, {bool forget = false}) {
    store.changeContact(
      rule.agent,
      rule.session!,
      version,
      'skip',
      forget: forget,
      user: true,
    );
    if (forget) chat.forgetPendingContactFeedback(rule.agent, rule.session!);
    _intentChanged(rule.id);
  }

  bool Function()? _contactFeedback(
    String agent,
    String session,
    List<String> interactions,
  ) {
    final rule = store.ownedContact(agent, session);
    if (rule == null) return null;
    final before = store.contactVersion(rule);
    store.contactFeedback(agent, session, interactions: interactions);
    if (store.contactVersion(rule) != before) _intentChanged(rule.id);
    final action = store.contactPlan(rule.id)['action'];
    final afterContact = store.contactCount(rule.id) > 0;
    final imminent =
        rule.nextMs != null &&
        rule.nextMs! - DateTime.now().millisecondsSinceEpoch < 60000;
    if (interactions.isEmpty ||
        action == 'skip' ||
        imminent ||
        (!afterContact && (action != 'plan' || rule.nextMs == null))) {
      return null;
    }
    final version = store.contactVersion(rule);
    // A gesture in a live conversation is distinct from a later appointment.
    return () {
      if (_closed ||
          automation._composing == session ||
          store.policy.quiet(DateTime.now().hour))
        return false;
      final current = store.ownedContact(agent, session);
      return current != null &&
          current.id == rule.id &&
          current.nextMs == rule.nextMs &&
          store.contactVersion(current) == version;
    };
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
      store.viewContact(store.rule(run.rule)!),
      permitted: () =>
          !_closed &&
          _current?.id == run.id &&
          automation._composing != run.session &&
          store.maySendIntention(run, version),
      bindCancel: (cancel) => _cancelIntention = cancel,
      record: (feeling, topic, send, pace, repeated, next) => store.recordIntention(
        run,
        version,
        feeling,
        topic,
        send,
        pace: pace,
        repeated: repeated,
        next: next,
      ),
    );
    if (!sent && !_closed && _current?.id == run.id) {
      _stop(
        run.id,
        OxWorkflowStatus.skipped,
        store.contactPlan(run.rule)['repeated'] == true
            ? '与近期回复重复，已跳过。'
            : '本次没有想发送的消息。',
      );
    }
  }
}
