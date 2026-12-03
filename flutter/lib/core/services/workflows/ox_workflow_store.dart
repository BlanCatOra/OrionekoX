import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:sqlite3/sqlite3.dart';

import 'ox_follow_up_source.dart';

part 'ox_workflow_publication.dart';
part 'ox_workflow_schedule.dart';
part 'ox_workflow_contact.dart';
part 'ox_workflow_intention.dart';
part 'ox_workflow_backup.dart';
part 'ox_workflow_once.dart';
part 'ox_workflow_follow_up.dart';

enum OxWorkflowTrigger {
  manual,
  startup,
  daily,
  interval,
  artifactPublished,
  once,
  idle,
}

enum OxWorkflowStatus {
  queued('等待运行'),
  running('运行中'),
  approval('等待工具审批'),
  skipped('已跳过'),
  succeeded('已完成'),
  failed('失败'),
  cancelled('已取消'),
  interrupted('已中断'),
  unknown('旧版未记录状态');

  const OxWorkflowStatus(this.label);
  final String label;
  bool get active => this == queued || this == running || this == approval;
}

class OxWorkflowRule {
  OxWorkflowRule._(Row row)
    : id = row['id'] as String,
      name = row['name'] as String,
      agent = row['agent'] as String,
      session = row['session'] as String?,
      prompt = row['prompt'] as String,
      enabled = row['enabled'] == 1,
      trigger = OxWorkflowTrigger.values.byName(row['trigger'] as String),
      minutes = row['minutes'] as int,
      nextMs = row['next_ms'] as int?,
      onceAtMs = row['once_at_ms'] as int?,
      revision = row['revision'] as int,
      legacyPreview = row['legacy_preview'] as String,
      legacyLastMs = row['legacy_last_ms'] as int?,
      followUp = _readFollowUpSource(row['follow_up']),
      _followUpBaseline = row['follow_up_baseline'] as String?;
  final String id, name, agent, prompt, legacyPreview;
  final String? session;
  final int minutes, revision;
  final int? nextMs, legacyLastMs, onceAtMs;
  final bool enabled;
  final OxWorkflowTrigger trigger;
  final OxFollowUpSource? followUp;
  final String? _followUpBaseline;

  int? get onceExpiresMs =>
      onceAtMs == null ? null : onceAtMs! + _onceLifetime.inMilliseconds;

  String get schedule => switch (trigger) {
    OxWorkflowTrigger.daily =>
      '每日 ${(minutes ~/ 60).toString().padLeft(2, '0')}:${(minutes % 60).toString().padLeft(2, '0')}',
    OxWorkflowTrigger.interval => '每 $minutes 分钟',
    OxWorkflowTrigger.manual => '手动触发',
    OxWorkflowTrigger.startup => '启动应用时',
    OxWorkflowTrigger.artifactPublished => '作品发布时',
    OxWorkflowTrigger.once => '一次性提醒',
    OxWorkflowTrigger.idle => minutes % 60 == 0
        ? '${minutes ~/ 60} 小时没聊天时'
        : '$minutes 分钟没聊天时',
  };
}

class OxWorkflowRun {
  OxWorkflowRun._(Row row)
    : id = row['id'] as String,
      rule = row['rule'] as String,
      name = row['name'] as String,
      agent = row['agent'] as String,
      session = row['session'] as String?,
      prompt = row['prompt'] as String?,
      trigger = row['trigger'] as String,
      status = OxWorkflowStatus.values.byName(row['status'] as String),
      createdMs = row['created_ms'] as int?,
      startedMs = row['started_ms'] as int?,
      endedMs = row['ended_ms'] as int?,
      result = row['result'] as String?,
      detail = row['detail'] as String,
      notice = row['notice'] as String,
      publication = OxWorkflowPublicationEvent._read(row['publication']),
      followUp = _readFollowUpSource(row['follow_up']),
      followUpDigest = row['follow_up_digest'] as String?,
      _ruleRevision = row['rule_revision'] as int?;
  final String id, rule, name, agent, trigger, detail, notice;
  final String? session, prompt, result;
  final OxWorkflowStatus status;
  final int? createdMs, startedMs, endedMs;
  final OxWorkflowPublicationEvent? publication;
  final OxFollowUpSource? followUp;
  final String? followUpDigest;
  final int? _ruleRevision;
  String get questionId => 'wf_${id}_user';
  String get replyId => 'wf_${id}_reply';

