part of 'ox_workflow_store.dart';

class OxWorkflowPolicy {
  const OxWorkflowPolicy({
    this.enabled = false,
    this.allowChat = true,
    this.quietStart = 23,
    this.quietEnd = 8,
    this.dailyCap = 5,
    this.intervalHours = 2,
    this.unansweredLimit = 3,
  });

  final bool enabled, allowChat;
  final int quietStart, quietEnd, dailyCap, intervalHours, unansweredLimit;
  factory OxWorkflowPolicy.read(Map data) {
    int n(String key, int fallback, int low, int high) =>
        data[key] is int ? (data[key] as int).clamp(low, high) : fallback;
    return OxWorkflowPolicy(
      enabled: data['enabled'] == true,
      allowChat: data['allow_chat'] != false,
      quietStart: n('quiet_start', 23, 0, 23),
      quietEnd: n('quiet_end', 8, 0, 23),
      dailyCap: n('daily_cap', 5, 1, 20),
      intervalHours: n('min_interval_h', 2, 0, 24),
      unansweredLimit: data['unanswered_limit'] == 0 ? 0 : n('unanswered_limit', 3, 1, 20),
    );
  }
  Map<String, Object> toJson() => {
    'enabled': enabled,
    'allow_chat': allowChat,
    'quiet_start': quietStart,
    'quiet_end': quietEnd,
    'daily_cap': dailyCap,
    'min_interval_h': intervalHours,
    'unanswered_limit': unansweredLimit,
  };
  bool quiet(int hour) => quietStart == quietEnd
      ? false
      : quietStart < quietEnd
      ? hour >= quietStart && hour < quietEnd
      : hour >= quietStart || hour < quietEnd;
}

extension OxWorkflowScheduling on OxWorkflowStore {
  static const _enabledBound =
      'deleted=0 AND enabled=1 AND session IS NOT NULL';
  static const _timedTriggers = "trigger IN ('daily','interval','once','idle')";

  OxWorkflowPolicy get policy {
    final rows = _db.select(
      "SELECT value FROM workflow_schedule_meta WHERE key='policy'",
    );
    return rows.isEmpty
        ? const OxWorkflowPolicy()
        : OxWorkflowPolicy.read(
            jsonDecode(rows.single['value'] as String) as Map,
          );
  }

  void savePolicy(
    OxWorkflowPolicy value, {
    Iterable<OxWorkflowPublicationEvent> existingPublications = const [],
  }) => _write(() => _savePolicy(value, existingPublications));

  void _savePolicy(
    OxWorkflowPolicy value,
    Iterable<OxWorkflowPublicationEvent> existingPublications,
  ) {
    final previous = policy;
    final updated = value.toJson();
    if (!value.allowChat || previous.enabled && !value.enabled) {
      _db.execute("DELETE FROM workflow_schedule_meta WHERE key LIKE 'contact-grant:%' OR key LIKE 'contact-history:%' OR key LIKE 'contact-plan:%'");
      _db.execute("UPDATE workflow_rule SET enabled=0, next_ms=NULL, revision=revision+1 WHERE enabled=1 AND trigger='idle' AND EXISTS (SELECT 1 FROM workflow_schedule_meta WHERE key='contact-mode:'||workflow_rule.id AND value<>'0')");
    }
    _db.execute(
      "INSERT OR REPLACE INTO workflow_schedule_meta(key,value) VALUES('policy',?)",
      [jsonEncode(updated)],
    );
    if (value.enabled && value.allowChat) {
      if (!previous.enabled || !previous.allowChat) {
        _db.execute(
          "UPDATE workflow_rule SET next_ms=?+minutes*60000 WHERE $_enabledBound AND trigger='idle' AND next_ms IS NOT NULL AND NOT (${OxContactScheduling._grant})",
          [_now],
        );
      }
      if (previous.toJson().entries.any(
        (field) => updated[field.key] != field.value,
      )) {
        _db.execute(
          '''
          UPDATE workflow_rule SET next_ms=MIN(next_ms,MAX(once_at_ms,?))
          WHERE $_enabledBound AND trigger='once' AND next_ms>once_at_ms''',
          [_now],
        );
      }
      if (!previous.enabled ||
          !previous.allowChat ||
          _publicationAuthorization == null) {
        _setPublicationAuthorization(existingPublications);
      }
    } else {
      _clearPublicationAuthorization();
      _invalidateFollowUps(
        "trigger<>'manual'",
        const [],
        _followUpAuthorizationOff,
      );
    }
  }

