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

/// 通知与跨端任务一致服务：
/// 通知仅携带摘要与稳定 ID，原文保留在应用内，支持断线状态与权限拒绝降级。
class OxNotificationSyncService {
  static const int maxSummaryRunes = 64;

  final Map<String, String> _inAppFullText = <String, String>{};
  final Map<String, OxTaskNotificationPayload> _records =
      <String, OxTaskNotificationPayload>{};
  final List<OxTaskNotificationPayload> _dispatchedNotifications =
      <OxTaskNotificationPayload>[];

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
}
