import 'package:flutter/foundation.dart';

import '../attachments/ox_workspace_store.dart';
import '../ox_notification_sync_service.dart';
import 'ox_agent_reading_store.dart';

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
  approval('等你确认');

  const OxAgentRequestKind(this.label);

  final String label;
}

typedef OxAgentRequest = ({
  OxAgentRequestKind kind,
  OxChatTaskRef task,
  String sessionTitle,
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
  bool _disposed = false;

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
    super.dispose();
  }
}