  void importJavaPolicy(Map data) => _write(() {
    if (_db
        .select("SELECT 1 FROM workflow_schedule_meta WHERE key='policy'")
        .isNotEmpty) {
      return;
    }
    _savePolicy(OxWorkflowPolicy.read(data), const []);
    final now = _now;
    for (final e in data.entries) {
      final k = e.key;
      if (k is! String) continue;
      if (k.startsWith('sent.') && e.value is String) {
        final agent = k.substring(5);
        for (final t in (e.value as String).split(',')) {
          final ms = int.tryParse(t);
          if (ms != null && ms > 0 && ms <= now) {
            _db.execute(
              'INSERT OR IGNORE INTO workflow_sent(agent,ts,receipt) VALUES(?,?,?)',
              [agent, ms, 'java:$ms'],
            );
          }
        }
      } else if (k.startsWith('unanswered.') && e.value is int) {
        _db.execute(
          'INSERT OR REPLACE INTO workflow_unanswered(agent,count) VALUES(?,?)',
          [k.substring(11), (e.value as int).clamp(0, 1000000)],
        );
      }
    }
  });

  /// A reply restarts contact in its inbox. Other workflows keep their
  /// Agent-wide unanswered limit.
  void humanTurn(String agent, {String? session, DateTime? time}) => _write(() {
    final ms = time?.millisecondsSinceEpoch ?? _now;
    final target = session == null ? 'agent=?' : 'agent=? AND session=?';
    final owner = [agent, if (session != null) session];
    _db.execute(
      "DELETE FROM workflow_schedule_meta WHERE key IN (SELECT 'contact-count:'||id FROM workflow_rule WHERE trigger='idle' AND $target)",
      owner,
    );
    for (final row in _db.select(
      "SELECT * FROM workflow_rule WHERE $_enabledBound AND $target AND trigger='idle'",
      owner,
    )) {
      _resetIntent(OxWorkflowRule._(row), ms);
    }
    _db.execute(
      "UPDATE workflow_run SET status='skipped', ended_ms=?,detail='已继续聊天，重新计时。' WHERE trigger='idle' AND $target AND status='queued'",
      [ms, ...owner],
    );
    _db.execute(
      'UPDATE workflow_unanswered SET count=0 WHERE agent=? AND count<>0',
      [agent],
    );
  });

  void deferContact(String id) => _write(() {
    final request = run(id);
    if (request == null || request.trigger != 'idle' ||
        request.status != OxWorkflowStatus.queued) {
      return;
    }
    final now = DateTime.now();
    _skip(request, now, '正在编辑消息，稍后再联系。');
    if (_authorizationDenied(request, now) == null) {
      _db.execute(
        'UPDATE workflow_rule SET next_ms=? WHERE id=? AND next_ms IS NULL',
        [now.add(const Duration(minutes: 15)).millisecondsSinceEpoch, request.rule],
      );
    }
  });

  List<OxWorkflowRun> pendingContactNotices() => _db
      .select("SELECT * FROM workflow_run WHERE trigger='idle' AND status='succeeded' AND notice=''")
      .map(OxWorkflowRun._)
      .toList();

  int? nextDue() {
    final p = policy;
    if (!p.allowChat) return null;
    return _db
            .select(
              'SELECT MIN(next_ms) AS due FROM workflow_rule WHERE $_enabledBound AND ${_scope(p)} AND $_timedTriggers',
            )
            .single['due']
        as int?;
  }

  /// 优先显示已开始的运行，其次显示最早入队且归属有效的运行。
  OxWorkflowRun? currentRunForAgent(
    String agent, {
    required Set<String> sessions,
    required DateTime now,
  }) => activeRunsForAgent(agent, sessions: sessions, now: now).firstOrNull;

  /// 列出归属有效的未完运行。已开始的运行在前，各组沿用入队顺序。
  Iterable<OxWorkflowRun> activeRunsForAgent(
    String agent, {
    required Set<String> sessions,
    required DateTime now,
  }) sync* {
    for (final row in _db.select(
      '''
      SELECT * FROM workflow_run WHERE agent=? AND status IN ${OxWorkflowStore._open}
      ORDER BY status='queued',rowid''',
      [agent],
    )) {
      final run = OxWorkflowRun._(row);
      if (!sessions.contains(run.session)) continue;
      if (run.status != OxWorkflowStatus.queued ||
          run.trigger == OxWorkflowTrigger.manual.name ||
          (_authorizationDenied(run, now) == null &&
              onceWait(run, now) == null)) {
        yield run;
      }
    }
  }

