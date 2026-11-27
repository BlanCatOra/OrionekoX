import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/ox_terminal_service.dart';
import 'package:orionekox/features/terminal/ox_terminal_controller.dart';
import 'package:orionekox/features/terminal/terminal_session_page.dart';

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

  testWidgets('Ubuntu 返回保留任务，离开期间退出的标签再次打开可查看并关闭', (tester) async {
    const id = 'pty_ubuntu_saved_1';
    int? status;
    var closed = false;
    respond((call) async {
      final args = call.arguments as Map;
      expect(args['owner'], 'ubuntu');
      return switch (call.method) {
        'runningSessions' => [
          if (!closed)
            {
              ...row(id, '安装', selected: true),
              'alive': status == null,
              'exitCode': status,
            },
        ],
        'closeSession' when args['sessionId'] == id => closed = true,
        _ => null,
      };
    });
    final theme = OxThemeController();
    addTearDown(theme.dispose);
    await tester.pumpWidget(
      OxThemeHost(
        controller: theme,
        child: MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => TerminalSessionPage(
                    ubuntu: true,
                    bridge: MethodChannelOxTerminalBridge(
                      owner: 'ubuntu',
                      platformSupportedOverride: true,
                    ),
                  ),
                ),
              ),
              child: const Text('打开 Ubuntu 终端'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开 Ubuntu 终端'));
    await tester.pumpAndSettle();
    expect(find.text('结束会话'), findsOneWidget);
    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();
    expect(closed, isFalse);
    status = 23;
    await tester.tap(find.text('打开 Ubuntu 终端'));
    await tester.pumpAndSettle();
    expect(find.text('已退出 (23)'), findsOneWidget);
    expect(find.text('安装 (已退出)'), findsOneWidget);
    expect(find.text('结束会话'), findsNothing);
    expect(
      terminalCalls.any(
        (c) => c.method == 'createSession' || c.method == 'stopSession',
      ),
      isFalse,
    );
    await tester.tap(find.text('关闭标签'));
    await tester.pumpAndSettle();
    expect(closed, isTrue);
    expect(find.text('安装 (已退出)'), findsNothing);
  });

  test('结束会话的迟到回执不改动随后接回的界面', () async {
    final stopped = Completer<bool>();
    const id = 'pty_ubuntu_saved_3';
    respond(
      (call) async => switch (call.method) {
        'runningSessions' => [row(id, 'Ubuntu', selected: true)],
        'stopSession' => await stopped.future,
        _ => null,
      },
    );
    final first = controller('ubuntu');
    await first.openInitialSession();
    final stop = first.stopActiveSession();
    first.detach();
    final next = controller('ubuntu');
    await next.openInitialSession();
    await event({'type': 'exit', 'sessionId': id, 'status': 137});
    stopped.complete(true);
    await stop;
    expect(next.activeSession?.exitCode, 137);
    expect(next.activeSession?.alive, isFalse);
    next.detach();
  });
}
