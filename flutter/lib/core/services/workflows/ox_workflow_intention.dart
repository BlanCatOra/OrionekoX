part of 'ox_workflow_store.dart';

enum OxContactMode { interval, mood, both }

extension OxContactIntention on OxWorkflowStore {
  bool allowsEarlyContact(String id) =>
      _contactNumber('contact-early:$id') == 1;

  bool _canAdvanceContact(String id) =>
      allowsEarlyContact(id) && contactCount(id) == 0;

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

  List<Map<String, dynamic>> contactHistory(String id, {DateTime? time}) {
    final row = _db.select(
      'SELECT value FROM workflow_schedule_meta WHERE key=?',
      ['contact-history:$id'],
    ).firstOrNull;
    if (row == null) return [];
    final now = (time ?? DateTime.now()).millisecondsSinceEpoch;
    final oldest = now - const Duration(days: 7).inMilliseconds;
    return (jsonDecode(row['value'] as String) as List)
        .cast<Map<String, dynamic>>()
        .where(
          (item) => (item['ms'] as int) >= oldest && (item['ms'] as int) <= now,
        )
        .take(8)
        .toList();
  }

  void _rememberIntent(
    String id,
    Map<String, dynamic> event, {
    bool replaceFeedback = false,
  }) {
    final history = contactHistory(id);
    if (replaceFeedback && history.firstOrNull?['action'] == 'feedback')
      history.removeAt(0);
    if (event.isNotEmpty) history.insert(0, {'ms': _now, ...event});
    _db.execute(
      'INSERT OR REPLACE INTO workflow_schedule_meta(key,value) VALUES(?,?)',
      ['contact-history:$id', jsonEncode(history.take(8).toList())],
    );
  }