  /// 以实际登记的到期时间检查该 Agent 目前获准执行的定时规则。
  OxWorkflowRule? nextScheduledRuleForAgent(
    String agent, {
    required Set<String> sessions,
    required DateTime now,
  }) {
    final p = policy;
    if (!p.allowChat) return null;
    for (final row in _db.select(
      '''
      SELECT * FROM workflow_rule WHERE $_enabledBound AND ${_scope(p)} AND $_timedTriggers
        AND agent=? AND next_ms>=?
      ORDER BY next_ms,rowid''',
      [agent, now.millisecondsSinceEpoch],
    )) {
      if (!sessions.contains(row['session'])) continue;
      final rule = OxWorkflowRule._(row);
      if (rule.onceExpiresMs case final int expiry
          when rule.nextMs! >= expiry) {
        continue;
      }
      final due = DateTime.fromMillisecondsSinceEpoch(rule.nextMs!);
      if (!p.quiet(due.hour) &&
          (rule.followUp != null || _frequencyLimit(agent, due, p) == null)) {
        return rule;
      }
    }
    return null;
  }

  String? _denied(OxWorkflowRun run, DateTime now) =>
      _authorizationDenied(run, now) ??
      (run.followUp != null
          ? null
          : _frequencyPause(run.agent, now, policy)?.reason);

  String? _authorizationDenied(OxWorkflowRun run, DateTime now) {
    if (run.followUp != null) {
      return _followUpAuthorizationDenied(run, rule(run.rule), now);
    }
    final p = policy;
    if (!p.allowChat || !p.enabled &&
        !(run.trigger == 'idle' && contactEnabled(run.rule))) {
      return '自动写入会话的授权已关闭。';
    }
    if (run.trigger == 'idle' && contactMode(run.rule) != OxContactMode.interval &&
        ownedContact(run.agent, run.session ?? '')?.id != run.rule) {
      return '自主联系的授权已关闭。';
    }
    if (run.trigger == 'idle' && !_underContactLimit(run.rule)) {
      return '已达到该轮主动联系上限。';
    }
    final r = rule(run.rule);
    if (r == null ||
        !r.enabled ||
        r.agent != run.agent ||
        r.session != run.session ||
        r.prompt != run.prompt ||
        r.trigger.name != run.trigger) {
      return '规则已暂停或修改。';
    }
    if (run.trigger == OxWorkflowTrigger.artifactPublished.name) {
      final event = run.publication;
      if (event == null) return '未找到作品发布记录。';
      if (!_publicationStillAllowed(run, event)) return '规则或自动写入会话的授权已更新。';
      if (event.expiresMs <= now.millisecondsSinceEpoch) return '作品发布事件已过期。';
    }
    if (r.onceExpiresMs case final int expiry
        when expiry <= now.millisecondsSinceEpoch) {
      return _onceExpired;
    }
    return null;
  }

  ({String reason, int? reconsiderMs})? _frequencyPause(
    String agent,
    DateTime now,
    OxWorkflowPolicy p,
  ) {
    if (p.quiet(now.hour)) {
      return (reason: '处于免打扰时段。', reconsiderMs: _quietEnd(now, p.quietEnd));
    }
    return _frequencyLimit(agent, now, p);
  }

  ({String reason, int? reconsiderMs})? _frequencyLimit(
    String agent,
    DateTime now,
    OxWorkflowPolicy p,
  ) {
    final unanswered = _db.select(
      'SELECT count FROM workflow_unanswered WHERE agent=?',
      [agent],
    );
    if (p.unansweredLimit != 0 && unanswered.isNotEmpty &&
        (unanswered.single['count'] as int) >= p.unansweredLimit) {
      return (reason: '已达到连续未回复上限。', reconsiderMs: null);
    }
    final start = DateTime(now.year, now.month, now.day).millisecondsSinceEpoch;
    final stats = _db.select(
      'SELECT MAX(ts) AS last, count(CASE WHEN ts>=? THEN 1 END) AS today FROM workflow_sent WHERE agent=?',
      [start, agent],
    ).single;
    if ((stats['today'] as int) >= p.dailyCap) {
      return (
        reason: '已达到今天的自动运行上限。',
        reconsiderMs: DateTime(
          now.year,
          now.month,
          now.day + 1,
        ).millisecondsSinceEpoch,
      );
    }
    final last = stats['last'] as int?;
    final earliest = last == null ? null : last + p.intervalHours * 3600000;
    if (earliest != null && earliest > now.millisecondsSinceEpoch) {
      return (reason: '距上次自动运行尚未达到最小间隔。', reconsiderMs: earliest);
    }
    return null;
  }

  int _quietEnd(DateTime now, int hour) {
    final today = DateTime(now.year, now.month, now.day, hour);
    return (today.isAfter(now)
            ? today
            : DateTime(now.year, now.month, now.day + 1, hour))
        .millisecondsSinceEpoch;
  }

