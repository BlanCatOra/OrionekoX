import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_router.dart';
import 'package:orionekox/app/ox_v4_drawer.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';
import 'package:orionekox/features/terminal/ox_terminal_canvas.dart';
import 'package:orionekox/features/terminal/ox_terminal_controller.dart';
import 'package:orionekox/main.dart';

void main() {
  testWidgets('终端焦点把 Escape 交给现有会话，功能键与菜单和对话框各归其位', (tester) async {
    const originalId = 'pty_main_original_1';
    const otherId = 'pty_main_other_2';
    final directory = Directory.systemTemp.createTempSync(
      'ox-terminal-escape-',
    );
    addTearDown(() => directory.deleteSync(recursive: true));
    final storage = OxPersistenceService(
      filePath: '${directory.path}/state.json',
    );
    storage.saveSync({
      'onboardingCompleted': true,
      'defaultStartupRoot': 'chat',
    });
    final router = OxRouter();
    addTearDown(router.dispose);
    tester.view.physicalSize = const Size(840, 680);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const terminal = MethodChannel('orionekox/terminal');
    const events = MethodChannel('orionekox/terminal_events');
    final calls = <MethodCall>[];
    Map<String, Object?> session(
      String id,
      String name,
      int pid, {
      bool selected = false,
    }) => {
      'sessionId': id,
      'pid': pid,
      'shell': '/bin/sh',
      'cwd': directory.path,
      'name': name,
      'agent': null,
      'selected': selected,
      'alive': true,
    };
    messenger.setMockMethodCallHandler(events, (_) async => null);
    messenger.setMockMethodCallHandler(terminal, (call) async {
      calls.add(call);
      return switch (call.method) {
        'runningSessions' => [
          session(originalId, '原终端', 501, selected: true),
          session(otherId, '另一个终端', 502),
        ],
        _ => null,
      };
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(terminal, null);
      messenger.setMockMethodCallHandler(events, null);
    });

    Future<void> tap(Finder finder) async {
      expect(finder.hitTestable(), findsOneWidget);
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    Future<void> escape() async {
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
    }

    Iterable<Object?> input() => calls
        .where(
          (call) =>
              const {'sendKey', 'writeText', 'pasteText'}.contains(call.method),
        )
        .map((call) => call.arguments);

    await tester.pumpWidget(OxApp(persistence: storage, router: router));
    await tester.pumpAndSettle();
    final chat = find.byType(ChatWorkbenchPage);
    final chatId = tester
        .widget<ChatWorkbenchPage>(chat)
        .runtime!
        .activeSessionId;
    final navigation = find.bySemanticsLabel('打开 OrionekoX 导航面板');
    final drawer = find.byType(OxV4DrawerPanel);
    final more = find.bySemanticsLabel('更多操作');
    await tap(navigation);
    await tap(find.descendant(of: drawer, matching: find.text('终端')));
    final terminalRoute = router.activeSubEntry;
    expect(terminalRoute?.subRoute, OxSubRouteId.terminal);

    final canvas = find.byType(OxTerminalCanvas);
    final controller = tester.widget<OxTerminalCanvas>(canvas).controller;
    expect(controller.sessions.map((session) => session.id), [
      originalId,
      otherId,
    ]);
    final active = controller.activeSession;
    expect(active?.id, originalId);
    final editor = find.descendant(
      of: canvas,
      matching: find.byWidgetPredicate((widget) => widget is EditableText),
    );
    await tap(canvas);
    expect(
      tester.widget<EditableText>(editor).focusNode.hasPrimaryFocus,
      isTrue,
    );

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    await tester.pumpAndSettle();
    expect(router.activeSubEntry, same(terminalRoute));
    expect(controller.activeSession, same(active));
    await escape();
    Map<String, Object> forwarded(int key, [int modifiers = 0]) => {
      'owner': 'main',
      'sessionId': originalId,
      'key': key,
      'modifiers': modifiers,
      'unicode': false,
    };
    final expected = [
      forwarded(OxPtyKeyCode.arrowLeft),
      forwarded(OxPtyKeyCode.arrowLeft, OxPtyKeyCode.modAlt),
      forwarded(OxPtyKeyCode.escape),
    ];
    expect(input(), expected);
    expect(router.activeSubEntry, same(terminalRoute));
    expect(controller.activeSession, same(active));
    expect(
      tester.widget<EditableText>(editor).focusNode.hasPrimaryFocus,
      isTrue,
    );

    const functions = [
      LogicalKeyboardKey.f1,
      LogicalKeyboardKey.f2,
      LogicalKeyboardKey.f3,
      LogicalKeyboardKey.f4,
      LogicalKeyboardKey.f5,
      LogicalKeyboardKey.f6,
      LogicalKeyboardKey.f7,
      LogicalKeyboardKey.f8,
      LogicalKeyboardKey.f9,
      LogicalKeyboardKey.f10,
      LogicalKeyboardKey.f11,
      LogicalKeyboardKey.f12,
    ];
    for (final key in functions) {
      await tester.sendKeyEvent(key);
    }
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.f5);
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.f5);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.f5);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.f12);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    await tester.pumpAndSettle();
    expected.addAll([
      for (var n = 1; n <= 12; n++) forwarded(256 + n),
      forwarded(261, OxPtyKeyCode.modShift),
      forwarded(261, OxPtyKeyCode.modShift),
      forwarded(268, OxPtyKeyCode.modCtrl | OxPtyKeyCode.modAlt),
    ]);
    expect(input(), expected);

    await tap(more);
    final rename = find.text('重命名终端');
    expect(rename.hitTestable(), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.f5);
    await tester.pumpAndSettle();
    expect(rename.hitTestable(), findsOneWidget);
    expect(input(), expected);
    await escape();
    expect(rename, findsNothing);
    expect(input(), expected);
    expect(router.activeSubEntry, same(terminalRoute));

    await tap(canvas);
    await tap(more);
    await tap(rename);
    expect(find.text('输入终端会话名称'), findsOneWidget);
    await tester.enterText(find.byType(EditableText), '未保存的名字');
    await tester.sendKeyEvent(LogicalKeyboardKey.f12);
    await tester.pumpAndSettle();
    expect(input(), expected);
    await escape();
    expect(find.text('输入终端会话名称'), findsNothing);
    expect(input(), expected);
    expect(router.activeSubEntry, same(terminalRoute));
    expect(controller.activeSession?.name, '原终端');

    await tap(canvas);
    await tap(navigation);
    expect(drawer, findsOneWidget);
    await escape();
    expect(drawer, findsNothing);
    expect(input(), expected);
    expect(router.activeSubEntry, same(terminalRoute));
    expect(tester.widget<EditableText>(editor).focusNode.hasFocus, isFalse);

    await escape();
    expect(router.activeSubEntry, isNull);
    expect(
      tester.widget<ChatWorkbenchPage>(chat).runtime!.activeSessionId,
      chatId,
    );
    expect(input(), expected);
    expect(active?.alive, isTrue);
    expect(
      calls.where(
        (call) => const {'stopSession', 'closeSession'}.contains(call.method),
      ),
      isEmpty,
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));
}
