part of 'ox_workflow_store.dart';

class OxWorkflowBackupPending extends FormatException {
  const OxWorkflowBackupPending(this.importId, String message, {this.warning}) : super(message);

  final String importId;
  final String? warning;
}

class OxWorkflowBackupCounts {
  int rules = 0, runs = 0, replaces = 0, kept = 0, unbound = 0, paused = 0;
}

/// 可迁移的规则和运行回执。设备授权、通知和调度器的投递记录留在本机。
class OxWorkflowBackup {
  OxWorkflowBackup._(this.rules, this.runs, this.policy, this.owner);
  static const key = 'workflows';
  static const pendingKey = 'workflowImportPending';
  final List<Map<String, dynamic>> rules, runs;
  final OxWorkflowPolicy? policy;
  final String? owner;

  static const _onceFields = ['once_at_ms', 'once_source_key'];
  static const _followUpRuleFields = ['follow_up', 'follow_up_source_key'];
  static const _followUpRunFields = ['follow_up', 'follow_up_digest'];
  static const _followUpIdentity = ['session', ..._followUpRuleFields];
  static const _onceSourceFields = [
    'name',
    'agent',
    'session',
    'prompt',
    'trigger',
    'minutes',
    ..._onceFields,
  ];
  static const _ruleFields = [
    'id',
    'name',
    'agent',
    'session',
    'prompt',
    'trigger',
    'minutes',
    'enabled',
    'deleted',
    'legacy_preview',
    'legacy_last_ms',
    ..._onceFields,
    ..._followUpRuleFields,
  ];
  static const _runFields = [
    'id',
    'rule',
    'name',
    'agent',
    'session',
    'prompt',
    'trigger',
    'status',
    'created_ms',
    'started_ms',
    'ended_ms',
    'result',
    'detail',
    'publication',
    ..._followUpRunFields,
  ];
  static const _unfinished = '备份时尚未结束，已保留为中断记录。';

  static bool exists(String? statePath) =>
      statePath != null && File('$statePath.workflows.sqlite3').existsSync();

  static T _read<T>(String? path, T Function(Database?) body) {
    if (!exists(path)) return body(null);
    final db = sqlite3.open('$path.workflows.sqlite3', mode: OpenMode.readOnly);
    try {
      db.execute('PRAGMA busy_timeout=3000');
      db.execute('BEGIN');
      if (db.userVersion > OxWorkflowStore._schemaVersion) {
        throw const FormatException('工作流数据来自更新的版本。');
      }
      return body(db.userVersion == 0 ? null : db);
    } finally {
      db.close();
    }
  }