  void _skip(OxWorkflowRun run, DateTime now, String reason) {
    final ms = now.millisecondsSinceEpoch;
    _db.execute(
      "UPDATE workflow_run SET status='skipped',ended_ms=?,detail=? WHERE id=?",
      [ms, reason, run.id],
    );
    if (run.trigger == OxWorkflowTrigger.once.name) {
      _disableOnce(run.rule);
      return;
    }
    final p = policy;
    if (run.trigger == 'idle' && _authorizationDenied(run, now) == null) {
      final pause = _frequencyPause(run.agent, now, p);
      if (pause?.reconsiderMs case final int retry) {
        _db.execute(
          'UPDATE workflow_rule SET next_ms=? WHERE id=? AND next_ms IS NULL',
          [retry, run.rule],
        );
      }
      return;
    }
    if (run.trigger != 'interval') return;
    var earliest = ms + const Duration(hours: 1).inMilliseconds;
    if (p.quiet(now.hour)) {
      earliest = _quietEnd(now, p.quietEnd);
    } else {
      final last =
          _db.select(
                'SELECT MAX(ts) AS last FROM workflow_sent WHERE agent=?',
                [run.agent],
              ).single['last']
              as int?;
      if (last != null && last + p.intervalHours * 3600000 > ms) {
        earliest = last + p.intervalHours * 3600000;
      }
    }
    _db.execute(
      'UPDATE workflow_rule SET next_ms=MAX(next_ms,?) WHERE id=? AND enabled=1',
      [earliest, run.rule],
    );
  }

  /// 在同一事务中消耗一个到期时间或启动事件，无论调度器重复投递多少次。
  List<String> collectDue(DateTime time, {String? startup, String? composing}) => _write(() {
    final now = time.toLocal();
    final ms = now.millisecondsSinceEpoch;
    final p = policy;
    if (!p.allowChat) return <String>[];
    final due = _db.select(
      '''
      SELECT * FROM workflow_rule WHERE $_enabledBound AND ${_scope(p)}
        AND (($_timedTriggers AND next_ms<=?) OR (trigger='startup' AND ? IS NOT NULL))
      ORDER BY next_ms,rowid''',
      [ms, startup],
    );
    final ids = <String>[];
    for (final row in due) {
      final r = OxWorkflowRule._(row);
      if (r.trigger == OxWorkflowTrigger.once) {
        final queued = _collectOnce(r, now, p);
        if (queued != null) ids.add(queued);
        continue;
      }
      if (r.trigger == OxWorkflowTrigger.idle) {
        final pause = _frequencyPause(r.agent, now, p);
        final busy = composing == r.session;
        final next = pause != null
            ? pause.reconsiderMs
            : busy ? now.add(const Duration(minutes: 15)).millisecondsSinceEpoch : null;
        _db.execute('UPDATE workflow_rule SET next_ms=? WHERE id=?', [next, r.id]);
        if (pause != null || busy) continue;
      } else if (r.trigger == OxWorkflowTrigger.startup) {
        final old = _db.select(
          'SELECT value FROM workflow_schedule_meta WHERE key=?',
          ['startup:${r.id}'],
        );
        if (old.isNotEmpty && old.single['value'] == startup) continue;
        _db.execute(
          'INSERT OR REPLACE INTO workflow_schedule_meta(key,value) VALUES(?,?)',
          ['startup:${r.id}', startup],
        );
      } else {
        _db.execute('UPDATE workflow_rule SET next_ms=? WHERE id=?', [
          OxWorkflowStore.nextTime(r.trigger, r.minutes, now),
          r.id,
        ]);
      }
      if (_db.select(
        'SELECT 1 FROM workflow_run WHERE rule=? AND status IN ${OxWorkflowStore._open}',
        [r.id],
      ).isNotEmpty) {
        continue;
      }
      final run = _insertRun(r, r.trigger.name, ms);
      final reason = _denied(run, now);
      if (reason == null) {
        ids.add(run.id);
      } else {
        _skip(run, now, reason);
      }
    }
    return ids;
  });

  void _rememberSent(String agent, String id, int time) {
    _db.execute('INSERT INTO workflow_sent(agent,ts,receipt) VALUES(?,?,?)', [
      agent,
      time,
      id,
    ]);
    _db.execute(
      'INSERT INTO workflow_unanswered(agent,count) VALUES(?,1) ON CONFLICT(agent) DO UPDATE SET count=count+1',
      [agent],
    );
    _db.execute('DELETE FROM workflow_sent WHERE ts<?', [time - 7 * 86400000]);
  }
}
