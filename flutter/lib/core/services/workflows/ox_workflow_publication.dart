part of 'ox_workflow_store.dart';

class OxWorkflowPublicationEvent {
  const OxWorkflowPublicationEvent({
    required this.id,
    required this.publishedAtMs,
    required this.versionDigest,
    required this.name,
    required this.agent,
    required this.session,
    required this.messageId,
  });

  final String id, versionDigest, name, agent, session, messageId;
  final int publishedAtMs;
  static const lifetime = Duration(hours: 24);
  int get expiresMs => publishedAtMs + lifetime.inMilliseconds;

  String get _runId => sha256
      .convert(utf8.encode('artifactPublished:$id'))
      .toString()
      .substring(0, 32);

  static final _digest = RegExp(r'^[0-9a-f]{64}$');
  static final _invalidName = RegExp(r'[\x00-\x1f\x7f/\\]');

  String _encode() => jsonEncode({
    'id': id,
    'publishedAtMs': publishedAtMs,
    'versionDigest': versionDigest,
    'name': name,
    'agent': agent,
    'session': session,
    'messageId': messageId,
  });

  static OxWorkflowPublicationEvent? _read(Object? raw) {
    if (raw is! String) return null;
    try {
      if (jsonDecode(raw)
          case {
            'id': final String id,
            'publishedAtMs': final int publishedAtMs,
            'versionDigest': final String versionDigest,
            'name': final String name,
            'agent': final String agent,
            'session': final String session,
            'messageId': final String messageId,
          }
          when _digest.hasMatch(id) &&
              _digest.hasMatch(versionDigest) &&
              publishedAtMs > 0 &&
              publishedAtMs <= 8640000000000000 &&
              name.trim().isNotEmpty &&
              name.length <= 512 &&
              !_invalidName.hasMatch(name) &&
              agent.isNotEmpty &&
              session.isNotEmpty &&
              messageId.isNotEmpty) {
        return OxWorkflowPublicationEvent(
          id: id,
          publishedAtMs: publishedAtMs,
          versionDigest: versionDigest,
          name: name,
          agent: agent,
          session: session,
          messageId: messageId,
        );
      }
    } on FormatException {
      return null;
    }
    return null;
  }
}

extension OxWorkflowPublications on OxWorkflowStore {
  static const _policyBoundary = 'publication_authorization';

  void _upgradePublications() {
    _db.execute('''
      ALTER TABLE workflow_rule ADD COLUMN publication_boundary TEXT;
      ALTER TABLE workflow_run ADD COLUMN publication TEXT;
      DROP INDEX workflow_one_open;
      CREATE UNIQUE INDEX workflow_one_open ON workflow_run(rule)
        WHERE status IN ('running','approval')
          OR (status='queued' AND trigger<>'artifactPublished');
    ''');
    final current = policy;
    if (current.enabled && current.allowChat) {
      _setPublicationAuthorization(const []);
    }
  }

  // 记录当前毫秒及已存在的事件，区分同一毫秒内授权前后的作品。
  String _publicationBoundary(Iterable<OxWorkflowPublicationEvent> existing) {
    final now = _now;
    return jsonEncode({
      'at': now,
      'known': [
        for (final event in existing)
          if (event.publishedAtMs >= now) event.id,
      ],
    });
  }

  String? get _publicationAuthorization =>
      _db.select('SELECT value FROM workflow_schedule_meta WHERE key=?', [
            _policyBoundary,
          ]).firstOrNull?['value']
          as String?;

  void _setPublicationAuthorization(
    Iterable<OxWorkflowPublicationEvent> existing,
  ) {
    _db.execute(
      'INSERT OR REPLACE INTO workflow_schedule_meta(key,value) VALUES(?,?)',
      [_policyBoundary, _publicationBoundary(existing)],
    );
  }

  void _clearPublicationAuthorization() {
    _db.execute('DELETE FROM workflow_schedule_meta WHERE key=?', [
      _policyBoundary,
    ]);
  }

  bool _publicationAllowed(Object? boundary, OxWorkflowPublicationEvent event) {
    if (boundary is! String) return false;
    if (jsonDecode(boundary) case {
      'at': final int at,
      'known': final List known,
    }) {
      return event.publishedAtMs >= at && !known.contains(event.id);
    }
    return false;
  }

  Set<({String agent, String session})> publicationTargets() {
    final current = policy;
    if (!current.enabled ||
        !current.allowChat ||
        _publicationAuthorization == null) {
      return {};
    }
    return {
      for (final row in _db.select("""
        SELECT agent,session FROM workflow_rule WHERE deleted=0 AND enabled=1
          AND session IS NOT NULL AND publication_boundary IS NOT NULL
          AND trigger='artifactPublished'"""))
        (agent: row['agent'] as String, session: row['session'] as String),
    };
  }

  /// 一次发布只归入最早建立且符合条件的规则，规则忙碌时保留排队。
  bool collectPublications(
    Iterable<OxWorkflowPublicationEvent> events,
  ) => _write(() {
    final current = policy;
    final authorization = _publicationAuthorization;
    if (!current.enabled || !current.allowChat || authorization == null) {
      return false;
    }
    final now = _now;
    final rows = _db.select("""
      SELECT * FROM workflow_rule WHERE deleted=0 AND enabled=1
        AND session IS NOT NULL AND publication_boundary IS NOT NULL
        AND trigger='artifactPublished' ORDER BY rowid""");
    var changed = false;
    for (final event in events) {
      if (event.publishedAtMs > now ||
          !_publicationAllowed(authorization, event) ||
          run(event._runId) != null) {
        continue;
      }
      for (final row in rows) {
        if (row['agent'] != event.agent ||
            row['session'] != event.session ||
            !_publicationAllowed(row['publication_boundary'], event)) {
          continue;
        }
        final r = OxWorkflowRule._(row);
        final queued = _insertRun(r, r.trigger.name, now, publication: event);
        if (event.expiresMs <= now) {
          _skip(queued, DateTime.fromMillisecondsSinceEpoch(now), '作品发布事件已过期。');
        }
        changed = true;
        break;
      }
    }
    return changed;
  });

  bool _publicationStillAllowed(
    OxWorkflowRun run,
    OxWorkflowPublicationEvent event,
  ) {
    final boundary = _db.select(
      'SELECT publication_boundary FROM workflow_rule WHERE id=?',
      [run.rule],
    ).single['publication_boundary'];
    return _publicationAllowed(boundary, event) &&
        _publicationAllowed(_publicationAuthorization, event);
  }

  ({String reason, int reconsiderMs})? publicationWait(
    OxWorkflowRun run,
    DateTime now,
  ) {
    final event = run.publication;
    if (event == null || _authorizationDenied(run, now) != null) return null;
    final pause = _frequencyPause(run.agent, now, policy);
    if (pause == null) return null;
    return (
      reason: pause.reason,
      reconsiderMs: min(pause.reconsiderMs ?? event.expiresMs, event.expiresMs),
    );
  }

  bool recordPublicationWait(String id, String reason) {
    _db.execute(
      """UPDATE workflow_run SET detail=? WHERE id=? AND status='queued'
        AND trigger='artifactPublished' AND detail<>?""",
      [reason, id, reason],
    );
    return _db.updatedRows != 0;
  }
}
