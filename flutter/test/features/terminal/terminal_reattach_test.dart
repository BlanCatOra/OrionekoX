import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/ox_terminal_service.dart';
import 'package:orionekox/features/terminal/ox_terminal_controller.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const methods = MethodChannel('orionekox/terminal');
  const events = MethodChannel('orionekox/terminal_events');
  final terminalCalls = <MethodCall>[], subscriptions = <String>[];

  Map<String, Object?> row(String id, String name, {bool selected = false}) => {
    'sessionId': id,
    'name': name,
    'selected': selected,
    'agent': '向导',
    'shell': '/system/bin/sh',
    'cwd': '/project',
    'pid': 501,
  };

  Future<void> event(Map<String, Object?> payload) =>
      messenger.handlePlatformMessage(
        events.name,
        const StandardMethodCodec().encodeSuccessEnvelope(payload),
        (_) {},
      );

  OxTerminalController controller(String owner) => OxTerminalController(
    bridge: MethodChannelOxTerminalBridge(
      owner: owner,
      platformSupportedOverride: true,
    ),
  );

  void respond(Future<Object?> Function(MethodCall) handler) {
    messenger.setMockMethodCallHandler(methods, (call) {
      terminalCalls.add(call);
      return handler(call);
    });
  }

  setUp(() {
    terminalCalls.clear();
    subscriptions.clear();
    messenger.setMockMethodCallHandler(events, (call) async {
      subscriptions.add(call.method);
      return null;
    });
  });
  tearDown(() {
    messenger.setMockMethodCallHandler(methods, null);
    messenger.setMockMethodCallHandler(events, null);
  });

  test('首次进入和启动接回共用一次读取，保留原标签、光标帧、归属和 PID', () async {
    final rows = Completer<Object?>();
    respond(
      (call) async => switch (call.method) {
        'runningSessions' => await rows.future,
        'getFrame' => {
          'rows': 1,
          'columns': 1,
          'cursorRow': 0,
          'cursorColumn': 0,
          'cells': Int32List(18)..[8] = 65,
        },
        _ => null,
      },
    );
    final c = controller('main');
    final boot = c.restoreRunning();
    final open = c.openInitialSession();
    rows.complete([
      row('pty_main_old_2', '原终端', selected: true),
      row('pty_main_old_3', '另一路'),
    ]);
    expect(await boot, isTrue);
    final active = await open;
    expect(c.sessions.map((s) => s.name), ['原终端', '另一路']);
    expect(active?.pid, 501);
    expect(active?.occupiedByAgentName, '向导');
    expect(active?.frame?.extractPlainText(), 'A\n');
    expect(
      terminalCalls.where((c) => c.method == 'runningSessions'),
      hasLength(1),
    );
    expect(terminalCalls.any((c) => c.method == 'createSession'), isFalse);
    c.renameActiveSession('保留名字');
    c.switchSession(1);
    await Future<void>.delayed(Duration.zero);
    expect(
      terminalCalls.where((c) => c.method == 'updateSession').last.arguments,
      containsPair('sessionId', 'pty_main_old_3'),
    );
    c.detach();
    await Future<void>.delayed(Duration.zero);
    expect(terminalCalls.any((call) => call.method == 'closeSession'), isFalse);
  });

  test('接回期间的退出不复活；异常期间重试不创建 shell', () async {
    final rows = Completer<Object?>();
    var reads = 0;
    respond((call) async {
      if (call.method == 'runningSessions') {
        if (++reads == 1) throw PlatformException(code: 'DISCONNECTED');
        return rows.future;
      }
      return null;
    });
    final c = controller('main');
    expect(await c.openInitialSession(), isNull);
    expect(c.attachError, isNotNull);
    final restoring = c.openInitialSession();
    await Future<void>.delayed(Duration.zero);
    await event({'type': 'exit', 'sessionId': 'pty_main_old_1', 'status': 17});
    rows.complete([row('pty_main_old_1', '有限任务', selected: true)]);
    final item = await restoring;
    expect(item?.alive, isFalse);
    expect(item?.exitCode, 17);
    expect(c.attachError, isNull);
    expect(terminalCalls.any((c) => c.method == 'createSession'), isFalse);
    c.detach();
    await Future<void>.delayed(Duration.zero);
  });

  test('Ubuntu 领取自己的会话，退出 Ubuntu 页面后普通终端仍收事件', () async {
    respond((call) async {
      final args = Map<Object?, Object?>.from(call.arguments as Map);
      if (call.method == 'runningSessions') {
        final owner = args['owner'] as String;
        return [row('pty_${owner}_old_1', owner, selected: true)];
      }
      return null;
    });
    final a = controller('main'), b = controller('ubuntu');
    await Future.wait([a.restoreRunning(), b.restoreRunning()]);
    expect(subscriptions, ['listen']);
    expect(a.activeSession?.name, 'main');
    expect(b.activeSession?.name, 'ubuntu');
    b.dispose();
    await Future<void>.delayed(Duration.zero);
    final close = terminalCalls.singleWhere(
      (call) => call.method == 'closeSession',
    );
    expect(close.arguments, containsPair('owner', 'ubuntu'));
    expect(subscriptions, ['listen']);
    await event({'type': 'exit', 'sessionId': 'pty_main_old_1', 'status': 22});
    expect(a.activeSession?.exitCode, 22);
    a.detach();
    await Future<void>.delayed(Duration.zero);
    expect(subscriptions, ['listen', 'cancel']);
  });

  test('关闭旧界面后迟到的会话列表不触发创建或关闭', () async {
    final response = Completer<Object?>();
    respond((call) async => response.future);
    final c = controller('main');
    final open = c.openInitialSession();
    c.detach();
    response.complete([row('old_1', '此前')]);
    expect(await open, isNull);
    expect(terminalCalls.map((c) => c.method), ['runningSessions']);
  });
}
