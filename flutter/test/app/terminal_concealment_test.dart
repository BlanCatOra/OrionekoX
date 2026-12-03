import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/ox_terminal_service.dart';
import 'package:orionekox/features/terminal/ox_terminal_canvas.dart';
import 'package:orionekox/features/terminal/ox_terminal_controller.dart';
import 'package:orionekox/features/terminal/terminal_history_page.dart';
import 'package:orionekox/main.dart' show OxApp;

const _sessionId = 'pty_main_gallery';
const _sessionName = '展台终端';
const _visible = 'A|         |B\n |keep\nW|keep\n\nTAIL';
const _columns = 32;

int _cell(int row, int column) => 8 + (row * _columns + column) * 10;

Map<String, Object> _frame() {
  final cells = Int32List(8 + 6 * _columns * 10);
  for (var at = 8; at < cells.length; at += 10) {
    cells[at + 6] = 0xffe8e5dc;
    cells[at + 7] = 0xff111111;
    cells[at + 8] = 64;
    cells[at + 9] = 1;
  }
  void glyph(
    int row,
    int column,
    String text, {
    bool conceal = false,
    bool wide = false,
  }) {
    final at = _cell(row, column);
    for (final (i, codePoint) in text.runes.indexed) {
      cells[at + i] = codePoint;
    }
    if (conceal) cells[at + 8] |= 128;
    if (wide) {
      cells[at + 9] = 2;
      cells[at + 10] = -1;
      cells[at + 19] = 0;
    }
  }

  void line(int row, int column, String text, {bool conceal = false}) {
    for (final (i, codePoint) in text.runes.indexed) {
      glyph(row, column + i, String.fromCharCode(codePoint), conceal: conceal);
    }
  }

  line(0, 0, 'A|');
  line(0, 2, 'hidden', conceal: true);
  glyph(0, 8, '界', conceal: true, wide: true);
  glyph(0, 10, 'e\u0301', conceal: true);
  line(0, 11, '|B');
  glyph(1, 0, 'W', conceal: true);
  line(1, 1, '|keep');
  line(2, 0, 'W|keep');
  line(4, 0, 'TAIL');
  return {
    'rows': 6,
    'columns': _columns,
    'cursorRow': 1,
    'cursorColumn': 0,
    'cursorVisible': true,
    'cells': cells,
  };
}

void main() {
  test('屏幕提取和会话归档遮蔽单宽、宽字与组合字符，原帧不变', () {
    final frame = OxTerminalFrame.fromMap(_frame());
    final raw = frame.cells.toList();
    final session = OxPtySessionEntry(
      id: _sessionId,
      name: _sessionName,
      shell: '/bin/sh',
      cwd: '',
      frame: frame,
    );
    expect(frame.extractPlainText(), '$_visible\n\n');
    expect(session.historySnapshot()!.output, _visible);
    expect(frame.cells, raw);
  });

  testWidgets('遮蔽字符也不在聚焦块光标及无障碍描述中显示', (tester) async {
    await _mount(tester);
    final canvas = find.byType(OxTerminalCanvas);
    await _tap(tester, canvas);
    final input = find.descendant(
      of: canvas,
      matching: find.byWidgetPredicate((widget) => widget is EditableText),
    );
    expect(
      tester.widget<EditableText>(input).focusNode.hasPrimaryFocus,
      isTrue,
    );
    final paint = find.descendant(
      of: canvas,
      matching: find.byWidgetPredicate(
        (widget) => widget is CustomPaint && widget.painter != null,
      ),
    );
    final cursor = tester.getTopLeft(input) - tester.getTopLeft(paint);
    expect(cursor.dy, greaterThan(0));
    PaintPattern textAt(Offset target) => paints
      ..something(
        (method, args) =>
            method == #drawParagraph &&
            ((args[1] as Offset) - target).distance < 0.1,
      );
    expect(tester.renderObject(paint), textAt(Offset(0, cursor.dy * 2)));
    expect(tester.renderObject(paint), isNot(textAt(cursor)));
    expect(tester.getSemantics(find.bySemanticsLabel('终端屏幕')).value, _visible);
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

  testWidgets('保存画面经冷读回放、复制与选区复制都保留遮蔽位置', (tester) async {
    final clipboard = <String>[];
    final storage = await _mount(tester, clipboard: clipboard);
    await _tap(tester, find.bySemanticsLabel('更多操作'));
    final save = find.text('保存当前画面');
    expect(save.hitTestable(), findsOneWidget);
    await tester.runAsync(() async {
      await tester.tap(save);
      for (var i = 0; i < 80; i++) {
        if (storage.loadSync()['terminalHistory'] != null) return;
        await Future<void>.delayed(const Duration(milliseconds: 15));
      }
    });
    await tester.pumpAndSettle();
    final reopened = OxAppProviders(
      persistence: OxPersistenceService(filePath: storage.filePath),
    )..restoreFromDisk();
    addTearDown(reopened.dispose);
    final saved = reopened.terminalHistory.entries.single;
    expect(saved.sessionId, _sessionId);
    expect(saved.isScreen && !saved.isSession, isTrue);

    await tester.pumpWidget(
      MaterialApp(
        home: OxThemeHost(
          controller: reopened.themeController,
          child: TerminalHistoryPage(providers: reopened),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final title = find.text(_sessionName);
    await _tap(tester, title);
    final output = find.widgetWithText(SelectableText, saved.output);
    expect(output, findsOneWidget);
    await _tap(tester, find.text('复制画面'));
    await _tap(tester, title);
    await _tap(tester, output);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    await _tap(tester, find.text('复制选区'));

    expect(clipboard, [_visible, _visible]);
    expect(saved.output, _visible);
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));
}

Future<void> _tap(WidgetTester tester, Finder target) async {
  expect(target.hitTestable(), findsOneWidget);
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<OxPersistenceService> _mount(
  WidgetTester tester, {
  List<String>? clipboard,
}) async {
  final directory = Directory.systemTemp.createTempSync('ox-terminal-screen-');
  addTearDown(() => directory.deleteSync(recursive: true));
  final storage = OxPersistenceService(
    filePath: '${directory.path}/state.json',
  );
  storage.saveSync({
    'onboardingCompleted': true,
    'defaultStartupRoot': 'terminal',
  });
  tester.view.physicalSize = const Size(840, 680);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final messenger = tester.binding.defaultBinaryMessenger;
  const terminal = MethodChannel('orionekox/terminal');
  const events = MethodChannel('orionekox/terminal_events');
  messenger.setMockMethodCallHandler(events, (_) async => null);
  messenger.setMockMethodCallHandler(
    terminal,
    (call) async => switch (call.method) {
      'runningSessions' => [
        {
          'sessionId': _sessionId,
          'pid': 701,
          'name': _sessionName,
          'shell': '/bin/sh',
          'cwd': directory.path,
          'selected': true,
          'agent': null,
        },
      ],
      'getFrame' => _frame(),
      _ => null,
    },
  );
  messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
    if (call.method == 'Clipboard.setData') {
      final data = call.arguments as Map;
      clipboard?.add(data['text'] as String);
    }
    return null;
  });
  addTearDown(() {
    messenger.setMockMethodCallHandler(terminal, null);
    messenger.setMockMethodCallHandler(events, null);
    messenger.setMockMethodCallHandler(SystemChannels.platform, null);
  });
  await tester.pumpWidget(OxApp(persistence: storage));
  await tester.pumpAndSettle();
  final canvas = tester.widget<OxTerminalCanvas>(find.byType(OxTerminalCanvas));
  expect(canvas.controller.activeSession?.frame, isNotNull);
  return storage;
}
