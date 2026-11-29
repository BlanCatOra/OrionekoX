import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/ox_terminal_service.dart';
import 'package:orionekox/features/terminal/ox_terminal_controller.dart';

/// D10-I02：用户控制的后台终端、退出/取消与资源回收。
///
/// 重点验证 dispose 时的资源回收：
/// - 所有会话都被 closeSession
/// - 桥接抛异常时不影响其余会话回收，也不产生未捕获异常
/// - dispose 后再操作一律无效（不产生新的桥接调用）
class _RecordingBridge implements OxTerminalBridge {
  _RecordingBridge({this.failClose = false, this.throwOnClose = false});

  final List<String> closed = [];
  final List<String> stopped = [];
  int createCalls = 0;
  bool failClose;
  bool throwOnClose;
  final StreamController<OxTerminalEvent> _events =
      StreamController<OxTerminalEvent>.broadcast();

  @override
  bool get isPlatformSupported => true;

  @override
  String get unsupportedReason => '';

  @override
  Stream<OxTerminalEvent> get events => _events.stream;

  @override
  Future<OxTerminalSpawnInfo> createSession({
    required String sessionId,
    String shell = '/system/bin/sh',
    String? cwd,
    String? ubuntuStartupCommand,
    int rows = 24,
    int columns = 80,
    int history = 5000,
  }) async {
    createCalls++;
    return OxTerminalSpawnInfo(
      sessionId: sessionId,
      pid: 1000 + createCalls,
      shell: shell,
      cwd: cwd ?? '/tmp',
    );
  }

  @override
  Future<bool> closeSession(String sessionId) async {
    closed.add(sessionId);
    if (throwOnClose) throw StateError('平台通道已卸载');
    return !failClose;
  }

  @override
  Future<bool> stopSession(String sessionId) async {
    stopped.add(sessionId);
    return true;
  }

  @override
  Future<void> writeText(String sessionId, String text) async {}

  @override
  Future<void> sendKey(
    String sessionId, {
    required int key,
    int modifiers = 0,
    bool unicode = false,
  }) async {}

  @override
  Future<void> pasteText(String sessionId, String text) async {}

  @override
  Future<void> resize(
    String sessionId, {
    required int rows,
    required int columns,
  }) async {}

  @override
  Future<OxTerminalFrame?> getFrame(String sessionId, {int scroll = 0}) async =>
      null;

  @override
  Future<String?> getCwd(String sessionId) async => '/tmp';

  @override
  Future<bool> isAlive(String sessionId) async => true;

  Future<void> dispose() async {
    await _events.close();
  }
}

