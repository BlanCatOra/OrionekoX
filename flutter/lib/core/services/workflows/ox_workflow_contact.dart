part of 'ox_workflow_store.dart';

extension OxContactCadence on OxWorkflowPolicy {
  int contactGap(int initialMinutes, int sent) =>
      max(max(30, initialMinutes) * 2, intervalHours * 60) *
      (1 << min(2, sent - 1));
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

  // Older rules without an explicit limit delivered once. Zero follows
  // changes to the user's global setting.
  int contactLimitChoice(String id) =>
      (_contactNumber('contact-limit:$id') ?? 1).clamp(0, 3);

  int contactLimit(String id) {
    final choice = contactLimitChoice(id);
    final global = policy.unansweredLimit;
    if (choice == 0) return global;
    return global == 0 ? choice : min(choice, global);
  }

  bool _underContactLimit(String id, {bool afterDelivery = false}) {
    final limit = contactLimit(id);
    return limit == 0 || contactCount(id) + (afterDelivery ? 1 : 0) < limit;
  }

  int contactCount(String id) => _contactNumber('contact-count:$id') ?? 0;

  void _saveContactOptions(OxWorkflowRule rule, bool grant, int limit) {
    if (limit < 0 || limit > 3) {
      throw const FormatException('请选择跟随全局或 1 至 3 次。');
    }
    if (grant && (!policy.allowChat || !rule.enabled)) {
      throw StateError('自动写入会话已关闭。');
    }
    final id = rule.id;
    _setContactNumber('contact-limit:$id', limit);
    if (grant) _setContactNumber('contact-grant:$id', rule.revision);
    if (!_underContactLimit(id)) {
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

    final mode = contactMode(id);
    final base = max(now, run.startedMs ?? now);
    if (mode == OxContactMode.interval) {
      final earliest = base + policy.contactGap(current.minutes, count) * 60000;
      _setContactNumber('contact-min:$id', earliest);
      if (_underContactLimit(id)) _setContactTime(id, earliest);
      return;
    }
    if (!_underContactLimit(id)) return;
    final minutes = contactPlan(id)['next_minutes'] as int? ??
        (mode == OxContactMode.both ? current.minutes : null);
    if (minutes != null) {
      _setContactTime(id, _contactTime(current, base + minutes * 60000));
    }
  }
}