  String? get message {
    if (followUp != null) return null;
    if (trigger == OxWorkflowTrigger.once.name && prompt != null) {
      return '已到约定的提醒时间。请在当前会话转达用户确认的提醒内容。\n\n$prompt';
    }
    final event = publication;
    if (event == null || prompt == null) return prompt;
    final fields = jsonEncode({
      '作品名称': event.name,
      '发布标识': event.id,
      '发布版本': event.versionDigest,
    });
    return '$prompt\n\n关联事件为工作区作品发布。\n$fields';
  }
}

/// 规则与每次实际运行分别提交。配置表单无法覆盖结果，运行以原始归属和提示词结束。
class OxWorkflowStore {
  OxWorkflowStore._(this._db, this._statePath) {
    _db.execute('PRAGMA busy_timeout = 3000');
    _db.execute('PRAGMA foreign_keys = ON');
    _db.execute('PRAGMA journal_mode = WAL');
    if (_db.userVersion == _schemaVersion) return;
    _write(() {
      final version = _db.userVersion;
      if (version > _schemaVersion) throw StateError('工作流数据来自更新的版本。');
      if (version == 0) {
        _db.execute('''
          CREATE TABLE IF NOT EXISTS workflow_rule(
            id TEXT PRIMARY KEY, name TEXT NOT NULL, agent TEXT NOT NULL, session TEXT,
            prompt TEXT NOT NULL, trigger TEXT NOT NULL, minutes INTEGER NOT NULL,
            enabled INTEGER NOT NULL, next_ms INTEGER, revision INTEGER NOT NULL DEFAULT 1,
            deleted INTEGER NOT NULL DEFAULT 0, legacy_preview TEXT NOT NULL DEFAULT '',
            legacy_last_ms INTEGER);
          CREATE TABLE IF NOT EXISTS workflow_run(
            id TEXT PRIMARY KEY, rule TEXT NOT NULL REFERENCES workflow_rule(id),
            name TEXT NOT NULL, agent TEXT NOT NULL, session TEXT, prompt TEXT,
            trigger TEXT NOT NULL, status TEXT NOT NULL, created_ms INTEGER, started_ms INTEGER,
            ended_ms INTEGER, result TEXT, detail TEXT NOT NULL DEFAULT '');
          CREATE UNIQUE INDEX IF NOT EXISTS workflow_one_open ON workflow_run(rule)
            WHERE status IN ('queued','running','approval');
          CREATE INDEX IF NOT EXISTS workflow_history ON workflow_run(rule, created_ms);

        ''');
      }
      if (version < 2) {
        _db.execute('''
          CREATE TABLE IF NOT EXISTS workflow_schedule_meta(key TEXT PRIMARY KEY,value TEXT NOT NULL);
          CREATE TABLE IF NOT EXISTS workflow_sent(agent TEXT NOT NULL,ts INTEGER NOT NULL,receipt TEXT NOT NULL,PRIMARY KEY(agent,receipt));
          CREATE TABLE IF NOT EXISTS workflow_unanswered(agent TEXT PRIMARY KEY,count INTEGER NOT NULL);

        ''');
      }
      if (version < 3) {
        _db.execute(
          "ALTER TABLE workflow_run ADD COLUMN notice TEXT NOT NULL DEFAULT ''",
        );
      }
      if (version < 4) _upgradePublications();
      if (version < 5) _upgradeOnce();
      if (version < 6) _upgradeFollowUps();
      _db.userVersion = _schemaVersion;
    });
  }
  factory OxWorkflowStore.open(String? statePath) {
    if (statePath == null) {
      return OxWorkflowStore._(sqlite3.openInMemory(), null);
    }
    final path = '$statePath.workflows.sqlite3';
    File(path).parent.createSync(recursive: true);
    final db = sqlite3.open(path);
    try {
      return OxWorkflowStore._(db, statePath);
    } catch (_) {
      db.close();
      rethrow;
    }
  }
  final Database _db;
  final String? _statePath;
  Database? _lease;
  bool _owner = false;

