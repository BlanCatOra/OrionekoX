import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/ox_notification_sync_service.dart';

/// 验证锁屏、切页与通知停止操作的幂等性与隔离性。
///
/// 本文件覆盖「通知停止操作」：用户从通知点停止时
/// - 幂等：重复点只产生一次请求
/// - 不误伤：只停止目标任务
/// - 可追溯：停止后通知从已派发列表移除
/// - 断线时可停止：标记 requiresReconnect，重连后重放
OxNotificationSyncService buildService() => OxNotificationSyncService();

OxTaskNotificationPayload dispatch(
  OxNotificationSyncService s, {
  required String taskId,
  OxTaskConnectionState state = OxTaskConnectionState.connected,
  bool permissionGranted = true,
}) =>
    s.buildAndDispatch(
      taskId: taskId,
      sessionId: 'sess-$taskId',
      messageId: 'msg-$taskId',
      deviceId: 'dev-1',
      fullText: '任务 $taskId 的完整原文内容',
      connectionState: state,
      lastKnownStatus: 'running',
      permissionGranted: permissionGranted,
    );

void main() {
  group('通知停止：幂等', () {
    test('首次停止返回请求', () {
      final s = buildService();
      dispatch(s, taskId: 't1');

      final req = s.requestStop('t1');
      expect(req, isNotNull);
      expect(req!.taskId, 't1');
      expect(req.sessionId, 'sess-t1');
      expect(req.deviceId, 'dev-1');
    });

    test('重复停止返回 null，不产生第二个请求', () {
      final s = buildService();
      dispatch(s, taskId: 't1');

      expect(s.requestStop('t1'), isNotNull);
      expect(s.requestStop('t1'), isNull);
      expect(s.requestStop('t1'), isNull);
    });

    test('isStopRequested 反映真实状态', () {
      final s = buildService();
      dispatch(s, taskId: 't1');

      expect(s.isStopRequested('t1'), isFalse);
      s.requestStop('t1');
      expect(s.isStopRequested('t1'), isTrue);
    });

    test('不存在的任务停止返回 null', () {
      final s = buildService();
      expect(s.requestStop('missing'), isNull);
      expect(s.isStopRequested('missing'), isFalse);
    });
  });

  group('通知停止：不误伤其他任务', () {
    test('只停止目标任务，其他任务仍可点击', () {
      final s = buildService();
      dispatch(s, taskId: 't1');
      dispatch(s, taskId: 't2');
      dispatch(s, taskId: 't3');

      s.requestStop('t2');

      expect(s.isStopRequested('t1'), isFalse);
      expect(s.isStopRequested('t2'), isTrue);
      expect(s.isStopRequested('t3'), isFalse);
      // 其他任务的点击目标仍然可解析
      expect(s.resolveTapTarget('t1'), isNotNull);
      expect(s.resolveTapTarget('t3'), isNotNull);
    });

    test('停止后该任务的通知从已派发列表移除', () {
      final s = buildService();
      dispatch(s, taskId: 't1');
      dispatch(s, taskId: 't2');
      expect(s.dispatchedNotifications.length, 2);

      s.requestStop('t1');

      expect(s.dispatchedNotifications.length, 1);
      expect(s.dispatchedNotifications.single.taskId, 't2');
    });

    test('停止后仍能解析该任务的点击目标（供用户回到会话查看）', () {
      final s = buildService();
      dispatch(s, taskId: 't1');
      s.requestStop('t1');

      final target = s.resolveTapTarget('t1');
      expect(target, isNotNull);
      expect(target!.route, '/chat/sess-t1?msg=msg-t1');
    });
  });

  group('通知停止：断线场景', () {
    test('断线时仍允许停止，但标记需重连', () {
      final s = buildService();
      dispatch(s, taskId: 't1', state: OxTaskConnectionState.disconnected);

      final req = s.requestStop('t1');
      expect(req, isNotNull);
      expect(req!.requiresReconnect, isTrue);
      expect(req.connectionState, OxTaskConnectionState.disconnected);
    });

    test('重连中同样标记需重连', () {
      final s = buildService();
      dispatch(s, taskId: 't1', state: OxTaskConnectionState.reconnecting);

      final req = s.requestStop('t1');
      expect(req!.requiresReconnect, isTrue);
    });

    test('在线时不需要重连', () {
      final s = buildService();
      dispatch(s, taskId: 't1');

      final req = s.requestStop('t1');
      expect(req!.requiresReconnect, isFalse);
    });

    test('待重放的停止请求包含断线任务', () {
      final s = buildService();
      dispatch(s, taskId: 't1', state: OxTaskConnectionState.disconnected);
      dispatch(s, taskId: 't2');

      s.requestStop('t1');
      s.requestStop('t2');

      final pending = s.pendingStops();
      expect(pending.length, 2);
      final t1 = pending.firstWhere((p) => p.taskId == 't1');
      expect(t1.requiresReconnect, isTrue);
      final t2 = pending.firstWhere((p) => p.taskId == 't2');
      expect(t2.requiresReconnect, isFalse);
    });

    test('未停止任何任务时待重放列表为空', () {
      final s = buildService();
      dispatch(s, taskId: 't1');
      expect(s.pendingStops(), isEmpty);
    });
  });

  group('通知停止：权限被拒时', () {
    test('权限被拒（未派发通知）时仍可请求停止', () {
      final s = buildService();
      dispatch(s, taskId: 't1', permissionGranted: false);
      expect(s.dispatchedNotifications, isEmpty);

      final req = s.requestStop('t1');
      expect(req, isNotNull);
      expect(s.isStopRequested('t1'), isTrue);
    });
  });

  group('通知停止：与应用内原文的关系', () {
    test('停止后应用内原文仍可读取', () {
      final s = buildService();
      final payload = dispatch(s, taskId: 't1');
      s.requestStop('t1');

      expect(s.readInAppFullText(payload.fullTextRef),
          '任务 t1 的完整原文内容');
    });
  });
}
