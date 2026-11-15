import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/ox_terminal_service.dart';
import 'package:orionekox/features/terminal/ox_terminal_controller.dart';
import 'package:orionekox/features/terminal/terminal_session_page.dart';

class _WidgetFakeTerminalBridge implements OxTerminalBridge {
  final StreamController<OxTerminalEvent> _events =
      StreamController<OxTerminalEvent>.broadcast();
  final List<Map<String, String>> writes = <Map<String, String>>[];
  int _seq = 0;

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
    int rows = 24,
    int columns = 80,
    int history = 5000,
  }) async {
    _seq += 1;
    return OxTerminalSpawnInfo(
      sessionId: sessionId,
      pid: 4000 + _seq,
      shell: shell,
      cwd: '/tmp',
    );
  }

  @override
  Future<void> writeText(String sessionId, String text) async {
    writes.add(<String, String>{'sessionId': sessionId, 'text': text});
  }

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
      OxTerminalFrame(
        rows: 24,
        columns: 80,
        cursorRow: 0,
        cursorColumn: 0,
        cursorVisible: true,
        history: 0,
        scrollTotal: 0,
        alternate: false,
        cells: Int32List(8),
      );

  @override
  Future<bool> stopSession(String sessionId) async => true;

  @override
  Future<bool> closeSession(String sessionId) async => true;

  @override
  Future<String?> getCwd(String sessionId) async => '/tmp';

  @override
  Future<bool> isAlive(String sessionId) async => true;

  Future<void> dispose() => _events.close();
}

class _CtrlCTestBridge extends _WidgetFakeTerminalBridge {
  _CtrlCTestBridge(this.recordedKeys);
  final List<Map<String, Object?>> recordedKeys;

  @override
  Future<void> sendKey(
    String sessionId, {
    required int key,
    int modifiers = 0,
    bool unicode = false,
  }) async {
    recordedKeys.add(<String, Object?>{
      'sessionId': sessionId,
      'key': key,
      'modifiers': modifiers,
      'unicode': unicode,
    });
  }

  @override
  Future<OxTerminalFrame?> getFrame(String sessionId, {int scroll = 0}) async {
    const text = '/dev/pts/0';
    const cols = 16;
    final cells = Int32List(8 + cols * 10);
    cells[0] = 1;
    cells[1] = cols;
    cells[4] = 1;
    for (var i = 0; i < text.length; i++) {
      final at = 8 + i * 10;
      cells[at] = text.codeUnitAt(i);
      cells[at + 6] = 0xFFFFFFFF;
      cells[at + 7] = 0xFF000000;
      cells[at + 9] = 1;
    }
    return OxTerminalFrame(
      rows: 1,
      columns: cols,
      cursorRow: 0,
      cursorColumn: text.length,
      cursorVisible: true,
      history: 0,
      scrollTotal: 0,
      alternate: false,
      cells: cells,
    );
  }
}

void main() {
  testWidgets('隐藏 IME 中文组合仅 commit 一次，切会话后旧连接不写新会话且无可见 TextField', (
    tester,
  ) async {
    final bridge = _WidgetFakeTerminalBridge();
    addTearDown(bridge.dispose);
    final controller = OxTerminalController(bridge: bridge);
    addTearDown(controller.dispose);

    final themeCtrl = OxThemeController();
    addTearDown(themeCtrl.dispose);

    await tester.pumpWidget(
      OxThemeHost(
        controller: themeCtrl,
        child: MaterialApp(home: TerminalSessionPage(controller: controller)),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(TextField), findsNothing);
    await tester.tap(find.text('创建本地 Shell'));
    await tester.pumpAndSettle();

    expect(find.byType(TextField), findsNothing);
    final s1Id = controller.activeSession!.id;

    final editable = tester.widget<EditableText>(find.byType(EditableText));
    final oldImeCtrl = editable.controller;

    oldImeCtrl.value = const TextEditingValue(
      text: ' nihao',
      selection: TextSelection.collapsed(offset: 6),
      composing: TextRange(start: 1, end: 6),
    );
    await tester.pump();
    expect(bridge.writes, isEmpty);

    oldImeCtrl.value = const TextEditingValue(
      text: ' 你好',
      selection: TextSelection.collapsed(offset: 3),
    );
    await tester.pump();
    expect(bridge.writes.length, 1);
    expect(bridge.writes.single['sessionId'], s1Id);
    expect(bridge.writes.single['text'], '你好');

    await controller.createNewSession(name: 'tty2');
    await tester.pumpAndSettle();
    expect(controller.activeSession!.id, isNot(s1Id));

    oldImeCtrl.value = const TextEditingValue(
      text: ' 串台测试',
      selection: TextSelection.collapsed(offset: 5),
    );
    await tester.pump();
    expect(bridge.writes.length, 1);
  });

  testWidgets(
    '点击 Ctrl+C 按钮仅发送单次 sendKey(key=99, modifiers=4, unicode=true) 且读取 Semantics 输出',
    (tester) async {
      final recordedKeys = <Map<String, Object?>>[];
      final bridge = _CtrlCTestBridge(recordedKeys);
      addTearDown(bridge.dispose);
      final controller = OxTerminalController(bridge: bridge);
      addTearDown(controller.dispose);
      final themeCtrl = OxThemeController();
      addTearDown(themeCtrl.dispose);

      await tester.pumpWidget(
        OxThemeHost(
          controller: themeCtrl,
          child: MaterialApp(home: TerminalSessionPage(controller: controller)),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('创建本地 Shell'));
      await tester.pumpAndSettle();

      final semNode = tester.getSemantics(find.bySemanticsLabel('终端屏幕'));
      expect(semNode.value, contains('/dev/pts/0'));

      await tester.tap(find.text('Ctrl+C'));
      await tester.pump();

      expect(bridge.writes, isEmpty);
      expect(recordedKeys.length, 1);
      expect(recordedKeys.single['key'], 99);
      expect(recordedKeys.single['modifiers'], 4);
      expect(recordedKeys.single['unicode'], isTrue);
    },
  );
}