  /// 单独数据库的写锁随进程回收，持有期间规则与运行记录仍可独立读写。
  bool acquireRunner() {
    if (_owner) return true;
    if (_statePath != null) {
      final lock = sqlite3.open('$_statePath.workflows.lock');
      try {
        lock.execute('BEGIN IMMEDIATE');
        _lease = lock;
      } on SqliteException catch (error) {
        lock.close();
        if (error.resultCode == 5 || error.resultCode == 6) return false;
        rethrow;
      }
    }
    _owner = true;
    return true;
  }

  void releaseRunner() {
    _lease?.close();
    _lease = null;
    _owner = false;
  }

  static const _schemaVersion = 6;
  static const _open = "('queued','running','approval')";
  void close() {
    releaseRunner();
    _db.close();
  }

  T _write<T>(T Function() change) {
    _db.execute('BEGIN IMMEDIATE');
    try {
      final value = change();
      _db.execute('COMMIT');
      return value;
    } catch (_) {
      _db.execute('ROLLBACK');
      rethrow;
    }
  }

  String _newId() =>
      _db.select('SELECT lower(hex(randomblob(16))) AS id').single['id']
          as String;
  int get _now => DateTime.now().millisecondsSinceEpoch;
  List<OxWorkflowRule> rules() => _db
      .select('SELECT * FROM workflow_rule WHERE deleted=0 ORDER BY rowid')
      .map(OxWorkflowRule._)
      .toList();
  OxWorkflowRule? rule(String id, {bool includeDeleted = false}) => _db
      .select(
        'SELECT * FROM workflow_rule WHERE id=? ${includeDeleted ? '' : 'AND deleted=0'}',
        [id],
      )
      .map(OxWorkflowRule._)
      .firstOrNull;
  OxWorkflowRun? run(String id) => _db
      .select('SELECT * FROM workflow_run WHERE id=?', [id])
      .map(OxWorkflowRun._)
      .firstOrNull;
  bool get hasHistory =>
      _db.select('SELECT 1 FROM workflow_run LIMIT 1').isNotEmpty;

  List<OxWorkflowRun> history(String? id, {int limit = -1}) => _db
      .select(
        'SELECT * FROM workflow_run ${id == null ? '' : 'WHERE rule=?'} ORDER BY rowid DESC LIMIT ?',
        [?id, limit],
      )
      .map(OxWorkflowRun._)
      .toList();

  /// 列表仅取每条规则最近一次的终态，正文在用户打开历史时读取。
  Map<String, OxWorkflowStatus> latestStatuses() => {
    for (final row in _db.select('''
      SELECT r.rule, r.status FROM workflow_run r
      JOIN (
        SELECT rule, MAX(rowid) AS last_row FROM workflow_run
        WHERE status NOT IN $_open GROUP BY rule
      ) last ON r.rowid = last.last_row
      JOIN workflow_rule w ON w.id = r.rule AND w.deleted = 0
    '''))
      row['rule'] as String: OxWorkflowStatus.values.byName(
        row['status'] as String,
      ),
  };

  List<OxWorkflowRun> openRuns() => _db
      .select(
        'SELECT * FROM workflow_run WHERE status IN $_open ORDER BY rowid',
      )
      .map(OxWorkflowRun._)
      .toList();

  Set<({String agent, String session})> boundTargets() => {
    for (final row in _db.select(
      '''
      SELECT agent,session FROM workflow_rule WHERE deleted=0 AND session IS NOT NULL
        AND ((trigger<>'once' AND follow_up IS NULL) OR enabled=1)
      UNION SELECT agent,session FROM workflow_run WHERE status IN $_open AND session IS NOT NULL''',
    ))
      (agent: row['agent'] as String, session: row['session'] as String),
  };

