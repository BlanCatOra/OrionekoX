enum OxTaskConnectionState { connected, disconnected, reconnecting }

class OxTaskNotificationPayload {
  const OxTaskNotificationPayload({
    required this.taskId,
    required this.sessionId,
    required this.messageId,
    required this.deviceId,
    required this.summary,
    required this.fullTextRef,
    required this.connectionState,
    required this.lastKnownStatus,
    required this.permissionGranted,
    required this.createdAt,
  });

  final String taskId;
  final String sessionId;
  final String messageId;
  final String deviceId;
  final String summary;
  final String fullTextRef;
  final OxTaskConnectionState connectionState;
  final String lastKnownStatus;
  final bool permissionGranted;
  final DateTime createdAt;

  String get displayStatus {
    if (connectionState == OxTaskConnectionState.disconnected) {
      return '已断线 · 最后已知状态：$lastKnownStatus（点击恢复）';
    }
    if (connectionState == OxTaskConnectionState.reconnecting) {
      return '重连中 · 最后已知状态：$lastKnownStatus';
    }
    return lastKnownStatus;
  }
}

class OxNotificationTapTarget {
  const OxNotificationTapTarget({
    required this.taskId,
    required this.sessionId,
    required this.messageId,
    required this.deviceId,
    required this.route,
    required this.recoveryRequired,
  });

  final String taskId;
  final String sessionId;
  final String messageId;
  final String deviceId;
  final String route;
  final bool recoveryRequired;
}

/// 用户在通知上点「停止」时产生的请求。
///
/// 服务只负责产生请求，真实停止由执行通道完成；
/// 断线时 [requiresReconnect] 为真，调用方需先恢复连接再重放。
class OxNotificationStopRequest {
  const OxNotificationStopRequest({
    required this.taskId,
    required this.sessionId,
    required this.deviceId,
    required this.connectionState,
    required this.requiresReconnect,
  });

  final String taskId;
  final String sessionId;
  final String deviceId;
  final OxTaskConnectionState connectionState;
  final bool requiresReconnect;
}

/// 通知与跨端任务一致服务：
/// 通知仅携带摘要与稳定 ID，原文保留在应用内，支持断线状态与权限拒绝降级。
class OxNotificationSyncService {
  static const int maxSummaryRunes = 64;

  final Map<String, String> _inAppFullText = <String, String>{};
  final Map<String, OxTaskNotificationPayload> _records =
      <String, OxTaskNotificationPayload>{};
  final List<OxTaskNotificationPayload> _dispatchedNotifications =
      <OxTaskNotificationPayload>[];

  /// 已被用户请求停止的任务 id，保证停止操作幂等。
  final Set<String> _stoppedTaskIds = <String>{};

  List<OxTaskNotificationPayload> get dispatchedNotifications =>
      List<OxTaskNotificationPayload>.unmodifiable(_dispatchedNotifications);

  String? readInAppFullText(String fullTextRef) => _inAppFullText[fullTextRef];

  static String summarizeText(String fullText) {
    final normalized = fullText.replaceAll(RegExp(r'\s+'), ' ').trim();
    final runes = normalized.runes.toList();
    if (runes.length <= maxSummaryRunes) return normalized;
    return '${String.fromCharCodes(runes.take(maxSummaryRunes - 1))}…';
  }

  OxTaskNotificationPayload buildAndDispatch({
    required String taskId,
    required String sessionId,
    required String messageId,
    required String deviceId,
    required String fullText,
    required OxTaskConnectionState connectionState,
    required String lastKnownStatus,
    required bool permissionGranted,
  }) {
    final ref = 'ref:$sessionId:$messageId';
    _inAppFullText[ref] = fullText;

    final payload = OxTaskNotificationPayload(
      taskId: taskId,
      sessionId: sessionId,
      messageId: messageId,
      deviceId: deviceId,
      summary: summarizeText(fullText),
      fullTextRef: ref,
      connectionState: connectionState,
      lastKnownStatus: lastKnownStatus,
      permissionGranted: permissionGranted,
      createdAt: DateTime.now(),
    );

    _records[taskId] = payload;
    if (permissionGranted) {
      _dispatchedNotifications.add(payload);
    }
    return payload;
  }

  OxNotificationTapTarget? resolveTapTarget(String taskId) {
    final record = _records[taskId];
    if (record == null) return null;
    return OxNotificationTapTarget(
      taskId: record.taskId,
      sessionId: record.sessionId,
      messageId: record.messageId,
      deviceId: record.deviceId,
      route: '/chat/${record.sessionId}?msg=${record.messageId}',
      recoveryRequired:
          record.connectionState != OxTaskConnectionState.connected,
    );
  }

  /// 通知上的「停止」动作：返回需要停止的任务，由调用方交给真实执行通道。
  ///
  /// 停止为用户主动操作，需满足：
  /// - 幂等：同一任务重复点停止只产生一次停止请求
  /// - 不误伤：只停止目标任务，其他任务的通知保持不变
  /// - 可追溯：停止后该任务的通知从已派发列表移除，避免用户再点一次
  /// - 断线时可停止：连接断开时后台任务仍可能运行，仍允许发出停止请求
  ///
  /// 返回 null 表示该任务不存在或已停止过（无需再次请求）。
  OxNotificationStopRequest? requestStop(String taskId) {
    final record = _records[taskId];
    if (record == null) return null;
    if (_stoppedTaskIds.contains(taskId)) return null;
    _stoppedTaskIds.add(taskId);
    _dispatchedNotifications.removeWhere((n) => n.taskId == taskId);
    return OxNotificationStopRequest(
      taskId: record.taskId,
      sessionId: record.sessionId,
      deviceId: record.deviceId,
      connectionState: record.connectionState,
      // 断线时无法直接下发停止指令，需要先恢复连接再重放。
      requiresReconnect:
          record.connectionState != OxTaskConnectionState.connected,
    );
  }

  /// 该任务是否已被用户请求停止。
  bool isStopRequested(String taskId) => _stoppedTaskIds.contains(taskId);

  /// 已请求停止但尚未确认的任务，供重连后重放。
  List<OxNotificationStopRequest> pendingStops() => _stoppedTaskIds
      .where((id) => _records.containsKey(id))
      .map((id) {
        final r = _records[id]!;
        return OxNotificationStopRequest(
          taskId: r.taskId,
          sessionId: r.sessionId,
          deviceId: r.deviceId,
          connectionState: r.connectionState,
          requiresReconnect:
              r.connectionState != OxTaskConnectionState.connected,
        );
      })
      .toList(growable: false);
}