  static Map<String, dynamic>? snapshot(
    String? path, {
    String? owner,
  }) => _read(path, (db) {
    if (db == null) return null;
    final version = db.userVersion;
    final where =
        "WHERE ${owner == null ? '' : 'r.agent=? AND '}"
        "(r.deleted=0 "
        "${version >= 6 ? 'OR r.follow_up_source_key IS NOT NULL ' : ''}"
        "OR EXISTS(SELECT 1 FROM workflow_run h WHERE h.rule=r.id "
        "${owner == null ? '' : 'AND h.agent=r.agent'}))";
    final args = <Object?>[?owner];
    final ruleFields = _ruleFields.where(
      (field) =>
          (version >= 5 || !_onceFields.contains(field)) &&
          (version >= 6 || !_followUpRuleFields.contains(field)),
    );
    final rules = [
      for (final row in db.select(
        'SELECT ${ruleFields.join(',')} FROM workflow_rule r $where ORDER BY r.rowid',
        args,
      ))
        {
          for (final field in ruleFields)
            if ((!_onceFields.contains(field) &&
                    !_followUpRuleFields.contains(field)) ||
                row[field] != null)
              field: row[field],
          'enabled': row['enabled'] == 1,
          'deleted': row['deleted'] == 1,
          if (row['deleted'] == 1 &&
              row['trigger'] != 'once' &&
              row['follow_up'] == null) ...{
            'prompt': '',
            'session': null,
            'trigger': 'manual',
            'minutes': 0,
            'enabled': false,
            'legacy_preview': '',
            'legacy_last_ms': null,
          },
        },
    ];
    // Java 旧预览没有记录回复的 Agent，单 Agent 备份只携带确切归属的运行。
    if (owner != null) {
      for (final row in rules) {
        row
          ..remove('legacy_preview')
          ..remove('legacy_last_ms');
      }
    }
    final runFields = _runFields.where(
      (field) =>
          (version >= 4 || field != 'publication') &&
          (version >= 6 || !_followUpRunFields.contains(field)),
    );
    // 跟进预览保留在本机运行记录和原会话中。
    final runs = [
      for (final row in db.select(
        'SELECT ${runFields.map((key) => 'h.$key').join(',')} '
        'FROM workflow_run h JOIN workflow_rule r ON h.rule=r.id '
        "${owner == null ? '' : 'WHERE r.agent=? AND h.agent=?'} ORDER BY h.rowid",
        [
          if (owner != null) ...[owner, owner],
        ],
      ))
        {
          for (final field in runFields)
            if ((field != 'publication' &&
                    !_followUpRunFields.contains(field)) ||
                (row[field] != null &&
                    (field != 'follow_up_digest' ||
                        row['status'] == 'succeeded')))
              field: row[field],
          if (row['follow_up'] != null) 'result': null,
        },
    ];
    final policy = owner == null && version >= 2
        ? db
              .select(
                "SELECT value FROM workflow_schedule_meta WHERE key='policy'",
              )
              .firstOrNull
        : null;
    if (rules.isEmpty && runs.isEmpty && policy == null) return null;
    return {
      'version': 1,
      'rules': rules,
      'runs': runs,
      if (policy != null) 'policy': jsonDecode(policy['value'] as String),
    };
  });

