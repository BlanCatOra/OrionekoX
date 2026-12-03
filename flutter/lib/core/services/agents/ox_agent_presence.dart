import 'package:flutter/foundation.dart';

import '../attachments/ox_workspace_store.dart';
import '../ox_notification_sync_service.dart';
import 'ox_agent_reading_store.dart';
import 'ox_agent_task_stage.dart';

enum OxAgentActivityKind {
  reading('正在阅读'),
  publishing('正在发布作品'),
  diary('正在写日记'),
  memory('正在整理记忆');

  const OxAgentActivityKind(this.label);

  final String label;
}

class OxAgentActivity {
  const OxAgentActivity._({
    required this.agentId,
    required this.kind,
    required this.startedAt,
    this.reading,
    this.task,
  });

  final String agentId;
  final OxAgentActivityKind kind;
  final DateTime startedAt;
  final OxAgentReadingItem? reading;
  final OxChatTaskRef? task;

  String get label => switch (reading) {
    final item? => '正在读《${item.title}》',
    null => kind.label,
  };
}

enum OxAgentRequestKind {
  answer('等你回答'),
  selection('等你选择'),
  connection('等你连接'),
  credential('等你授权'),
  approval('等你确认');

  const OxAgentRequestKind(this.label);

  final String label;
}

typedef OxAgentRequest = ({
  OxAgentRequestKind kind,
  OxChatTaskRef task,
  String sessionTitle,
  String? subject,
});

enum OxAgentRemotePhase {
  connecting('正在连接电脑'),
  running('电脑正在执行'),
  awaitingApproval('电脑端待确认'),
  reconnecting('正在重连电脑'),
  waitingToResume('电脑回复待续收');

  const OxAgentRemotePhase(this.label);

  final String label;
}

typedef OxAgentRemoteTask = ({
  OxChatTaskRef task,
  String sessionTitle,
  OxAgentRemotePhase phase,
  OxAgentTaskStage? stage,
  int? lastSyncedAtMs,
});

enum OxAgentConversationSource {
  api('API 对话'),
  ubuntu('本机 Ubuntu');

  const OxAgentConversationSource(this.label);

  final String label;
}

typedef OxAgentConversationTask = ({
  OxChatTaskRef task,
  String sessionTitle,
  OxAgentConversationSource source,
  OxAgentTaskStage? stage,
  int? updatedAtMs,
});

typedef OxAgentArchiveActivity = ({
  String session,
  String title,
  String status,
  OxChatTaskRef? task,
});

class OxAgentPresence extends ChangeNotifier {
  OxAgentPresence(this._reading, this._workspace) {
    _reading.addListener(_removeEndedReadings);
    _workspace.addListener(_removeEndedReadings);
  }

  final OxAgentReadingStore _reading;
  final OxWorkspaceStore _workspace;
  final _activities = <Object, OxAgentActivity>{};
  final _requests = <Object, List<OxAgentRequest>>{};
  final _remoteTasks = <Object, List<OxAgentRemoteTask>>{};
  final _conversationTasks = <Object, List<OxAgentConversationTask>>{};
  bool _disposed = false;

  OxAgentArchiveActivity? archiveActivityFor(String agent) {
    final request = requestsFor(agent).firstOrNull;
    if (request != null) {
      return (
        session: request.task.session,
        title: request.sessionTitle,
        status: request.kind.label,
        task: request.task,
      );
    }
    final remote = remoteTasksFor(agent).firstOrNull;
    if (remote != null) {
      return (
        session: remote.task.session,
        title: remote.sessionTitle,
        status: remote.stage?.label ?? remote.phase.label,
        task: remote.task,
      );
    }
    final local = conversationTasksFor(agent).firstOrNull;
    if (local != null) {
      return (
        session: local.task.session,
        title: local.sessionTitle,
        status: local.stage?.label ?? '正在生成回复',
        task: local.task,
      );
    }
    return null;
  }

  List<OxAgentActivity> activitiesFor(String agentId) => [
    for (final activity in _activities.values)
      if (activity.agentId == agentId) activity,
  ].reversed.toList(growable: false);

  OxAgentReadingItem? readingFor(String agentId) =>
      activitiesFor(agentId)
          .map((activity) => activity.reading)
          .whereType<OxAgentReadingItem>()
          .firstOrNull;

