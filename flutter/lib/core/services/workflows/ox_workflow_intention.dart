part of 'ox_workflow_store.dart';

enum OxContactMode { interval, mood, both }

extension OxContactIntention on OxWorkflowStore {
  OxContactMode contactMode(String id) =>
      OxContactMode.values[_contactNumber('contact-mode:$id') ?? 0];

  OxWorkflowRule? ownedContact(String agent, String session) {
    final rows = _db.select(
      "SELECT * FROM workflow_rule WHERE agent=? AND session=? AND enabled=1 AND deleted=0 AND trigger='idle'",
      [agent, session],
    );
    if (rows.length != 1) return null;
    final r = OxWorkflowRule._(rows.single);
    return contactMode(r.id) != OxContactMode.interval &&
            contactEnabled(r.id) &&
            _contactNumber('contact-agent:${r.id}') == r.revision
        ? r
        : null;
  }

  Map<String, dynamic> contactPlan(String id) {
    final rows = _db.select(
      'SELECT value FROM workflow_schedule_meta WHERE key=?',
      ['contact-plan:$id'],
    );
    return rows.isEmpty
        ? {}
        : jsonDecode(rows.single['value'] as String) as Map<String, dynamic>;
  }

  void _putPlan(String id, Map<String, dynamic> plan) {
    _db.execute(
      'INSERT OR REPLACE INTO workflow_schedule_meta(key,value) VALUES(?,?)',
      ['contact-plan:$id', jsonEncode(plan)],
    );
    _setContactNumber(
      'contact-version:$id',
      (_contactNumber('contact-version:$id') ?? 0) + 1,
    );
  }

  String contactVersion(OxWorkflowRule r) =>
      '${r.id}-${r.revision}-${_contactNumber("contact-version:${r.id}") ?? 0}';

  void _setContactTime(String id, int? ms) =>
      _db.execute('UPDATE workflow_rule SET next_ms=? WHERE id=?', [ms, id]);

  void _resetIntent(OxWorkflowRule r, int now) {
    final cooldown = contactCount(r.id) > 0
        ? _contactNumber('contact-min:${r.id}') ?? 0
        : 0;
    final earliest = max(now + r.minutes * 60000, cooldown);
    _setContactNumber('contact-min:${r.id}', earliest);
    _putPlan(r.id, {});
    _setContactTime(
      r.id,
      !r.enabled || contactMode(r.id) == OxContactMode.mood ? null : earliest,
    );
  }

  Map<String, dynamic> viewContact(OxWorkflowRule r) {
    String? time(int? ms) => ms == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(
            ms,
            isUtc: true,
          ).toIso8601String();
    final p = policy;
    final next = r.nextMs;
    final date = next == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(next);
    return {
      'version': contactVersion(r),
      'enabled': contactEnabled(r.id),
      'mode': contactMode(r.id).name,
      'earliest': time(_contactNumber('contact-min:${r.id}')),
      'next': time(
        date != null && p.quiet(date.hour) ? _quietEnd(date, p.quietEnd) : next,
      ),
      'sent': contactCount(r.id),
      'limit': min(contactLimit(r.id), p.unansweredLimit),
      ...contactPlan(r.id),
    };
  }

  bool _mayContact(OxWorkflowRule r) =>
      contactCount(r.id) < min(contactLimit(r.id), policy.unansweredLimit);

  /// Plan changes are conditional on the same local grant and conversation.
  Map<String, dynamic> changeContact(
    String agent,
    String session,
    String version,
    String action, {
    int? at,
    String feeling = '',
    String topic = '',
  }) => _write(() {
    final r = ownedContact(agent, session);
    if (r == null || contactVersion(r) != version)
      throw StateError('计划或授权已变更，请重新查看。');
    if (!const {'plan', 'skip', 'cancel'}.contains(action))
      throw const FormatException('不支持的操作。');
    final id = r.id;
    final now = _now;
    int? next;
    if (action == 'plan') {
      if (!_mayContact(r)) throw StateError('已达到未回复上限。');
      if (at == null ||
          at <= now ||
          at > now + 43200 * 60000 ||
          feeling.isEmpty ||
          topic.isEmpty)
        throw const FormatException('请提供感受、话题和未来 30 天内的时间。');
      next = max(at, _contactNumber('contact-min:$id') ?? now);
    }
    _db.execute(
      "UPDATE workflow_run SET status='skipped',ended_ms=?,detail='联系计划已更新。' WHERE rule=? AND status='queued'",
      [now, id],
    );
    if (action == 'cancel') {
      _db.execute(
        "UPDATE workflow_rule SET enabled=0, revision=revision+1 WHERE id=?",
        [id],
      );
    }
    _setContactTime(id, next);
    _putPlan(id, {
      'action': action,
      if (action == 'plan') ...{'feeling': feeling, 'topic': topic},
    });
    return viewContact(rule(id)!);
  });

  /// One check combines all pending reactions. A reaction never resets a cap
  /// or overrides a deliberate skip or a later appointment.
  bool contactFeedback(String agent, String session) => _write(() {
    final r = ownedContact(agent, session);
    if (r == null) return false;
    final current = contactPlan(r.id);
    if (!_mayContact(r) || current['action'] == 'skip') return true;
    _putPlan(r.id, {
      'action': 'feedback',
      if (current['action'] == 'plan') ...current,
    });
    _setContactTime(
      r.id,
      max(
        max(_now + r.minutes * 60000, r.nextMs ?? 0),
        _contactNumber('contact-min:${r.id}') ?? 0,
      ),
    );
    _db.execute(
      "UPDATE workflow_run SET status='skipped',ended_ms=?,detail='会话互动已更新。' WHERE rule=? AND status='queued'",
      [_now, r.id],
    );
    return true;
  });

  bool maySendIntention(OxWorkflowRun request, String version) {
    final r = ownedContact(request.agent, request.session!);
    return r != null &&
        r.id == request.rule &&
        contactVersion(r) == version &&
        run(request.id)?.status == OxWorkflowStatus.running &&
        _denied(request, DateTime.now()) == null;
  }

  void recordIntention(
    OxWorkflowRun request,
    String version,
    String feeling,
    String topic,
    bool send,
  ) => _write(() {
    if (!maySendIntention(request, version)) throw StateError('主动联系已变更。');
    _putPlan(request.rule, {
      'action': send ? 'send' : 'decline',
      'feeling': feeling,
      'topic': topic,
    });
  });
}