  static OxWorkflowBackup? decode(Object? value, {String? owner}) {
    if (value == null) return null;
    const invalid = FormatException('备份的工作流规则或运行记录格式有误。');
    if (value is! Map ||
        value['version'] != 1 ||
        value['rules'] is! List ||
        value['runs'] is! List ||
        value.keys.any(
          (k) => !const ['version', 'rules', 'runs', 'policy'].contains(k),
        )) {
      throw invalid;
    }
    List<Map<String, dynamic>> rows(String key, List<String> fields) {
      final ids = <String>{};
      return (value[key] as List).map((item) {
        if (item is! Map<String, dynamic> ||
            item.keys.any((k) => !fields.contains(k)) ||
            item['id'] is! String ||
            (item['id'] as String).isEmpty ||
            !ids.add(item['id'] as String) ||
            item['name'] is! String ||
            item['agent'] is! String ||
            (item['session'] != null && item['session'] is! String)) {
          throw invalid;
        }
        if (owner != null && item['agent'] != owner) {
          throw const FormatException('工作流数据与所选 Agent 不符。');
        }
        return item;
      }).toList();
    }

    bool validTime(Object? ms) =>
        ms == null || (ms is int && ms >= -_dateLimitMs && ms <= _dateLimitMs);
    final maxInterval =
        (_dateLimitMs - DateTime.now().millisecondsSinceEpoch) ~/
        Duration.millisecondsPerMinute;
    final rules = rows('rules', _ruleFields), runs = rows('runs', _runFields);
    final sources = {for (final rule in rules) rule['id']: rule};
    final sourceKeys = <String>{};
    final followUpKeys = <String>{};
    final sourceKeyPattern = RegExp(r'^[0-9a-f]{64}$');
    for (final rule in rules) {
      final minutes = rule['minutes'], trigger = rule['trigger'];
      if (rule['prompt'] is! String ||
          rule['enabled'] is! bool ||
          rule['deleted'] is! bool ||
          !OxWorkflowTrigger.values.any((item) => item.name == trigger) ||
          minutes is! int ||
          (trigger == 'idle' && (minutes < 15 || minutes > 43200)) ||
          (trigger == 'daily' && (minutes < 0 || minutes >= 1440)) ||
          (trigger == 'interval' && (minutes < 1 || minutes > maxInterval)) ||
          (rule.containsKey('legacy_preview') &&
              rule['legacy_preview'] is! String) ||
          !validTime(rule['legacy_last_ms'])) {
        throw invalid;
      }
      if (owner != null &&
          (rule.containsKey('legacy_preview') ||
              rule.containsKey('legacy_last_ms'))) {
        throw invalid;
      }
      final key = rule['once_source_key'];
      if (trigger == 'once') {
        if (!_validOnceAt(rule['once_at_ms']) ||
            minutes != 0 ||
            (rule['name'] as String).trim().isEmpty ||
            (rule['agent'] as String).trim().isEmpty ||
            (rule['session'] as String?)?.trim().isNotEmpty != true ||
            (rule['prompt'] as String).trim().isEmpty ||
            (rule['enabled'] == true && rule['deleted'] == true) ||
            (key != null &&
                (key is! String ||
                    !sourceKeyPattern.hasMatch(key) ||
                    !sourceKeys.add(key)))) {
          throw invalid;
        }
      } else if (rule['once_at_ms'] != null || key != null) {
        throw invalid;
      }
      final followUp = rule['follow_up'];
      final followUpKey = rule['follow_up_source_key'];
      if (followUp != null) {
        if (followUp is! String ||
            followUpKey is! String ||
            !_followUpDigestPattern.hasMatch(followUpKey) ||
            !followUpKeys.add(followUpKey) ||
            (trigger != 'daily' && trigger != 'interval') ||
            rule['prompt'] != '' ||
            (rule['name'] as String).trim().isEmpty ||
            (rule['agent'] as String).trim().isEmpty ||
            (rule['session'] as String?)?.trim().isNotEmpty != true ||
            (rule['enabled'] == true && rule['deleted'] == true)) {
          throw invalid;
        }
        final source = _readFollowUpSource(followUp);
        if (source == null || jsonEncode(source.toJson()) != followUp) {
          throw invalid;
        }
      } else if (followUpKey != null) {
        throw invalid;
      }
    }
    for (final run in runs) {
      final event = OxWorkflowPublicationEvent._read(run['publication']);
      final source = sources[run['rule']];
      if (source == null ||
          run['trigger'] is! String ||
          run['detail'] is! String ||
          !OxWorkflowStatus.values.any((item) => item.name == run['status']) ||
          [
            'prompt',
            'result',
          ].any((k) => run[k] != null && run[k] is! String) ||
          [
            'created_ms',
            'started_ms',
            'ended_ms',
          ].any((k) => !validTime(run[k])) ||
          (run['trigger'] == OxWorkflowTrigger.artifactPublished.name
              ? event == null ||
                    event.agent != run['agent'] ||
                    event.session != run['session'] ||
                    event._runId != run['id']
              : run['publication'] != null)) {
        throw invalid;
      }
      final once = run['trigger'] == 'once';
      if (once != (source['trigger'] == 'once') ||
          (once &&
              (_onceRunId(source['id'] as String) != run['id'] ||
                  const [
                    'name',
                    'agent',
                    'session',
                    'prompt',
                  ].any((field) => run[field] != source[field]) ||
                  (run['status'] == 'queued' &&
                      (source['deleted'] == true ||
                          run['started_ms'] != null))))) {
        throw invalid;
      }
      final digest = run['follow_up_digest'];
      if (run['follow_up'] != source['follow_up'] ||
          (source['follow_up'] != null &&
              (run['agent'] != source['agent'] ||
                  run['session'] != source['session'] ||
                  run['prompt'] != '' ||
                  run['result'] != null ||
                  !const [
                    'manual',
                    'daily',
                    'interval',
                  ].contains(run['trigger']))) ||
          (digest != null &&
              (run['follow_up'] == null ||
                  digest is! String ||
                  !_followUpDigestPattern.hasMatch(digest) ||
                  run['status'] != 'succeeded'))) {
        throw invalid;
      }
    }
    final raw = value['policy'];
    if (raw != null &&
        (owner != null ||
            raw is! Map ||
            raw['enabled'] is! bool ||
            raw['allow_chat'] is! bool ||
            const [
              'quiet_start',
              'quiet_end',
              'daily_cap',
              'min_interval_h',
              'unanswered_limit',
            ].any((k) => raw[k] is! int))) {
      throw invalid;
    }
    return OxWorkflowBackup._(
      rules,
      runs,
      raw is Map ? OxWorkflowPolicy.read(raw) : null,
      owner,
    );
  }