  List<OxAgentRequest> requestsFor(String agentId) => [
    for (final requests in _requests.values)
      for (final request in requests)
        if (request.task.agent == agentId) request,
  ];

  void updateRequests(Object source, List<OxAgentRequest> requests) {
    if (_disposed || listEquals(_requests[source] ?? const [], requests)) {
      return;
    }
    if (requests.isEmpty) {
      _requests.remove(source);
    } else {
      _requests[source] = List.unmodifiable(requests);
    }
    notifyListeners();
  }

  List<OxAgentRemoteTask> remoteTasksFor(String agentId) => [
    for (final tasks in _remoteTasks.values)
      for (final task in tasks)
        if (task.task.agent == agentId) task,
  ];

  List<OxAgentConversationTask> conversationTasksFor(String agentId) => [
    for (final tasks in _conversationTasks.values)
      for (final task in tasks)
        if (task.task.agent == agentId) task,
  ];

  void updateConversationTasks(
    Object source,
    List<OxAgentConversationTask> tasks,
  ) {
    if (_disposed || listEquals(_conversationTasks[source] ?? const [], tasks)) {
      return;
    }
    if (tasks.isEmpty) {
      _conversationTasks.remove(source);
    } else {
      _conversationTasks[source] = List.unmodifiable(tasks);
    }
    notifyListeners();
  }

  void updateRemoteTasks(Object source, List<OxAgentRemoteTask> tasks) {
    final previous = _remoteTasks[source] ?? const <OxAgentRemoteTask>[];
    if (_disposed || listEquals(previous, tasks)) return;
    if (tasks.isEmpty) {
      _remoteTasks.remove(source);
    } else {
      _remoteTasks[source] = List.unmodifiable(tasks);
    }
    // 当前时间由传输回执更新，界面的时间精度为分钟。
    int? minute(int? ms) =>
        ms == null ? null : ms ~/ Duration.millisecondsPerMinute;
    if (previous.length != tasks.length ||
        tasks.indexed.any((entry) {
          final (index, task) = entry;
          final old = previous[index];
          return old.task != task.task ||
              old.phase != task.phase ||
              old.stage != task.stage ||
              old.sessionTitle != task.sessionTitle ||
              minute(old.lastSyncedAtMs) != minute(task.lastSyncedAtMs);
        })) {
      notifyListeners();
    }
  }

  void beginReading(
    Object operation,
    OxAgentReadingItem item, {
    OxChatTaskRef? task,
  }) {
    if (_disposed ||
        (task != null && task.agent != item.agentId) ||
        !_reading.isReading(item)) {
      return;
    }
    final previous = _activities[operation];
    if (previous?.reading?.id == item.id &&
        previous?.agentId == item.agentId &&
        previous?.task == task) {
      return;
    }
    _activities.remove(operation);
    _activities[operation] = OxAgentActivity._(
      agentId: item.agentId,
      kind: OxAgentActivityKind.reading,
      startedAt: DateTime.now(),
      reading: item,
      task: task,
    );
    notifyListeners();
  }

  void beginActivity(
    Object operation,
    OxAgentActivityKind kind, {
    required String agentId,
    OxChatTaskRef? task,
  }) {
    if (_disposed ||
        kind == OxAgentActivityKind.reading ||
        agentId.isEmpty ||
        (task != null && task.agent != agentId)) {
      return;
    }
    _activities[operation] = OxAgentActivity._(
      agentId: agentId,
      kind: kind,
      startedAt: DateTime.now(),
      task: task,
    );
    notifyListeners();
  }

  void end(Object operation) {
    if (_disposed || _activities.remove(operation) == null) return;
    notifyListeners();
  }

  void _removeEndedReadings() {
    final before = _activities.length;
    _activities.removeWhere((_, activity) {
      final item = activity.reading;
      return item != null && !_reading.isReading(item);
    });
    if (before != _activities.length) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _workspace.removeListener(_removeEndedReadings);
    _reading.removeListener(_removeEndedReadings);
    _activities.clear();
    _requests.clear();
    _remoteTasks.clear();
    _conversationTasks.clear();
    super.dispose();
  }
}