  /// 会话失去原归属时必须重新绑定。Agent 暂不可用时保留原会话，暂停自动运行。
  void withdrawTargets({
    required Set<({String agent, String session})> detached,
    required Set<String> unavailableAgents,
  }) {
    if (detached.isEmpty && unavailableAgents.isEmpty) return;
    _write(() {
      final now = _now;
      void stopRuns(String condition, List<String> target, String reason) {
        _db.execute(
          '''UPDATE workflow_run SET
          status=CASE WHEN status='queued' THEN 'cancelled' ELSE 'interrupted' END,
          ended_ms=?,detail=?,follow_up_digest=NULL,
          result=CASE WHEN follow_up_digest IS NULL THEN result ELSE NULL END
          WHERE status IN $_open AND $condition''',
          [now, reason, ...target],
        );
      }

      for (final target in detached) {
        final args = [target.agent, target.session];
        for (final rule in _db.select(
          "SELECT id FROM workflow_rule WHERE trigger='idle' AND agent=? AND session=?", args)) {
          _forgetIntent(rule['id'] as String);
        }
        _withdrawOnce(
          'agent=? AND session=?',
          args,
          now,
          '原会话已删除或更换 Agent，一次性提醒已取消。',
        );
        _db.execute(
          '''UPDATE workflow_rule SET
            session=CASE WHEN follow_up IS NULL THEN NULL ELSE session END,
            enabled=0,next_ms=NULL,revision=revision+1
          WHERE deleted=0 AND trigger<>'once' AND agent=? AND session=?
            AND (follow_up IS NULL OR enabled=1 OR next_ms IS NOT NULL)''',
          args,
        );
        stopRuns(
          'agent=? AND session=? AND follow_up IS NULL',
          args,
          '原会话已删除或更换 Agent，请重新绑定会话。',
        );
        stopRuns(
          'agent=? AND session=? AND follow_up IS NOT NULL',
          args,
          '原会话已删除或更换 Agent，本次跟进已停止。',
        );
      }
      for (final agent in unavailableAgents) {
        for (final rule in _db.select(
          "SELECT id FROM workflow_rule WHERE trigger='idle' AND agent=?", [agent])) {
          _forgetIntent(rule['id'] as String);
        }
        _withdrawOnce('agent=?', [agent], now, '所属 Agent 不可用，一次性提醒已取消。');
        _db.execute(
          '''UPDATE workflow_rule SET enabled=0,next_ms=NULL,revision=revision+1
          WHERE deleted=0 AND agent=? AND trigger NOT IN ('manual','once') AND (enabled<>0 OR next_ms IS NOT NULL)''',
          [agent],
        );
        stopRuns('agent=?', [agent], '所属 Agent 不可用，本次运行已停止。');
      }
    });
  }

  static int? nextTime(OxWorkflowTrigger trigger, int minutes, DateTime from) {
    if (trigger == OxWorkflowTrigger.idle || trigger == OxWorkflowTrigger.interval) {
      // DateTime 支持的最大毫秒时间戳；先检查可表示范围再构造 Duration。
      const maxTimestamp = 8640000000000000;
      if (minutes > (maxTimestamp - from.millisecondsSinceEpoch) ~/ 60000) {
        throw const FormatException('下次运行超出支持的日期范围。');
      }
      return from.add(Duration(minutes: minutes)).millisecondsSinceEpoch;
    }
    if (trigger != OxWorkflowTrigger.daily) return null;
    final local = from.toLocal();
    DateTime at(int day) =>
        DateTime(local.year, local.month, day, minutes ~/ 60, minutes % 60);
    final today = at(local.day);
    return (today.isAfter(local) ? today : at(local.day + 1))
        .millisecondsSinceEpoch;
  }