  void _forgetIntent(String id) {
    _db.execute('DELETE FROM workflow_schedule_meta WHERE key IN (?,?)', [
      'contact-history:$id',
      'contact-plan:$id',
    ]);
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
    // Use the recipient's clock and the offset in effect on the scheduled day.
    String? time(int? ms) {
      if (ms == null) return null;
      final local = DateTime.fromMillisecondsSinceEpoch(ms);
      final offset = local.timeZoneOffset.inMinutes;
      final sign = offset < 0 ? '-' : '+';
      final hours = (offset.abs() ~/ 60).toString().padLeft(2, '0');
      final minutes = (offset.abs() % 60).toString().padLeft(2, '0');
      return '${local.toIso8601String()}$sign$hours:$minutes';
    }
    final p = policy;
    final at = DateTime.now();
    final next = r.nextMs;
    final date = next == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(next);
    return {
      'version': contactVersion(r),
      'enabled': contactEnabled(r.id),
      'mode': contactMode(r.id).name,
      'early_contact': _canAdvanceContact(r.id),
      'earliest': time(_canAdvanceContact(r.id)
          ? at.millisecondsSinceEpoch + 60000
          : _contactNumber('contact-min:${r.id}')),
      'regular_after': time(_contactNumber('contact-min:${r.id}')),
      'next': time(
        date != null && p.quiet(date.hour) ? _quietEnd(date, p.quietEnd) : next,
      ),
      'sent': contactCount(r.id),
      'limit': min(contactLimit(r.id), p.unansweredLimit),
      ...contactPlan(r.id),
      'recent': [
        for (final state in contactHistory(r.id, time: at))
          {
            ...state,
            'minutes_ago': (at.millisecondsSinceEpoch - (state['ms'] as int)) ~/ 60000,
          },
      ],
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
    String intent = '',
    bool forget = false,
    bool user = false,
  }) => _write(() {
    final r = ownedContact(agent, session);
    if (r == null || contactVersion(r) != version)
      throw StateError('计划或授权已变更，请重新查看。');
    if (!const {'plan', 'feel', 'skip', 'cancel'}.contains(action))
      throw const FormatException('不支持的操作。');
    final id = r.id;
    final now = _now;
    if (!user && contactPlan(id)['paused_until_chat'] == true) {
      throw StateError('本轮已跳过，下次聊天后才能重新安排。');
    }
    int? next;
    if (action == 'feel') {
      if (!const {'none', 'later', 'ready'}.contains(intent) ||
          feeling.isEmpty ||
          (intent != 'none' && topic.isEmpty))
        throw const FormatException('请给出当前感受与意愿。');
      if (intent != 'none') {
        if (!_mayContact(r)) throw StateError('已达到未回复上限。');
        final earliest = max(
          now + 60000,
          intent == 'ready' && _canAdvanceContact(id)
              ? now
              : _contactNumber('contact-min:$id') ?? now,
        );
        next = earliest + (intent == 'later' ? min(r.minutes, 360) * 60000 : 0);
      }
    }
    if (action == 'plan') {
      if (!_mayContact(r)) throw StateError('已达到未回复上限。');
      if (at == null ||
          at <= now ||
          at > now + 43200 * 60000 ||
          feeling.isEmpty ||
          topic.isEmpty)
        throw const FormatException('请提供感受、话题和未来 30 天内的时间。');
      next = max(at, _canAdvanceContact(id)
          ? now + 60000
          : _contactNumber('contact-min:$id') ?? now);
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
    if (forget || action == 'cancel') _forgetIntent(id);
    final plan = {
      'action': action == 'feel'
          ? (intent == 'none' ? 'decline' : 'plan')
          : action,
      if (action == 'feel') 'intent': intent,
      if (user && action == 'skip') 'paused_until_chat': true,
      if (action == 'plan' || action == 'feel') ...{
        'feeling': feeling,
        'topic': topic,
      },
    };
    _putPlan(id, plan);
    if (feeling.isNotEmpty) _rememberIntent(id, plan);
    return viewContact(rule(id)!);
  });

  /// One check combines all pending reactions. A reaction never resets a cap
  /// or overrides a deliberate skip or a later appointment.
  bool contactFeedback(
    String agent,
    String session, {
    List<String> interactions = const [],
  }) => _write(() {
    final r = ownedContact(agent, session);
    if (r == null) return false;
    final current = contactPlan(r.id);
    if (current['action'] == 'skip') return true;
    final id = r.id;
    final checking = current['action'] == 'feedback';
    final afterContact = contactCount(id) > 0;
    final scheduled = current['action'] == 'plan' || afterContact;
    _rememberIntent(
      id,
      interactions.isEmpty
          ? {}
          : {
              'action': 'feedback',
              'interactions': interactions.take(12).toList(),
            },
      replaceFeedback: checking || scheduled,
    );
    if (scheduled) {
      // Keep the chosen appointment, even if the latest gesture was undone.
      _putPlan(id, current);
      if (r.nextMs == null && openRuns().any((run) => run.rule == id))
        _setContactTime(id, _now);
    } else if (interactions.isEmpty) {
      if (!checking) return true;
      _putPlan(id, {});
      _setContactTime(id, current['previous_ms'] as int?);
    } else {
      final previous = checking ? current['previous_ms'] as int? : r.nextMs;
      _putPlan(id, {'action': 'feedback', 'previous_ms': previous});
      final cooldown = contactCount(id) == 0
          ? 0
          : _contactNumber('contact-min:$id') ?? 0;
      _setContactTime(id, max(_now + 3000, cooldown));
    }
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
    bool send, {
    String pace = '',
    bool repeated = false,
  }) => _write(() {
    if (!maySendIntention(request, version)) throw StateError('主动联系已变更。');
    final plan = {
      'action': send ? 'send' : 'decline',
      'feeling': feeling,
      'topic': topic,
      if (pace.isNotEmpty) 'pace': pace,
      if (repeated) 'repeated': true,
    };
    _putPlan(request.rule, plan);
    if (feeling.isNotEmpty) _rememberIntent(request.rule, plan);
  });
}
