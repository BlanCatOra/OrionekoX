part of 'ox_workflow_store.dart';

enum OxFollowUpStage { finished, ready, inactive }

const _followUpAuthorizationOff = '自动写入会话的授权已关闭。';
final _followUpDigestPattern = RegExp(r'^[0-9a-f]{64}$');

bool _isFollowUpTrigger(OxWorkflowTrigger trigger) =>
    trigger == OxWorkflowTrigger.daily || trigger == OxWorkflowTrigger.interval;

OxFollowUpSource? _readFollowUpSource(Object? encoded) => encoded == null
    ? null
    : OxFollowUpSource.fromJson(jsonDecode(encoded as String));

extension OxWorkflowFollowUps on OxWorkflowStore {
  void _upgradeFollowUps() {
    _db.execute('''
      ALTER TABLE workflow_rule ADD COLUMN follow_up TEXT;
      ALTER TABLE workflow_rule ADD COLUMN follow_up_source_key TEXT;
      ALTER TABLE workflow_rule ADD COLUMN follow_up_baseline TEXT;
      ALTER TABLE workflow_run ADD COLUMN follow_up TEXT;
      ALTER TABLE workflow_run ADD COLUMN follow_up_digest TEXT;
      ALTER TABLE workflow_run ADD COLUMN rule_revision INTEGER;
      CREATE UNIQUE INDEX workflow_follow_up_source ON workflow_rule(follow_up_source_key)
        WHERE follow_up_source_key IS NOT NULL;
    ''');
  }

  /// 相同会话的审批重放返回原规则，删除后仍保留审批回执。
  OxWorkflowRule scheduleFollowUp({
    required String name,
    required String agent,
    required String session,
    required OxFollowUpSource source,
    required OxWorkflowTrigger trigger,
    required int minutes,
    required String sourceKey,
  }) => _write(() {
    if (agent.trim().isEmpty ||
        session.trim().isEmpty ||
        sourceKey.trim().isEmpty) {
      throw const FormatException('请先绑定 Agent 的会话并确认跟进来源。');
    }
    final encoded = jsonEncode(source.toJson());
    final key = sha256
        .convert(utf8.encode(jsonEncode([agent, session, sourceKey])))
        .toString();
    final previous = _db.select(
      'SELECT * FROM workflow_rule WHERE follow_up_source_key=?',
      [key],
    ).firstOrNull;
    if (previous != null) {
      if (previous['follow_up'] != encoded) {
        throw StateError('跟进来源与原审批内容不符。');
      }
      return OxWorkflowRule._(previous);
    }
    final current = policy;
    if (!current.enabled || !current.allowChat) {
      throw StateError('请在「设置 → 自动化规则」开启自动运行并允许写入会话。');
    }
    if (!_isFollowUpTrigger(trigger) ||
        trigger == OxWorkflowTrigger.interval && minutes < 1 ||
        trigger == OxWorkflowTrigger.daily &&
            (minutes < 0 || minutes >= 1440)) {
      throw const FormatException('请选择每日或间隔检查，并填写有效的触发时间。');
    }
    final title = name.trim().isEmpty ? '跟进任务' : name.trim();
    final next = OxWorkflowStore.nextTime(trigger, minutes, DateTime.now());
    final id = _newId();
    _db.execute(
      '''
      INSERT INTO workflow_rule(id,name,agent,session,prompt,trigger,minutes,
        enabled,next_ms,follow_up,follow_up_source_key)
      VALUES(?,?,?,?,'',?,?,1,?,?,?)''',
      [id, title, agent, session, trigger.name, minutes, next, encoded, key],
    );
    return rule(id)!;
  });

  String? _followUpAuthorizationDenied(
    OxWorkflowRun run,
    OxWorkflowRule? current,
    DateTime now,
  ) {
    if (current == null ||
        current.followUp == null ||
        !current.enabled ||
        current.revision != run._ruleRevision ||
        current.agent != run.agent ||
        current.session != run.session) {
      return run._ruleRevision == null && run.detail.isNotEmpty
          ? run.detail
          : '规则已暂停或修改。';
    }
    if (run.trigger == 'manual') return null;
    final p = policy;
    if (!p.enabled || !p.allowChat) return _followUpAuthorizationOff;
    return p.quiet(now.hour) ? '处于免打扰时段。' : null;
  }

  /// 保留已暂存的变化，供运行器核对原会话是否已有落盘回执。
  void _invalidateFollowUps(
    String condition,
    List<Object?> args,
    String detail,
  ) {
    _db.execute(
      '''
      UPDATE workflow_run SET
        status=CASE WHEN follow_up_digest IS NULL THEN 'skipped' ELSE status END,
        ended_ms=CASE WHEN follow_up_digest IS NULL THEN ? ELSE ended_ms END,
        detail=?,rule_revision=NULL
      WHERE follow_up IS NOT NULL AND status IN ${OxWorkflowStore._open}
        AND $condition''',
      [_now, detail, ...args],
    );
  }