  OxWorkflowRule save({
    OxWorkflowRule? original,
    required String name,
    required String agent,
    required String? session,
    required String prompt,
    required OxWorkflowTrigger trigger,
    int minutes = 0,
    bool enabled = true,
    bool grantContact = false,
    int maxContacts = 1,
    OxContactMode mode = OxContactMode.interval,
    bool earlyContact = false,
    Iterable<OxWorkflowPublicationEvent> existingPublications = const [],
  }) => _write(() {
    if (trigger == OxWorkflowTrigger.once ||
        original?.trigger == OxWorkflowTrigger.once) {
      throw StateError('一次性提醒由会话审批创建。');
    }
    final followUp = original?.followUp != null;
    if (followUp &&
        (!_isFollowUpTrigger(trigger) ||
            original!.agent != agent ||
            original.session != session)) {
      throw StateError('跟进任务沿用原会话，只支持每日或间隔检查。');
    }
    if ((!followUp && prompt.trim().isEmpty) ||
        agent.trim().isEmpty ||
        session == null ||
        session.isEmpty) {
      throw const FormatException('请先绑定 Agent 的会话并填写执行指令。');
    }
    if (trigger == OxWorkflowTrigger.interval && minutes < 1 ||
        trigger == OxWorkflowTrigger.daily &&
            (minutes < 0 || minutes >= 1440)) {
      throw const FormatException('请检查触发时间。');
    }
    final id = original?.id ?? _newId();
    if (trigger == OxWorkflowTrigger.idle) {
      if (minutes < 1 || minutes > 43200) {
        throw const FormatException('主动联系可等待 1 分钟至 30 天。');
      }
      if (enabled && _db.select(
        "SELECT 1 FROM workflow_rule WHERE deleted=0 AND enabled=1 AND trigger='idle' AND agent=? AND id<>?",
        [agent, id],
      ).isNotEmpty) {
        throw StateError('这个 Agent 已有主动联系，请先修改或暂停原规则。');
      }
    }
    final title = name.trim().isEmpty
        ? (followUp ? '跟进任务' : '自定义规则')
        : name.trim();
    final early = earlyContact && mode != OxContactMode.interval;
    final sameSchedule =
        original != null &&
        original.trigger == trigger &&
        original.minutes == minutes &&
        original.enabled == enabled &&
        original.session != null &&
        (trigger != OxWorkflowTrigger.idle ||
            (original.session == session && original.agent == agent &&
                contactMode(id) == mode && allowsEarlyContact(id) == early &&
                (!grantContact || contactEnabled(id))));
    if (trigger == OxWorkflowTrigger.idle && sameSchedule &&
        original.name == title && original.prompt == prompt.trim() &&
        contactLimit(id) == maxContacts &&
        grantContact == (_contactNumber('contact-grant:$id') == original.revision)) {
      final latest = rule(id);
      if (latest != null && latest.revision == original.revision) {
        return latest;
      }
    }
    final next = sameSchedule
        ? rule(id)?.nextMs
        : (enabled ? nextTime(trigger, minutes, DateTime.now()) : null);
    if (followUp && !enabled) nextTime(trigger, minutes, DateTime.now());
    final values = [
      title,
      agent,
      session,
      followUp ? original!.prompt : prompt.trim(),
      trigger.name,
      minutes,
      enabled ? 1 : 0,
      next,
      trigger == OxWorkflowTrigger.artifactPublished && enabled
          ? _publicationBoundary(
              existingPublications.where(
                (event) => event.agent == agent && event.session == session,
              ),
            )
          : null,
      id,
    ];
    if (original == null) {
      _db.execute(
        'INSERT INTO workflow_rule(name,agent,session,prompt,trigger,minutes,enabled,next_ms,publication_boundary,id) VALUES(?,?,?,?,?,?,?,?,?,?)',
        values,
      );
    } else {
      _db.execute(
        'UPDATE workflow_rule SET name=?,agent=?,session=?,prompt=?,trigger=?,minutes=?,enabled=?,next_ms=?,publication_boundary=?,revision=revision+1 WHERE id=? AND revision=? AND deleted=0',
        [...values, original.revision],
      );
      _checkEdited();
      if (followUp) {
        _invalidateFollowUps('rule=?', [id], '规则已暂停或修改。');
      } else if (original.trigger == OxWorkflowTrigger.idle &&
          (!sameSchedule || original.prompt != prompt.trim())) {
        _db.execute(
          "UPDATE workflow_run SET status='skipped',ended_ms=?,detail='主动联系设置已修改。' WHERE rule=? AND status='queued' AND trigger='idle'",
          [_now, id],
        );
        if (_db.updatedRows > 0 && sameSchedule) {
          _db.execute('UPDATE workflow_rule SET next_ms=? WHERE id=?', [
            nextTime(trigger, minutes, DateTime.now()), id,
          ]);
        }
      } else if (original.trigger == OxWorkflowTrigger.artifactPublished) {
        _db.execute(
          """UPDATE workflow_run SET status='skipped',ended_ms=?,detail=?
            WHERE rule=? AND status='queued' AND trigger='artifactPublished'""",
          [_now, '规则已暂停或修改。', id],
        );
      }
    }
    if (trigger == OxWorkflowTrigger.idle) {
      if(!enabled || mode == OxContactMode.interval ||
          original?.agent != agent || original?.session != session) {
        _forgetIntent(id);
      }
      final updated = rule(id)!;
      _setContactNumber('contact-mode:$id', mode.index);
      _setContactNumber('contact-early:$id', early ? 1 : 0);
      if (mode != OxContactMode.interval && enabled) {
        _setContactNumber('contact-agent:$id', updated.revision);
      }
      if (!sameSchedule) _resetIntent(updated, _now);
      _saveContactOptions(updated, grantContact, maxContacts);
    }
    return rule(id)!;
  });