void main() {
  group('dispose 回收所有会话', () {
    test('三个会话全部被 closeSession', () async {
      final bridge = _RecordingBridge();
      final ctrl = OxTerminalController(bridge: bridge, configuredSecret: '');
      addTearDown(bridge.dispose);

      final ids = <String>[];
      for (var i = 0; i < 3; i++) {
        final entry = await ctrl.createNewSession();
        ids.add(entry!.id);
      }
      expect(ctrl.sessions.length, 3);

      ctrl.dispose();
      // 让 unawaited 的 Future 有机会执行
      await Future<void>.delayed(Duration.zero);

      expect(bridge.closed.length, 3);
      expect(bridge.closed.toSet(), ids.toSet());
    });

    test('无会话时 dispose 不调用 closeSession', () async {
      final bridge = _RecordingBridge();
      final ctrl = OxTerminalController(bridge: bridge, configuredSecret: '');
      addTearDown(bridge.dispose);

      ctrl.dispose();
      await Future<void>.delayed(Duration.zero);

      expect(bridge.closed, isEmpty);
    });

    test('桥接抛异常时其余会话仍被回收', () async {
      final bridge = _RecordingBridge(throwOnClose: true);
      final ctrl = OxTerminalController(bridge: bridge, configuredSecret: '');
      addTearDown(bridge.dispose);

      for (var i = 0; i < 3; i++) {
        await ctrl.createNewSession();
      }

      // 不应抛出未捕获异常
      ctrl.dispose();
      await Future<void>.delayed(Duration.zero);

      // 三个都尝试过关闭（即使每个都抛异常）
      expect(bridge.closed.length, 3);
    });

    test('closeSession 返回 false 时其余会话仍被回收', () async {
      final bridge = _RecordingBridge(failClose: true);
      final ctrl = OxTerminalController(bridge: bridge, configuredSecret: '');
      addTearDown(bridge.dispose);

      for (var i = 0; i < 2; i++) {
        await ctrl.createNewSession();
      }

      ctrl.dispose();
      await Future<void>.delayed(Duration.zero);

      expect(bridge.closed.length, 2);
    });

    test('dispose 后会话列表清空且活动索引为 -1', () async {
      final bridge = _RecordingBridge();
      final ctrl = OxTerminalController(bridge: bridge, configuredSecret: '');
      addTearDown(bridge.dispose);

      await ctrl.createNewSession();
      expect(ctrl.sessions, isNotEmpty);

      ctrl.dispose();
      expect(ctrl.sessions, isEmpty);
      expect(ctrl.activeIndex, -1);
    });

    test('dispose 后不再创建新会话', () async {
      final bridge = _RecordingBridge();
      final ctrl = OxTerminalController(bridge: bridge, configuredSecret: '');
      addTearDown(bridge.dispose);

      ctrl.dispose();
      final created = await ctrl.createNewSession();

      expect(created, isNull);
      expect(bridge.createCalls, 0);
    });

    test('dispose 后 closeSession 返回 false 且不触达桥接', () async {
      final bridge = _RecordingBridge();
      final ctrl = OxTerminalController(bridge: bridge, configuredSecret: '');
      addTearDown(bridge.dispose);

      await ctrl.createNewSession();
      ctrl.dispose();
      final before = bridge.closed.length;

      expect(await ctrl.closeSession(0), isFalse);
      expect(bridge.closed.length, before);
    });

    test('dispose 后 stopActiveSession 不触达桥接', () async {
      final bridge = _RecordingBridge();
      final ctrl = OxTerminalController(bridge: bridge, configuredSecret: '');
      addTearDown(bridge.dispose);

      await ctrl.createNewSession();
      ctrl.dispose();

      await ctrl.stopActiveSession();
      expect(bridge.stopped, isEmpty);
    });
  });

  group('用户取消与停止', () {
    test('停止当前会话后显示进程报告的退出码', () async {
      final bridge = _RecordingBridge();
      final ctrl = OxTerminalController(bridge: bridge, configuredSecret: '');
      addTearDown(bridge.dispose);
      addTearDown(ctrl.dispose);

      await ctrl.createNewSession();
      final s = ctrl.activeSession!;
      expect(s.alive, isTrue);

      await ctrl.stopActiveSession();

      expect(bridge.stopped, [s.id]);
      expect(s.alive, isFalse);
      expect(s.exitCode, isNull);
      bridge._events.add(OxTerminalExitEvent(s.id, 143));
      await Future<void>.delayed(Duration.zero);
      expect(s.exitCode, 143);
    });

    test('已停止的会话再次 stop 不重复调用桥接', () async {
      final bridge = _RecordingBridge();
      final ctrl = OxTerminalController(bridge: bridge, configuredSecret: '');
      addTearDown(bridge.dispose);
      addTearDown(ctrl.dispose);

      await ctrl.createNewSession();
      await ctrl.stopActiveSession();
      await ctrl.stopActiveSession();

      expect(bridge.stopped.length, 1);
    });

    test('无活动会话时 stop 是空操作', () async {
      final bridge = _RecordingBridge();
      final ctrl = OxTerminalController(bridge: bridge, configuredSecret: '');
      addTearDown(bridge.dispose);
      addTearDown(ctrl.dispose);

      await ctrl.stopActiveSession();
      expect(bridge.stopped, isEmpty);
    });
  });
}
