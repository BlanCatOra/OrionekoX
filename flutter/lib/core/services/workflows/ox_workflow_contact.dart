part of 'ox_workflow_store.dart';

extension OxContactCadence on OxWorkflowPolicy {
  int contactGap(int initialMinutes, int sent) =>
      max(max(30, initialMinutes) * 2, intervalHours * 60) * (1 << (sent - 1));
}

/// A local grant is bound to one saved revision. Restoring a backup or
/// rebinding a missing conversation cannot transfer it to another recipient.
extension OxContactScheduling on OxWorkflowStore {
  static const _grant = """
    (trigger='idle' AND EXISTS (
      SELECT 1 FROM workflow_schedule_meta m
      WHERE m.key='contact-grant:' || workflow_rule.id
        AND m.value=CAST(workflow_rule.revision AS TEXT)
    ))
  """;

  String _scope(OxWorkflowPolicy p) => !p.allowChat
      ? '0'
      : p.enabled
      ? '1'
      : _grant;

  int get scopedContacts =>
      _db
              .select(
                'SELECT COUNT(*) AS n FROM workflow_rule WHERE deleted=0 AND enabled=1 AND $_grant',
              )
              .single['n']
          as int;

  bool contactEnabled(String id) => _db.select(
    "SELECT 1 FROM workflow_rule WHERE id=? AND trigger='idle' AND enabled=1 AND deleted=0 AND session IS NOT NULL AND ${_scope(policy)}",
    [id],
  ).isNotEmpty;

  int? _contactNumber(String key) {
    final data = _db.select(
      'SELECT value FROM workflow_schedule_meta WHERE key=?',
      [key],
    );
    return data.isEmpty ? null : int.tryParse(data.single['value'] as String);
  }

  void _setContactNumber(String key, int value) => _db.execute(
    'INSERT OR REPLACE INTO workflow_schedule_meta(key,value) VALUES(?,?)',
    [key, value.toString()],
  );

  int contactLimit(String id) =>
      (_contactNumber('contact-limit:$id') ?? 1).clamp(1, 3);

  int contactCount(String id) => _contactNumber('contact-count:$id') ?? 0;

  void _saveContactOptions(OxWorkflowRule rule, bool grant, int limit) {
    if (limit < 1 || limit > 3) {
      throw const FormatException('每轮最多联系 1 至 3 次。');
    }
    if (grant && (!policy.allowChat || !rule.enabled)) {
      throw StateError('自动写入会话已关闭。');
    }
    final id = rule.id;
    _setContactNumber('contact-limit:$id', limit);
    if (grant) _setContactNumber('contact-grant:$id', rule.revision);
    if (contactCount(id) >= limit) {
      _db.execute('UPDATE workflow_rule SET next_ms=NULL WHERE id=?', [id]);
    }
  }

  /// Repeats are measured from successful delivery. Missed checks never
  /// accumulate; a failure or interruption does not schedule a repeat.
  void _contactDelivered(OxWorkflowRun run, int now) {
    final current = rule(run.rule);
    if (current == null ||
        current.nextMs != null ||
        current.agent != run.agent ||
        current.session != run.session ||
        !contactEnabled(current.id))
      return;
    final id = current.id;
    final count = contactCount(id) + 1;
    _setContactNumber('contact-count:$id', count);

    final gap = policy.contactGap(current.minutes, count);
    final earliest = max(now, run.startedMs ?? now) + gap * 60000;
    _setContactNumber('contact-min:$id', earliest);
    if (_mayContact(current) && contactMode(id) != OxContactMode.mood) {
      _setContactTime(id, earliest);
    }
  }
}