  void _checkEdited() {
    if (_db.updatedRows != 1) throw StateError('规则已被修改或删除，请刷新后重试。');
  }

  void remove(OxWorkflowRule rule) => _write(() {
    if (rule.trigger == OxWorkflowTrigger.once) {
      _removeOnce(rule);
      return;
    }
    if (_db.select(
      'SELECT 1 FROM workflow_run WHERE rule=? AND status IN $_open',
      [rule.id],
    ).isNotEmpty) {
      throw StateError('请先取消当前运行。');
    }
    _db.execute(
      '''UPDATE workflow_rule SET deleted=1,revision=revision+1,next_ms=NULL,
        enabled=CASE WHEN follow_up IS NULL THEN enabled ELSE 0 END
      WHERE id=? AND revision=? AND deleted=0''',
      [rule.id, rule.revision],
    );
    _checkEdited();
    if (rule.trigger == OxWorkflowTrigger.idle) {
      _db.execute(
        "DELETE FROM workflow_schedule_meta WHERE key LIKE 'contact-%' AND substr(key,instr(key,':')+1)=?",
        [rule.id],
      );
    }
  });

  OxWorkflowRun enqueue(String id, {String trigger = 'manual'}) => _write(() {
    final r = rule(id);
    if (r == null) throw StateError('规则已删除。');
    if (r.trigger == OxWorkflowTrigger.idle || trigger == 'idle') {
      throw StateError('主动联系按聊天间隔触发。');
    }
    if (r.trigger == OxWorkflowTrigger.once ||
        trigger == OxWorkflowTrigger.once.name) {
      throw StateError('一次性提醒按约定时间运行。');
    }
    if (r.followUp != null && (!r.enabled || trigger != 'manual')) {
      throw StateError('请启用跟进规则后再手动检查。');
    }
    final open = _db.select(
      'SELECT * FROM workflow_run WHERE rule=? AND status IN $_open',
      [id],
    );
    if (open.isNotEmpty) return OxWorkflowRun._(open.first);
    if (r.session == null || r.session!.isEmpty) {
      throw StateError('请先绑定原 Agent 的会话。');
    }
    return _insertRun(r, trigger, _now);
  });

  OxWorkflowRun _insertRun(
    OxWorkflowRule r,
    String trigger,
    int now, {
    OxWorkflowPublicationEvent? publication,
  }) {
    final id = r.trigger == OxWorkflowTrigger.once
        ? _onceRunId(r.id)
        : publication?._runId ?? _newId();
    final source = r.followUp;
    _db.execute(
      """INSERT INTO workflow_run(id,rule,name,agent,session,prompt,trigger,status,
        created_ms,publication,follow_up,rule_revision)
        VALUES(?,?,?,?,?,?,?,'queued',?,?,?,?)""",
      [
        id,
        r.id,
        r.name,
        r.agent,
        r.session,
        r.prompt,
        trigger,
        now,
        publication?._encode(),
        source == null ? null : jsonEncode(source.toJson()),
        source == null ? null : r.revision,
      ],
    );
    return run(id)!;
  }

  void recordNotice(
    String id,
    String info, {
    OxWorkflowStatus? expectedStatus,
  }) {
    _db.execute(
      'UPDATE workflow_run SET notice=? WHERE id=? AND status=COALESCE(?,status)',
      [info, id, expectedStatus?.name],
    );
  }