  Map<String, dynamic> toJson() => {
    'version': 1,
    'rules': rules,
    'runs': runs,
    if (policy != null) 'policy': policy!.toJson(),
  };

  static Map<String, String> sessionOwners(Map state) => {
    if (state['chatSessions'] case final List rows)
      for (final row in rows.whereType<Map>())
        if (row['id'] is String &&
            (row['agentId'] == null || row['agentId'] is String))
          // 早期聊天和 OxChatSessionMeta 一致，都将缺省归属还原到内置 Ox。
          row['id'] as String: (row['agentId'] as String?) ?? 'ox',
  };

  OxWorkflowBackupCounts preview(String? path, Map state) =>
      _read(path, (db) => _merge(db, state, write: false));

  /// 将恢复内容和一次性标识随主状态原子提交，SQLite 成功后写入同一标识的回执。
  String stage(
    Map<String, dynamic> state, {
    required bool restoresChatSessions,
  }) {
    final random = Random.secure();
    final id = base64Url.encode(List.generate(18, (_) => random.nextInt(256)));
    state[pendingKey] = {
      'id': id,
      key: toJson(),
      if (restoresChatSessions) 'chatSessions': true,
    };
    return id;
  }

  static String? recover(String path, Map state) {
    final pending = state[pendingKey];
    if (pending == null) return null;
    if (pending is! Map ||
        pending['id'] is! String ||
        !RegExp(r'^[A-Za-z0-9_-]{24}$').hasMatch(pending['id'] as String)) {
      throw const FormatException('待恢复的工作流记录格式有误。');
    }
    final id = pending['id'] as String, receipt = 'backup:$id';
    final store = OxWorkflowStore.open(path);
    try {
      store._write(() {
        if (store._db.select(
          'SELECT 1 FROM workflow_schedule_meta WHERE key=?',
          [receipt],
        ).isNotEmpty) {
          return;
        }
        final archive = decode(pending[key]);
        if (archive == null) throw const FormatException('缺少待恢复的工作流数据。');
        archive._merge(store._db, state, write: true);
        store._db.execute(
          'INSERT INTO workflow_schedule_meta(key,value) VALUES(?,?)',
          [receipt, '1'],
        );
      });
    } finally {
      store.close();
    }
    return id;
  }

