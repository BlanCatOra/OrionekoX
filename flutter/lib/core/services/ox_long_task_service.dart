import 'dart:convert';

class OxLongTaskCheckpoint {
  const OxLongTaskCheckpoint({
    required this.taskId,
    required this.idempotencyKey,
    required this.stage,
    required this.completedItems,
    required this.pendingItems,
    required this.updatedAt,
    required this.scheduledLocalHour,
    required this.timezoneOffsetMinutes,
    this.silentDegraded = false,
  });

  final String taskId;
  final String idempotencyKey;
  final String stage;
  final List<String> completedItems;
  final List<String> pendingItems;
  final DateTime updatedAt;
  final int scheduledLocalHour;
  final int timezoneOffsetMinutes;
  final bool silentDegraded;

  OxLongTaskCheckpoint copyWith({
    String? stage,
    List<String>? completedItems,
    List<String>? pendingItems,
    DateTime? updatedAt,
    int? scheduledLocalHour,
    int? timezoneOffsetMinutes,
    bool? silentDegraded,
  }) {
    return OxLongTaskCheckpoint(
      taskId: taskId,
      idempotencyKey: idempotencyKey,
      stage: stage ?? this.stage,
      completedItems: completedItems ?? this.completedItems,
      pendingItems: pendingItems ?? this.pendingItems,
      updatedAt: updatedAt ?? this.updatedAt,
      scheduledLocalHour: scheduledLocalHour ?? this.scheduledLocalHour,
      timezoneOffsetMinutes:
          timezoneOffsetMinutes ?? this.timezoneOffsetMinutes,
      silentDegraded: silentDegraded ?? this.silentDegraded,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'taskId': taskId,
        'idempotencyKey': idempotencyKey,
        'stage': stage,
        'completedItems': completedItems,
        'pendingItems': pendingItems,
        'updatedAt': updatedAt.toIso8601String(),
        'scheduledLocalHour': scheduledLocalHour,
        'timezoneOffsetMinutes': timezoneOffsetMinutes,
        'silentDegraded': silentDegraded,
      };

  static OxLongTaskCheckpoint fromJson(Map<String, dynamic> json) {
    return OxLongTaskCheckpoint(
      taskId: json['taskId'] as String,
      idempotencyKey: json['idempotencyKey'] as String,
      stage: json['stage'] as String,
      completedItems:
          (json['completedItems'] as List<dynamic>).cast<String>(),
      pendingItems: (json['pendingItems'] as List<dynamic>).cast<String>(),
      updatedAt: DateTime.parse(json['updatedAt'] as String),
      scheduledLocalHour: json['scheduledLocalHour'] as int,
      timezoneOffsetMinutes: json['timezoneOffsetMinutes'] as int,
      silentDegraded: (json['silentDegraded'] as bool?) ?? false,
    );
  }
}

/// 长任务检查点、幂等去重、时区重算与静默降级服务。
class OxLongTaskService {
  final Map<String, OxLongTaskCheckpoint> _tasks =
      <String, OxLongTaskCheckpoint>{};
  final Map<String, String> _idempotencyIndex = <String, String>{};
  final List<String> _queuedReminders = <String>[];
  bool _lowBattery = false;
  bool _offline = false;

  bool get isSilentDegraded => _lowBattery || _offline;
  List<String> get queuedReminders =>
      List<String>.unmodifiable(_queuedReminders);

  /// 幂等触发：相同 idempotencyKey 仅创建/执行一次，重复触发返回已有检查点。
  OxLongTaskCheckpoint triggerTask({
    required String taskId,
    required String idempotencyKey,
    required List<String> initialPending,
    int scheduledLocalHour = 9,
    int timezoneOffsetMinutes = 480,
  }) {
    final existingId = _idempotencyIndex[idempotencyKey];
    if (existingId != null && _tasks.containsKey(existingId)) {
      return _tasks[existingId]!;
    }
    final cp = OxLongTaskCheckpoint(
      taskId: taskId,
      idempotencyKey: idempotencyKey,
      stage: 'running',
      completedItems: const <String>[],
      pendingItems: List<String>.from(initialPending),
      updatedAt: DateTime.now().toUtc(),
      scheduledLocalHour: scheduledLocalHour,
      timezoneOffsetMinutes: timezoneOffsetMinutes,
      silentDegraded: isSilentDegraded,
    );
    _tasks[taskId] = cp;
    _idempotencyIndex[idempotencyKey] = taskId;
    return cp;
  }

  OxLongTaskCheckpoint? getCheckpoint(String taskId) => _tasks[taskId];

  void completeStep(String taskId, String item) {
    final cur = _tasks[taskId];
    if (cur == null) return;
    final nextDone = <String>[...cur.completedItems, item];
    final nextPending = cur.pendingItems.where((e) => e != item).toList();
    _tasks[taskId] = cur.copyWith(
      stage: nextPending.isEmpty ? 'completed' : 'running',
      completedItems: nextDone,
      pendingItems: nextPending,
      updatedAt: DateTime.now().toUtc(),
      silentDegraded: isSilentDegraded,
    );
    if (nextPending.isEmpty) {
      if (isSilentDegraded) {
        _queuedReminders.add(taskId);
      }
    }
  }

  void updateEnvironment({required bool lowBattery, required bool offline}) {
    _lowBattery = lowBattery;
    _offline = offline;
    for (final entry in _tasks.entries.toList()) {
      _tasks[entry.key] = entry.value.copyWith(silentDegraded: isSilentDegraded);
    }
  }

  List<String> flushPendingReminders() {
    if (isSilentDegraded) return const <String>[];
    final flushed = List<String>.from(_queuedReminders);
    _queuedReminders.clear();
    return flushed;
  }

  void recalculateForTimezone(int newOffsetMinutes) {
    for (final entry in _tasks.entries.toList()) {
      final cp = entry.value;
      final deltaHours =
          ((newOffsetMinutes - cp.timezoneOffsetMinutes) / 60).round();
      final nextHour = (cp.scheduledLocalHour + deltaHours) % 24;
      _tasks[entry.key] = cp.copyWith(
        scheduledLocalHour: nextHour < 0 ? nextHour + 24 : nextHour,
        timezoneOffsetMinutes: newOffsetMinutes,
        updatedAt: DateTime.now().toUtc(),
      );
    }
  }

  String exportSnapshotJson() =>
      jsonEncode(_tasks.values.map((e) => e.toJson()).toList());

  void restoreFromSnapshotJson(String raw) {
    _tasks.clear();
    _idempotencyIndex.clear();
    final list = jsonDecode(raw) as List<dynamic>;
    for (final item in list) {
      final cp = OxLongTaskCheckpoint.fromJson(item as Map<String, dynamic>);
      _tasks[cp.taskId] = cp;
      _idempotencyIndex[cp.idempotencyKey] = cp.taskId;
    }
  }
}