  /// 记录首个基线或未变化检查。变化先作为待发结果写入运行记录。
  OxFollowUpStage stageFollowUp(
    String id,
    OxFollowUpObservation observation, {
    DateTime? time,
  }) => _write(() {
    final row = run(id);
    if (row?.followUp == null || row?.status != OxWorkflowStatus.running) {
      return OxFollowUpStage.inactive;
    }
    final now = (time ?? DateTime.now()).toLocal();
    final ms = now.millisecondsSinceEpoch;
    final current = rule(row!.rule);
    final denied = _followUpAuthorizationDenied(row, current, now);
    if (denied != null) {
      if (row.followUpDigest == null) {
        _finishFollowUp(row.id, OxWorkflowStatus.skipped, ms, denied);
      }
      return OxFollowUpStage.inactive;
    }
    if (row.followUpDigest != null) return OxFollowUpStage.ready;
    if (!_followUpDigestPattern.hasMatch(observation.digest)) {
      throw const FormatException('跟进来源的摘要格式有误。');
    }
    final baseline = current!._followUpBaseline;
    if (baseline == null || baseline == observation.digest) {
      if (baseline == null) {
        _db.execute(
          'UPDATE workflow_rule SET follow_up_baseline=? WHERE id=?',
          [observation.digest, current.id],
        );
      }
      _finishFollowUp(
        row.id,
        OxWorkflowStatus.succeeded,
        ms,
        baseline == null ? '已建立跟进基线。' : '跟进来源没有变化。',
      );
      return OxFollowUpStage.finished;
    }
    final pause = row.trigger == 'manual'
        ? null
        : _frequencyLimit(row.agent, now, policy);
    if (pause != null) {
      _finishFollowUp(row.id, OxWorkflowStatus.skipped, ms, pause.reason);
      return OxFollowUpStage.finished;
    }
    _db.execute(
      'UPDATE workflow_run SET follow_up_digest=?,result=? WHERE id=?',
      [observation.digest, observation.preview, id],
    );
    return OxFollowUpStage.ready;
  });

  /// 持有 SQLite 写锁核对规则和频次，写入会话回执后提交新基线。
  /// 回调应同步完成会话持久化，通过 true 返回落盘结果。
  bool deliverFollowUp(
    String id,
    bool Function() writeReceipt, {
    DateTime? time,
  }) => _write(() {
    final row = _pendingFollowUp(id);
    if (row == null) return false;
    final now = (time ?? DateTime.now()).toLocal();
    final ms = now.millisecondsSinceEpoch;
    final denied =
        _followUpAuthorizationDenied(row, rule(row.rule), now) ??
        (row.trigger == 'manual'
            ? null
            : _frequencyLimit(row.agent, now, policy)?.reason);
    if (denied != null) {
      _finishFollowUp(id, OxWorkflowStatus.skipped, ms, denied);
      return false;
    }
    if (!writeReceipt()) return false;
    _completeFollowUp(row, ms);
    return true;
  });

  /// 运行器已核对原会话中 replyId 对应的回执时调用，恢复已写入的变化。
  bool completeFollowUpDelivery(String id, {DateTime? time}) => _write(() {
    final row = _pendingFollowUp(id);
    if (row == null) return false;
    _completeFollowUp(row, (time ?? DateTime.now()).millisecondsSinceEpoch);
    return true;
  });

  OxWorkflowRun? _pendingFollowUp(String id) {
    final row = run(id);
    return row?.followUp != null &&
            row?.followUpDigest != null &&
            row?.status == OxWorkflowStatus.running
        ? row
        : null;
  }

  void _completeFollowUp(OxWorkflowRun run, int sentAt) {
    _db.execute(
      'UPDATE workflow_rule SET follow_up_baseline=? WHERE id=? AND agent=? AND session=? AND follow_up=?',
      [
        run.followUpDigest,
        run.rule,
        run.agent,
        run.session,
        jsonEncode(run.followUp!.toJson()),
      ],
    );
    _finishFollowUp(
      run.id,
      OxWorkflowStatus.succeeded,
      sentAt,
      '已将跟进变化写入原会话。',
      digest: run.followUpDigest,
      preview: run.result,
    );
    if (run.trigger != 'manual') _rememberSent(run.agent, run.id, sentAt);
  }

  void _finishFollowUp(
    String id,
    OxWorkflowStatus status,
    int at,
    String detail, {
    String? digest,
    String? preview,
  }) {
    _db.execute(
      '''
      UPDATE workflow_run SET status=?,ended_ms=?,detail=?,follow_up_digest=?,
        result=?,notice=''
      WHERE id=? AND status='running' ''',
      [status.name, at, detail, digest, preview, id],
    );
  }

  List<OxWorkflowRun> pendingFollowUpNotices() => _db
      .select('''
      SELECT * FROM workflow_run
      WHERE follow_up_digest IS NOT NULL AND status='succeeded' AND notice=''
      ORDER BY ended_ms,rowid''')
      .map(OxWorkflowRun._)
      .toList();
}
