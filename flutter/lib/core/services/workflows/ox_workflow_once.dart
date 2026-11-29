part of 'ox_workflow_store.dart';

const _onceLifetime = Duration(hours: 24);
const _onceExpired = '一次性提醒已过期。';
const _dateLimitMs = 8640000000000000;

bool _validOnceAt(Object? ms) =>
    ms is int && ms > 0 && ms <= _dateLimitMs - _onceLifetime.inMilliseconds;

String _onceRunId(String rule) =>
    sha256.convert(utf8.encode('once:$rule')).toString().substring(0, 32);

extension OxWorkflowReminders on OxWorkflowStore {
  void _upgradeOnce() {
    _db.execute('''
      ALTER TABLE workflow_rule ADD COLUMN once_at_ms INTEGER;
      ALTER TABLE workflow_rule ADD COLUMN once_source_key TEXT;
      CREATE UNIQUE INDEX workflow_once_source ON workflow_rule(once_source_key)
        WHERE once_source_key IS NOT NULL;
      CREATE UNIQUE INDEX workflow_once_run ON workflow_run(rule)
        WHERE trigger='once';
    ''');
  }

  /// 相同审批的重放返回最初的规则，取消或消耗后仍保留该回执。
  OxWorkflowRule scheduleOnce({
    required String name,
    required String agent,
    required String session,
    required String prompt,
    required DateTime at,
    String? sourceKey,
    DateTime? now,
  }) => _write(() {
    final title = name.trim().isEmpty ? '定时提醒' : name.trim();
    final body = prompt.trim();
    if (body.isEmpty || agent.trim().isEmpty || session.trim().isEmpty) {
      throw const FormatException('请先绑定 Agent 的会话并填写提醒内容。');
    }
    if (sourceKey != null && sourceKey.trim().isEmpty) {
      throw const FormatException('一次性提醒的审批标识为空。');
    }
    final digest = sourceKey == null
        ? null
        : sha256.convert(utf8.encode(sourceKey)).toString();
    if (digest != null) {
      final receipt = _db.select(
        'SELECT * FROM workflow_rule WHERE once_source_key=?',
        [digest],
      ).firstOrNull;
      if (receipt != null) {
        if (receipt['name'] != title ||
            receipt['agent'] != agent ||
            receipt['session'] != session ||
            receipt['prompt'] != body) {
          throw StateError('一次性提醒与原审批内容不符。');
        }
        return OxWorkflowRule._(receipt);
      }
    }
    final current = policy;
    if (!current.enabled || !current.allowChat) {
      throw StateError('自动写入会话的授权已关闭。');
    }
    final ms = at.millisecondsSinceEpoch;
    if (!_validOnceAt(ms) ||
        ms <= (now ?? DateTime.now()).millisecondsSinceEpoch) {
      throw const FormatException('请选择晚于当前时间的提醒时间。');
    }
    final id = _newId();
    _db.execute(
      '''
      INSERT INTO workflow_rule(id,name,agent,session,prompt,trigger,minutes,
        enabled,next_ms,once_at_ms,once_source_key)
      VALUES(?,?,?,?,?,'once',0,1,?,?,?)''',
      [id, title, agent, session, body, ms, ms, digest],
    );
    return rule(id)!;
  });

  List<OxWorkflowRun> pendingReminderNotices() => _db
      .select('''
    SELECT * FROM workflow_run WHERE trigger='once' AND status='succeeded' AND notice=''
    ORDER BY ended_ms,rowid''')
      .map(OxWorkflowRun._)
      .toList();

  /// 返回仍在等待复查的运行。到期后由调度器或认领操作重新检查。
  ({String reason, int reconsiderMs})? onceWait(
    OxWorkflowRun run,
    DateTime now,
  ) {
    if (run.trigger != OxWorkflowTrigger.once.name ||
        run.status != OxWorkflowStatus.queued ||
        _authorizationDenied(run, now) != null) {
      return null;
    }
    final due = rule(run.rule)?.nextMs;
    if (due == null || due <= now.millisecondsSinceEpoch) return null;
    return (reason: run.detail, reconsiderMs: due);
  }