  OxWorkflowBackupCounts _merge(
    Database? db,
    Map state, {
    required bool write,
  }) {
    final counts = OxWorkflowBackupCounts();
    final owners = sessionOwners(state);
    final savedAgents = state['agents'];
    final profiles = savedAgents is List
        ? savedAgents.whereType<Map>()
        : const <Map>[];
    final agents = {
      if (profiles.isEmpty) 'ox',
      for (final agent in profiles)
        if (agent['archived'] != true) agent['id'],
    };
    final rejected = <String>{};
    final keepLocalSchedule = <String>{};
    final onceRuns = {
      for (final run in runs)
        if (run['trigger'] == 'once') run['rule']: run,
    };
    final hasMeta = db != null && db.userVersion >= 2;
    if (!write && db != null) {
      final ids = {for (final r in rules) r['id']};
      final receipts = {for (final r in runs) r['id']};
      final args = <Object?>[?owner];
      counts.kept += db
          .select(
            "SELECT id FROM workflow_rule WHERE deleted=0 ${owner == null ? '' : 'AND agent=?'}",
            args,
          )
          .where((row) => !ids.contains(row['id']))
          .length;
      counts.kept += db
          .select(
            "SELECT h.id FROM workflow_run h JOIN workflow_rule r ON h.rule=r.id "
            "${owner == null ? '' : 'WHERE r.agent=? AND h.agent=r.agent'}",
            args,
          )
          .where((row) => !receipts.contains(row['id']))
          .length;
    }
    for (final rule in rules) {
      final id = rule['id'] as String;
      final old = db?.select('SELECT * FROM workflow_rule WHERE id=?', [
        id,
      ]).firstOrNull;
      if (old != null && old['agent'] != rule['agent']) {
        rejected.add(id);
        counts.kept++;
        continue;
      }
      final deleted = rule['deleted'] == true;
      final agent = rule['agent'] as String,
          original = rule['session'] as String?;
      final session = agents.contains(agent) && owners[original] == agent
          ? original
          : null;
      if (rule['trigger'] == 'once' || old?['trigger'] == 'once') {
        final key = rule['once_source_key'];
        if (rule['trigger'] != 'once' ||
            (old != null &&
                _onceSourceFields.any((field) => old[field] != rule[field])) ||
            (key != null &&
                db != null &&
                db.userVersion >= 5 &&
                db.select(
                  'SELECT 1 FROM workflow_rule WHERE once_source_key=? AND id<>?',
                  [key, id],
                ).isNotEmpty)) {
          rejected.add(id);
          counts.kept++;
          continue;
        }
        if (old == null) {
          if (!deleted) {
            counts.rules++;
            if (session == null) counts.unbound++;
            if (rule['enabled'] == true) counts.paused++;
          }
          if (write) {
            _insert(db!, 'workflow_rule', _ruleFields, {
              ...rule,
              'enabled': 0,
              'deleted': deleted ? 1 : 0,
              'legacy_preview': rule['legacy_preview'] ?? '',
            });
          }
        } else if (old['enabled'] == 1) {
          final receipt = onceRuns[id];
          if (deleted || (receipt != null && receipt['status'] != 'queued')) {
            counts.replaces++;
            if (write) {
              db!.execute(
                '''
                UPDATE workflow_rule SET enabled=0,next_ms=NULL,revision=revision+1 WHERE id=?''',
                [id],
              );
            }
          } else {
            keepLocalSchedule.add(id);
          }
        }
        continue;
      }
      if (rule['follow_up'] != null || old?['follow_up'] != null) {
        if (rule['follow_up'] == null ||
            (old != null &&
                _followUpIdentity.any((field) => old[field] != rule[field])) ||
            (db != null &&
                db.userVersion >= 6 &&
                db.select(
                  'SELECT 1 FROM workflow_rule WHERE follow_up_source_key=? AND id<>?',
                  [rule['follow_up_source_key'], id],
                ).isNotEmpty)) {
          rejected.add(id);
          counts.kept++;
          continue;
        }
        if (old != null) {
          counts.kept++;
          continue;
        }
        if (!deleted) {
          counts.rules++;
          if (session == null) counts.unbound++;
          if (rule['enabled'] == true) counts.paused++;
        }
        if (write) {
          _insert(db!, 'workflow_rule', _ruleFields, {
            ...rule,
            'enabled': 0,
            'deleted': deleted ? 1 : 0,
            'legacy_preview': '',
          });
        }
        continue;
      }
      final timed = rule['trigger'] != 'manual';
      final sameInstructions =
          old != null &&
          old['deleted'] == 0 &&
          old['prompt'] == rule['prompt'] &&
          old['trigger'] == rule['trigger'] &&
          old['minutes'] == rule['minutes'];
      final sameTask = sameInstructions && old['session'] == session;
      final bindingKey = 'backup_binding:$id';
      final previousSource = old != null && hasMeta
          ? (db.select('SELECT value FROM workflow_schedule_meta WHERE key=?', [
              bindingKey,
            ]).firstOrNull?['value'])
          : null;
      // 同一源会话先前在本机缺失，用户后来显式重绑时，重导保留他的选择。
      final localSession = old?['session'] as String?;
      final keepBinding =
          sameInstructions &&
          original != null &&
          previousSource == original &&
          localSession != null &&
          agents.contains(agent) &&
          owners[localSession] == agent;
      final bound = keepBinding ? localSession : session;
      final enabled =
          rule['enabled'] == true &&
          (!timed ||
              (bound != null &&
                  (sameTask || keepBinding) &&
                  old['enabled'] == 1));
      final values = <String, Object?>{
        ...rule,
        'session': bound,
        'enabled': enabled ? 1 : 0,
        'deleted': deleted ? 1 : 0,
        'legacy_preview':
            rule['legacy_preview'] ?? old?['legacy_preview'] ?? '',
        'legacy_last_ms': rule.containsKey('legacy_last_ms')
            ? rule['legacy_last_ms']
            : old?['legacy_last_ms'],
      };
      if (old != null) {
        // 已移除的规则只给历史提供父项。正在本机运行的规则保留其快照。
        if ((deleted && old['deleted'] == 0) ||
            db!.select(
              'SELECT 1 FROM workflow_run WHERE rule=? AND status IN ${OxWorkflowStore._open}',
              [id],
            ).isNotEmpty) {
          counts.kept++;
          continue;
        }
      }
      if (!deleted && bound == null) counts.unbound++;
      if (!deleted && timed && rule['enabled'] == true && !enabled) {
        counts.paused++;
      }
      final missingSource = deleted || (!keepBinding && session != null)
          ? null
          : original;
      if (write && previousSource != missingSource) {
        if (missingSource == null) {
          db!.execute('DELETE FROM workflow_schedule_meta WHERE key=?', [
            bindingKey,
          ]);
        } else {
          db!.execute(
            'INSERT OR REPLACE INTO workflow_schedule_meta(key,value) VALUES(?,?)',
            [bindingKey, missingSource],
          );
        }
      }
      if (old != null && _ruleFields.every((k) => old[k] == values[k])) {
        continue;
      }
      if (old != null) counts.replaces++;
      if (!deleted) counts.rules++;
      if (write) {
        if (old == null) {
          _insert(db!, 'workflow_rule', _ruleFields, values);
        } else {
          final fields = _ruleFields.where((key) => key != 'id');
          db!.execute(
            "UPDATE workflow_rule SET ${fields.map((k) => '$k=?').join(',')},"
            "next_ms=?,publication_boundary=?,revision=revision+1 WHERE id=?",
            [
              for (final key in fields) values[key],
              enabled && (sameTask || keepBinding) ? old['next_ms'] : null,
              enabled && (sameTask || keepBinding)
                  ? old['publication_boundary']
                  : null,
              id,
            ],
          );
        }
      }
    }
    for (final run in runs) {
      final once = run['trigger'] == 'once';
      if (rejected.contains(run['rule']) ||
          (once && keepLocalSchedule.contains(run['rule']))) {
        counts.kept++;
        continue;
      }
      final old = db?.select('SELECT * FROM workflow_run WHERE id=?', [
        run['id'],
      ]).firstOrNull;
      final active = OxWorkflowStatus.values
          .byName(run['status'] as String)
          .active;
      if (old != null) {
        final sameBinding = const [
          'rule',
          'agent',
          'session',
          'prompt',
          'trigger',
          'publication',
          'follow_up',
        ].every((field) => old[field] == run[field]);
        final sameSource =
            sameBinding && old['created_ms'] == run['created_ms'];
        final laterReceipt =
            !active &&
            sameSource &&
            old['status'] == 'interrupted' &&
            old['ended_ms'] == null &&
            old['detail'] == _unfinished;
        final pendingOnce =
            once &&
            sameBinding &&
            old['status'] == 'queued' &&
            run['status'] != 'queued';
        if (!laterReceipt && !pendingOnce) {
          if (!sameSource) counts.kept++;
          continue;
        }
        counts.replaces++;
      }
      counts.runs++;
      if (write) {
        if (old != null) {
          db!.execute('DELETE FROM workflow_run WHERE id=?', [run['id']]);
        }
        final restoredNotice =
            run['status'] == 'succeeded' &&
            (once || run['follow_up_digest'] != null);
        _insert(
          db!,
          'workflow_run',
          [..._runFields, if (restoredNotice) 'notice'],
          {
            ...run,
            if (restoredNotice) 'notice': '回执来自备份。',
            if (active) ...{
              'status': 'interrupted',
              'ended_ms': null,
              'detail': _unfinished,
            },
          },
        );
      }
    }
    if (write && policy != null) {
      db!.execute(
        'INSERT OR IGNORE INTO workflow_schedule_meta(key,value) VALUES(?,?)',
        [
          'policy',
          jsonEncode({...policy!.toJson(), 'enabled': false}),
        ],
      );
    }
    return counts;
  }

  static void _insert(
    Database db,
    String table,
    List<String> fields,
    Map values,
  ) {
    db.execute(
      "INSERT INTO $table(${fields.join(',')}) VALUES(${fields.map((_) => '?').join(',')})",
      [for (final key in fields) values[key]],
    );
  }
}