  bool claim(String id, {DateTime? time}) => _write(() {
    final row = run(id);
    if (row == null || row.status != OxWorkflowStatus.queued) return false;
    final now = (time ?? DateTime.now()).toLocal();
    if (row.trigger != 'manual' || row.followUp != null) {
      final reason = _authorizationDenied(row, now);
      if (reason != null) {
        _skip(row, now, reason);
        return false;
      }
      if (row.trigger == OxWorkflowTrigger.once.name) {
        if (!_onceReady(row, now)) return false;
      } else if (row.followUp == null) {
        final pause = _frequencyPause(row.agent, now, policy);
        if (pause != null) {
          if (row.publication == null) {
            _skip(row, now, pause.reason);
          } else {
            recordPublicationWait(id, pause.reason);
          }
          return false;
        }
      }
    }
    if (row.publication != null &&
        _db
            .select(
              """SELECT 1 FROM workflow_run WHERE rule=? AND id<>? AND
        (status IN ('running','approval') OR (status='queued' AND trigger<>'artifactPublished'))""",
              [row.rule, id],
            )
            .isNotEmpty) {
      return false;
    }
    _db.execute(
      "UPDATE workflow_run SET status='running',started_ms=?,detail='' WHERE id=? AND status='queued'",
      [now.millisecondsSinceEpoch, id],
    );
    if (_db.updatedRows != 1) return false;
    if (row.trigger == OxWorkflowTrigger.once.name) _disableOnce(row.rule);
    return true;
  });

  void awaitingApproval(String id, bool waiting) {
    _db.execute('UPDATE workflow_run SET status=? WHERE id=? AND status=?', [
      waiting ? 'approval' : 'running',
      id,
      waiting ? 'running' : 'approval',
    ]);
  }

  bool finish(
    String id,
    OxWorkflowStatus outcome, {
    String? text,
    String detail = '',
  }) => _write(() {
    final row = run(id);
    if (row == null || !row.status.active) return false;
    final now = _now;
    if (outcome.active) throw ArgumentError.value(outcome);
    if (row.followUp != null && outcome == OxWorkflowStatus.succeeded) {
      return false;
    }
    final once = row.trigger == OxWorkflowTrigger.once.name;
    final notice = (once || row.trigger == 'idle') && outcome == OxWorkflowStatus.succeeded
        ? ",notice=''"
        : '';
    _db.execute(
      'UPDATE workflow_run SET status=?,ended_ms=?,result=?,detail=?,follow_up_digest=NULL$notice WHERE id=? AND status IN $_open',
      [outcome.name, now, text, detail, id],
    );
    if (_db.updatedRows != 1) return false;
    if (once) _disableOnce(row.rule);
    if (outcome == OxWorkflowStatus.succeeded && row.trigger != 'manual') {
      _rememberSent(row.agent, id, now);
      if (row.trigger == 'idle') _contactDelivered(row, now);
    }
    return true;
  });

  /// 旧版只保存 Agent，设置目标会话后才能运行。已删除或修改的导入记录不会复活。
  Future<int> importJavaInstallation(String raw) {
    final path = _statePath;
    if (path == null) return Future.value(importJava(raw));
    return Isolate.run(() => _importJavaAt(path, raw));
  }

  static int _importJavaAt(String path, String raw) {
    final store = OxWorkflowStore.open(path);
    try {
      return store.importJava(raw, javaFiles: File(path).parent);
    } finally {
      store.close();
    }
  }