  ({String reason, int? reconsiderMs})? _oncePause(
    OxWorkflowRule rule,
    DateTime now,
    OxWorkflowPolicy policy,
  ) {
    final expiry = rule.onceExpiresMs!;
    if (expiry <= now.millisecondsSinceEpoch) {
      return (reason: _onceExpired, reconsiderMs: null);
    }
    var candidate = now;
    String? reason;
    while (true) {
      final pause = _frequencyPause(rule.agent, candidate, policy);
      if (pause == null) {
        return reason == null
            ? null
            : (reason: reason, reconsiderMs: candidate.millisecondsSinceEpoch);
      }
      final next = pause.reconsiderMs;
      if (next == null) return pause;
      reason ??= pause.reason;
      if (next >= expiry) return (reason: reason, reconsiderMs: expiry);
      candidate = DateTime.fromMillisecondsSinceEpoch(next);
    }
  }

  void _setOnceDue(String id, int? ms) {
    _db.execute('UPDATE workflow_rule SET next_ms=? WHERE id=?', [ms, id]);
  }

  void _disableOnce(String id) {
    _db.execute(
      '''
      UPDATE workflow_rule SET enabled=0,next_ms=NULL,revision=revision+1
      WHERE id=? AND (enabled<>0 OR next_ms IS NOT NULL)''',
      [id],
    );
  }

  void _deferOnce(String rule, OxWorkflowRun? queued, int due, String reason) {
    _setOnceDue(rule, due);
    if (queued != null && queued.detail != reason) {
      _db.execute('UPDATE workflow_run SET detail=? WHERE id=?', [
        reason,
        queued.id,
      ]);
    }
  }

  String? _collectOnce(OxWorkflowRule rule, DateTime now, OxWorkflowPolicy p) {
    final prior = run(_onceRunId(rule.id));
    if (prior != null && prior.status != OxWorkflowStatus.queued) {
      _disableOnce(rule.id);
      return null;
    }
    final pause = _oncePause(rule, now, p);
    final due = pause?.reconsiderMs;
    if (due != null) {
      _deferOnce(rule.id, prior, due, pause!.reason);
      return null;
    }
    final queued =
        prior ?? _insertRun(rule, 'once', now.millisecondsSinceEpoch);
    if (pause != null) {
      _skip(queued, now, pause.reason);
      return null;
    }
    _setOnceDue(rule.id, null);
    if (queued.detail.isNotEmpty) {
      _db.execute("UPDATE workflow_run SET detail='' WHERE id=?", [queued.id]);
    }
    return queued.id;
  }

  bool _onceReady(OxWorkflowRun run, DateTime now) {
    final r = rule(run.rule)!;
    final due = r.nextMs ?? r.onceAtMs!;
    if (due > now.millisecondsSinceEpoch) {
      if (r.nextMs == null) _deferOnce(r.id, run, due, '尚未到提醒时间。');
      return false;
    }
    final pause = _oncePause(r, now, policy);
    if (pause == null) return true;
    final reconsider = pause.reconsiderMs;
    if (reconsider == null) {
      _skip(run, now, pause.reason);
    } else {
      _deferOnce(r.id, run, reconsider, pause.reason);
    }
    return false;
  }

  void _cancelOnce(OxWorkflowRule rule, int now, String detail) {
    final current = run(_onceRunId(rule.id));
    if (current != null && current.status != OxWorkflowStatus.queued) return;
    final queued = current ?? _insertRun(rule, 'once', now);
    _db.execute(
      '''
      UPDATE workflow_run SET status='cancelled',ended_ms=?,detail=? WHERE id=?''',
      [now, detail, queued.id],
    );
  }

  void _withdrawOnce(
    String condition,
    List<String> args,
    int now,
    String detail,
  ) {
    final rows = _db.select('''
      SELECT * FROM workflow_rule WHERE trigger='once' AND enabled=1 AND deleted=0
        AND $condition''', args);
    for (final row in rows) {
      final rule = OxWorkflowRule._(row);
      _cancelOnce(rule, now, detail);
      _disableOnce(rule.id);
    }
  }

  void _removeOnce(OxWorkflowRule rule) {
    if (_db
        .select(
          '''
      SELECT 1 FROM workflow_run WHERE rule=? AND status IN ('running','approval')''',
          [rule.id],
        )
        .isNotEmpty) {
      throw StateError('请先取消当前运行。');
    }
    _db.execute(
      '''
      UPDATE workflow_rule SET deleted=1,enabled=0,next_ms=NULL,revision=revision+1
      WHERE id=? AND revision=? AND deleted=0''',
      [rule.id, rule.revision],
    );
    _checkEdited();
    _cancelOnce(rule, _now, '已取消一次性提醒。');
  }
}