  int importJava(String raw, {Directory? javaFiles}) {
    if (raw.trim().isEmpty) return 0;
    final value = jsonDecode(raw);
    if (value is! List) throw const FormatException('旧版规则格式有误。');
    // 先在本地解析回执，再在短事务内写入。保留 Java AtomicFile 的备份优先级。
    final receipts = <(String, String), ({String body, int? at})>{};
    if (javaFiles != null) {
      final owners = <String, Set<String>>{};
      for (final m in value.whereType<Map>()) {
        final id = m['id'], active = m['active_run'];
        final owner =
            m['active_agent'] is String &&
                (m['active_agent'] as String).isNotEmpty
            ? m['active_agent']
            : m['agent_id'];
        if (id is! String ||
            rule('java:$id') != null ||
            active is! String ||
            active.isEmpty ||
            owner is! String ||
            owner.isEmpty ||
            owner == '.' ||
            owner == '..' ||
            owner.contains('/') ||
            owner.contains('\\')) {
          continue;
        }
        (owners[owner] ??= {}).add(active);
      }
      final root = Directory('${javaFiles.path}/oxagents');
      if (FileSystemEntity.typeSync(root.path, followLinks: false) ==
          FileSystemEntityType.directory) {
        for (final entry in owners.entries) {
          final dir = '${root.path}/${entry.key}';
          if (FileSystemEntity.typeSync(dir, followLinks: false) !=
              FileSystemEntityType.directory) {
            continue;
          }
          final bak = File('$dir/chat.json.bak');
          final file =
              FileSystemEntity.typeSync(bak.path, followLinks: false) ==
                  FileSystemEntityType.notFound
              ? File('$dir/chat.json')
              : bak;
          if (FileSystemEntity.typeSync(file.path, followLinks: false) !=
              FileSystemEntityType.file) {
            continue;
          }
          final journal = jsonDecode(file.readAsStringSync());
          if (journal is! List) throw const FormatException('旧会话记录格式有误。');
          for (final row in journal.whereType<Map>()) {
            final turn = row['turn_id'], wire = row['context_message'];
            if (turn is! String ||
                !entry.value.contains(turn) ||
                wire is! String) {
              continue;
            }
            final message = jsonDecode(wire);
            if (message is Map &&
                message['role'] == 'assistant' &&
                !message.containsKey('tool_calls') &&
                message['content'] is String) {
              final ts = row['ts'];
              receipts[(entry.key, turn)] = (
                body: message['content'] as String,
                at: ts is int && ts > 0 ? ts : null,
              );
            }
          }
        }
      }
    }
    return _write(() {
      var count = 0;
      for (final data in value.whereType<Map>()) {
        final sourceId = data['id'];
        if (sourceId is! String || sourceId.isEmpty) continue;
        final id = 'java:$sourceId';
        if (_db.select('SELECT 1 FROM workflow_rule WHERE id=?', [
          id,
        ]).isNotEmpty) {
          continue;
        }
        String str(String key) =>
            data[key] is String ? data[key] as String : '';
        int? number(Object? v) => v is int && v > 0 ? v : null;
        final daily = data['daily_minute'];
        final interval = number(data['interval_minutes']);
        final trigger = daily is int && daily >= 0 && daily < 1440
            ? OxWorkflowTrigger.daily
            : interval != null
            ? OxWorkflowTrigger.interval
            : OxWorkflowTrigger.manual;
        final minutes = trigger == OxWorkflowTrigger.daily
            ? daily as int
            : interval ?? 0;
        _db.execute(
          'INSERT INTO workflow_rule(id,name,agent,prompt,trigger,minutes,enabled,next_ms,legacy_preview,legacy_last_ms) VALUES(?,?,?,?,?,?,?,?,?,?)',
          [
            id,
            str('name'),
            str('agent_id'),
            str('prompt'),
            trigger.name,
            minutes,
            data['enabled'] == true ? 1 : 0,
            number(data['next_run']),
            str('last_result'),
            number(data['last_run']),
          ],
        );
        final records = data['runs'];
        if (records is List) {
          for (final entry in records.whereType<Map>()) {
            final status = switch (entry['ok']) {
              true => 'succeeded',
              false => 'failed',
              _ => 'unknown',
            };
            final when = number(entry['ts']);
            _db.execute(
              "INSERT INTO workflow_run(id,rule,name,agent,trigger,status,ended_ms,result) VALUES(?,?,?,?,'legacy',?,?,?)",
              [
                _newId(),
                id,
                str('name'),
                '',
                status,
                when,
                entry['text'] is String ? entry['text'] : null,
              ],
            );
          }
        }
        final active = str('active_run');
        if (active.isNotEmpty) {
          final owner = str('active_agent').isEmpty
              ? str('agent_id')
              : str('active_agent');
          final receipt = receipts[(owner, active)];
          _db.execute(
            "INSERT INTO workflow_run(id,rule,name,agent,trigger,status,ended_ms,result,detail) VALUES(?,?,?,?,'legacy',?,?,?,?)",
            [
              _newId(),
              id,
              str('name'),
              owner,
              receipt == null ? 'interrupted' : 'succeeded',
              receipt?.at,
              receipt?.body,
              receipt == null ? '旧版运行 $active 缺少终态回执。' : '旧版会话回执 $active',
            ],
          );
        }
        count++;
      }
      return count;
    });
  }
}
