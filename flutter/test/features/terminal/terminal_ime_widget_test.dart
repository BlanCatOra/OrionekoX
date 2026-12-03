import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/semantics.dart' show SemanticsBinding;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/ox_terminal_service.dart';
import 'package:orionekox/core/services/terminal_features/ox_terminal_history_store.dart';
import 'package:orionekox/core/design_tokens/ox_palette.dart';
import 'package:orionekox/core/widgets/ox_v4_effects.dart';
import 'package:orionekox/features/terminal/ox_terminal_canvas.dart';
import 'package:orionekox/features/terminal/ox_terminal_controller.dart';
import 'package:orionekox/features/terminal/terminal_session_page.dart';

class _WidgetFakeTerminalBridge implements OxTerminalBridge {
  final StreamController<OxTerminalEvent> _events =
      StreamController<OxTerminalEvent>.broadcast();
  final List<Map<String, String>> writes = <Map<String, String>>[];
  final pastes = <String>[];
  final pasteSessions = <String>[];
  final closedSessions = <String>[];
  Completer<void>? spawnReply;
  int _seq = 0;
  int historyLines = 0;
  final frameReads = <int>[];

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
    if (spawnReply case final pending?) await pending.future;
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
  Future<void> pasteText(String sessionId, String text) async {
    pastes.add(text);
    pasteSessions.add(sessionId);
  }

  @override
  Future<void> resize(
    String sessionId, {
    required int rows,
    required int columns,
  }) async {}

  @override
  Future<OxTerminalFrame?> getFrame(String sessionId, {int scroll = 0}) async {
    frameReads.add(scroll);
    return OxTerminalFrame(
        rows: 24,
        columns: 80,
        cursorRow: 0,
        cursorColumn: 0,
        cursorVisible: true,
        history: historyLines,
        scrollTotal: historyLines,
        alternate: false,
        cells: Int32List(8),
      );
  }

  @override
  Future<bool> stopSession(String sessionId) async => true;

  @override
  Future<bool> closeSession(String sessionId) async {
    closedSessions.add(sessionId);
    return true;
  }

  @override
  Future<String?> getCwd(String sessionId) async => '/tmp';

  @override
  Future<bool> isAlive(String sessionId) async => true;

  Future<void> dispose() => _events.close();
}

class _CtrlCTestBridge extends _WidgetFakeTerminalBridge {
  _CtrlCTestBridge(this.recordedKeys);
  final List<Map<String, Object?>> recordedKeys;
  Completer<void>? keyReply;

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
    if (keyReply case final pending?) await pending.future;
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

class _DescriptionTrackedFrame extends OxTerminalFrame {
  _DescriptionTrackedFrame(String text, {int attributes = 0})
    : super(
        rows: 24,
        columns: 80,
        cursorRow: 0,
        cursorColumn: text.length,
        cursorVisible: false,
        history: 0,
        scrollTotal: 0,
        alternate: false,
        cells: _frameCells(text, attributes),
      );

  int descriptionReads = 0;

  static Int32List _frameCells(String text, int attributes) {
    final cells = Int32List(8 + 24 * 80 * 10);
    for (final (column, glyph) in text.runes.indexed) {
      final cell = 8 + 10 * column;
      cells[cell] = glyph;
      cells[cell + 8] = attributes;
      cells[cell + 9] = 1;
    }
    return cells;
  }

  @override
  String extractPlainText() {
    descriptionReads++;
    return super.extractPlainText();
  }
}

class _ViewportTerminalBridge extends _WidgetFakeTerminalBridge {
  int rows = 24;
  int columns = 80;
  Int32List cells = Int32List(8);
  bool cursorVisible = true;
  Completer<void>? resizeReply;
  final resizeRequests = <({int rows, int columns})>[];

  @override
  Future<void> resize(
    String sessionId, {
    required int rows,
    required int columns,
  }) async {
    resizeRequests.add((rows: rows, columns: columns));
    if (resizeReply case final pending?) await pending.future;
    this.rows = rows;
    this.columns = columns;
  }

  @override
  Future<OxTerminalFrame?> getFrame(String sessionId, {int scroll = 0}) async {
    frameReads.add(scroll);
    return OxTerminalFrame(
      rows: rows,
      columns: columns,
      cursorRow: rows - 1,
      cursorColumn: columns - 1,
      cursorVisible: cursorVisible,
      history: historyLines,
      scrollTotal: historyLines,
      alternate: false,
      cells: cells,
    );
  }
}

Future<OxTerminalController> _mountTerminal(
  WidgetTester tester,
  _WidgetFakeTerminalBridge bridge, {
  FocusNode? toolbarFocus,
  ValueChanged<OxTerminalHistoryEntry>? onSessionEnded,
}) async {
  final controller = OxTerminalController(
    bridge: bridge,
    onSessionEnded: onSessionEnded,
  );
  final theme = OxThemeController();
  addTearDown(bridge.dispose);
  addTearDown(controller.dispose);
  addTearDown(theme.dispose);
  await controller.createNewSession();
  final terminal = TerminalSessionPage(controller: controller, v4ShellMode: true);
  await tester.pumpWidget(
    OxThemeHost(
      controller: theme,
      child: MaterialApp(
        home: toolbarFocus == null
            ? terminal
            : Column(
                children: [
                  TextButton(
                    focusNode: toolbarFocus,
                    onPressed: () {},
                    child: const Text('顶栏操作'),
                  ),
                  Expanded(child: terminal),
                ],
              ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return controller;
}

Finder _terminalPaint() => find.descendant(
  of: find.byType(OxTerminalCanvas),
  matching: find.byWidgetPredicate(
    (widget) => widget is CustomPaint && widget.painter != null,
  ),
);

void main() {
  testWidgets(
    '终端在语义启用时描述当前帧，关闭时仅绘制',
    (tester) async {
      final keys = <Map<String, Object?>>[];
      final bridge = _CtrlCTestBridge(keys);
      final controller = await _mountTerminal(tester, bridge);
      final session = controller.activeSession!;
      final semantics = find.byWidgetPredicate(
        (widget) => widget is Semantics && widget.properties.label == '终端屏幕',
      );

      Future<void> display(_DescriptionTrackedFrame frame) async {
        bridge._events.add(OxTerminalFrameEvent(session.id, frame));
        await tester.pump(const Duration(milliseconds: 16));
        expect(session.frame, same(frame));
        expect(
          tester.renderObject(_terminalPaint()),
          paints..paragraph(offset: Offset.zero),
        );
      }

      expect(SemanticsBinding.instance.semanticsEnabled, isFalse);
      final frames = [
        _DescriptionTrackedFrame('Indexing'),
        _DescriptionTrackedFrame('Index ready'),
        _DescriptionTrackedFrame('Build ready'),
      ];
      for (final frame in frames) {
        await display(frame);
      }
      final withoutSemantics = frames
          .map((frame) => frame.descriptionReads)
          .toList();
      final initialReads = frames.last.descriptionReads;
      final formatted = _DescriptionTrackedFrame(
        'Build ready',
        attributes: 1,
      );
      final updated = _DescriptionTrackedFrame('Build finished');

      final handle = tester.ensureSemantics();
      late final int readsOnEnable;
      try {
        await tester.pump();
        expect(SemanticsBinding.instance.semanticsEnabled, isTrue);
        expect(tester.getSemantics(semantics).value, 'Build ready');
        readsOnEnable = frames.last.descriptionReads - initialReads;

        await display(formatted);
        expect(tester.getSemantics(semantics).value, 'Build ready');
        await display(updated);
        expect(tester.getSemantics(semantics).value, 'Build finished');
        await tester.pump();
      } finally {
        handle.dispose();
      }

      expect(SemanticsBinding.instance.semanticsEnabled, isFalse);
      final resumed = _DescriptionTrackedFrame('Ready for input');
      await display(resumed);
      final readsOnDisable = resumed.descriptionReads;

      final secondHandle = tester.ensureSemantics();
      try {
        await tester.pump();
        expect(tester.getSemantics(semantics).value, 'Ready for input');
        await tester.tap(find.byType(OxTerminalCanvas));
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
        await tester.pump();
        expect(keys.single['sessionId'], session.id);
        expect(keys.single['key'], OxPtyKeyCode.arrowLeft);
      } finally {
        secondHandle.dispose();
      }
      await tester.pumpWidget(const SizedBox.shrink());
      tester.ensureSemantics().dispose();
      expect(tester.takeException(), isNull);

      expect(withoutSemantics, [0, 0, 0]);
      expect(readsOnEnable, 1);
      expect(formatted.descriptionReads, 1);
      expect(updated.descriptionReads, 1);
      expect(readsOnDisable, 0);
      expect(resumed.descriptionReads, 1);
    },
    semanticsEnabled: false,
    variant: TargetPlatformVariant.only(TargetPlatform.linux),
  );

  testWidgets('唯一桌面终端退出后可查看末帧和退出码，并用键盘关闭与新建', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(640, 480);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    final history = <OxTerminalHistoryEntry>[];
    final keys = <Map<String, Object?>>[];
    final bridge = _CtrlCTestBridge(keys);
    final controller = await _mountTerminal(
      tester,
      bridge,
      onSessionEnded: history.add,
    );
    final original = controller.activeSession!;
    final canvas = find.byType(OxTerminalCanvas);
    final editor = find.descendant(
      of: canvas,
      matching: find.byWidgetPredicate((widget) => widget is EditableText),
    );
    await tester.tap(canvas);
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pumpAndSettle();
    expect(tester.widget<EditableText>(editor).focusNode.hasPrimaryFocus, isTrue);
    expect(find.text('ESC').hitTestable(), findsOneWidget);
    expect(find.text('关闭会话'), findsNothing);
    final frame = original.frame!;

    bridge._events.add(OxTerminalExitEvent(original.id, 23));
    await tester.pumpAndSettle();
    final status = find.text('退出码 23');
    expect(find.bySemanticsLabel('终端已退出，退出码 23'), findsOneWidget);
    final close = find.text('关闭会话');
    expect(status.hitTestable(), findsOneWidget);
    expect(close.hitTestable(), findsOneWidget);
    expect(find.text('ESC'), findsNothing);
    expect(controller.activeSession, same(original));
    expect(original.frame, same(frame));
    expect(canvas, findsOneWidget);
    expect(tester.widget<EditableText>(editor).focusNode.hasFocus, isFalse);
    expect(history.single.sessionId, original.id);
    expect(history.single.exitCode, 23);
    expect(history.single.output, contains('/dev/pts/0'));

    tester.view.physicalSize = const Size(320, 480);
    tester.platformDispatcher.textScaleFactorTestValue = 1.8;
    await tester.pumpAndSettle();
    expect(status.hitTestable(), findsOneWidget);
    expect(close.hitTestable(), findsOneWidget);
    expect(tester.getRect(close).bottom, lessThanOrEqualTo(480));
    expect(tester.getRect(status).overlaps(tester.getRect(close)), isFalse);
    expect(tester.renderObject<RenderParagraph>(status).didExceedMaxLines, isFalse);

    Future<void> activate(Finder label) async {
      final focus = Focus.of(tester.element(label), createDependency: false);
      for (var i = 0; i < 5 && !focus.hasPrimaryFocus; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
      }
      expect(focus.hasPrimaryFocus, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
    }

    await activate(close);
    expect(bridge.closedSessions, [original.id]);
    expect(controller.sessions, isEmpty);
    expect(history.last.exitCode, 23);
    expect(history.last.output, contains('/dev/pts/0'));

    final pendingShell = Completer<void>();
    bridge.spawnReply = pendingShell;
    await activate(find.text('+ 创建本地 Shell 会话'));
    expect(find.text('正在启动终端').hitTestable(), findsOneWidget);
    expect(find.text('ESC'), findsNothing);
    pendingShell.complete();
    await tester.pumpAndSettle();
    final replacement = controller.activeSession!;
    expect(replacement.id, isNot(original.id));
    expect(replacement.alive, isTrue);
    expect(find.text('ESC').hitTestable(), findsOneWidget);
    expect(find.text('正在启动终端'), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    expect(keys.single['sessionId'], replacement.id);
    expect(keys.single['key'], OxPtyKeyCode.arrowLeft);

    final failedShell = Completer<void>();
    bridge.spawnReply = failedShell;
    final attempt = controller.createNewSession();
    failedShell.completeError(PlatformException(
      code: 'SPAWN_FAILED',
      message: '无法打开本机 Shell。',
    ));
    await attempt;
    await tester.pumpAndSettle();
    expect(find.text('终端启动失败。无法打开本机 Shell。').hitTestable(), findsOneWidget);
    expect(find.text('关闭会话'), findsNothing);
    expect(replacement.alive, isTrue);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

  testWidgets('终端标签可键盘选中和关闭非当前会话，画布继续接收 Tab', (
    tester,
  ) async {
    final toolbarFocus = FocusNode();
    addTearDown(toolbarFocus.dispose);
    final keys = <Map<String, Object?>>[];
    final bridge = _CtrlCTestBridge(keys);
    final controller = await _mountTerminal(
      tester,
      bridge,
      toolbarFocus: toolbarFocus,
    );
    final first = controller.activeSession!;
    final second = (await controller.createNewSession())!;
    await tester.pumpAndSettle();

    Future<void> tab() async {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
    }
    bool labelHasFocus(String label) =>
        Focus.of(tester.element(find.text(label))).hasPrimaryFocus;

    toolbarFocus.requestFocus();
    await tester.pumpAndSettle();
    await tab();
    expect(labelHasFocus(first.name), isTrue);
    expect(controller.activeSession, same(second));
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(controller.activeSession, same(first));

    toolbarFocus.requestFocus();
    await tester.pumpAndSettle();
    await tab();
    await tab();
    await tab();
    expect(labelHasFocus(second.name), isTrue);
    await tab();
    final close = find.bySemanticsLabel('关闭终端 ${second.name}');
    final closeIcon = find.descendant(of: close, matching: find.byIcon(Icons.close));
    expect(Focus.of(tester.element(closeIcon)).hasPrimaryFocus, isTrue);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tab();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    expect(labelHasFocus(second.name), isTrue);
    await tab();
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pumpAndSettle();
    expect(bridge.closedSessions, [second.id]);
    expect(controller.sessions.single, same(first));
    expect(keys, isEmpty);

    await tab();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tab();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    expect(keys.map((key) => [key['sessionId'], key['key'], key['modifiers']]), [
      [first.id, OxPtyKeyCode.tab, 0],
      [first.id, OxPtyKeyCode.tab, OxPtyKeyCode.modShift],
    ]);
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

  testWidgets('鼠标关闭非当前标签后下一次输入到达原终端', (tester) async {
    final bridge = _WidgetFakeTerminalBridge();
    final controller = await _mountTerminal(tester, bridge);
    final first = controller.activeSession!;
    final second = (await controller.createNewSession())!;
    controller.switchSession(0);
    await tester.pumpAndSettle();
    final inputEpoch = controller.inputEpoch;
    final close = find.bySemanticsLabel('关闭终端 ${second.name}');

    await tester.tap(close, kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(bridge.closedSessions, [second.id]);
    expect(controller.activeSession, same(first));
    expect(controller.inputEpoch, inputEpoch);
    final input = tester.widget<EditableText>(
      find.descendant(
        of: find.byType(OxTerminalCanvas),
        matching: find.byWidgetPredicate((widget) => widget is EditableText),
      ),
    );
    expect(input.focusNode.hasPrimaryFocus, isTrue);
    tester.testTextInput.enterText('z');
    await tester.pump();
    expect(bridge.writes, [
      {'sessionId': first.id, 'text': 'z'},
    ]);
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

  testWidgets('打开终端只接硬件按键，点画布后显示输入法', (tester) async {
    final bridge = _WidgetFakeTerminalBridge();
    addTearDown(bridge.dispose);
    final controller = OxTerminalController(bridge: bridge);
    addTearDown(controller.dispose);
    final theme = OxThemeController();
    addTearDown(theme.dispose);
    await controller.createNewSession();
    await tester.pumpWidget(OxThemeHost(
      controller: theme,
      child: MaterialApp(home: TerminalSessionPage(controller: controller)),
    ));
    await tester.pumpAndSettle();
    expect(tester.testTextInput.isVisible, isFalse);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyA, character: 'a');
    await tester.pump();
    expect(bridge.writes.map((w) => w['text']), ['a']);
    expect(tester.testTextInput.isVisible, isFalse);
    await tester.tap(find.bySemanticsLabel('终端屏幕'));
    await tester.pumpAndSettle();
    expect(tester.testTextInput.isVisible, isTrue);
    tester.testTextInput.enterText(' 你好');
    await tester.pump();
    expect(bridge.writes.map((w) => w['text']), ['a', '你好']);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('从抽屉进入终端，面板关闭后首个硬件按键进入当前会话', (tester) async {
    final overlay = ValueNotifier(true);
    final bridge = _WidgetFakeTerminalBridge();
    final controller = OxTerminalController(bridge: bridge);
    final theme = OxThemeController();
    addTearDown(overlay.dispose);
    addTearDown(bridge.dispose);
    addTearDown(controller.dispose);
    addTearDown(theme.dispose);
    await controller.createNewSession();
    await tester.pumpWidget(OxThemeHost(
      controller: theme,
      child: MaterialApp(home: ValueListenableBuilder<bool>(
        valueListenable: overlay,
        builder: (context, open, child) => ExcludeFocus(excluding: open, child: child!),
        child: TerminalSessionPage(
          controller: controller, v4ShellMode: true,
          navigationOverlayVisible: overlay,
        ),
      )),
    ));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.keyA, character: 'a');
    expect(bridge.writes, isEmpty);
    overlay.value = false;
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.keyB, character: 'b');
    await tester.pump();
    expect(bridge.writes.single['text'], 'b');
    expect(tester.testTextInput.isVisible, isFalse);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('终端正文随可见壁纸透出，高对比和关闭背景时使用实色', (tester) async {
    final bridge = _WidgetFakeTerminalBridge();
    final controller = OxTerminalController(bridge: bridge);
    final theme = OxThemeController();
    addTearDown(bridge.dispose);
    addTearDown(controller.dispose);
    addTearDown(theme.dispose);
    await controller.createNewSession();
    Future<void> verify(bool active, bool contrast, bool visible) async {
      await tester.pumpWidget(OxThemeHost(
        controller: theme,
        child: MaterialApp(home: MediaQuery(
          data: MediaQueryData(highContrast: contrast),
          child: OxGlobalWallpaperScope(
            active: active,
            child: TerminalSessionPage(controller: controller, v4ShellMode: true),
          ),
        )),
      ));
      await tester.pumpAndSettle();
      final canvas = tester.widget<OxTerminalCanvas>(find.byType(OxTerminalCanvas));
      expect(canvas.wallpaperBehind, visible);
      final colors = tester.widgetList<ColoredBox>(
        find.descendant(of: find.byType(TerminalSessionPage), matching: find.byType(ColoredBox)),
      ).map((box) => box.color);
      expect(colors, contains(visible ? OxPalette.ptyCanvas.withValues(alpha: 0.70) : OxPalette.ptyCanvas));
    }
    await verify(true, false, true);
    await verify(true, true, false);
    await verify(false, false, false);
  });

  testWidgets('Ubuntu 终端在浅色外壳中保持深色画布', (tester) async {
    final bridge = _WidgetFakeTerminalBridge();
    final controller = OxTerminalController(bridge: bridge);
    final theme = OxThemeController();
    addTearDown(bridge.dispose);
    addTearDown(controller.dispose);
    addTearDown(theme.dispose);
    await controller.createNewSession();
    await tester.pumpWidget(OxThemeHost(
      controller: theme,
      child: MaterialApp(
        home: TerminalSessionPage(controller: controller, ubuntu: true),
      ),
    ));
    await tester.pumpAndSettle();

    final viewport = find.descendant(
      of: find.byType(OxTerminalCanvas),
      matching: find.byType(DecoratedBox),
    );
    expect(
      tester
          .widgetList<DecoratedBox>(viewport)
          .map((box) => box.decoration)
          .whereType<BoxDecoration>()
          .map((decoration) => decoration.color),
      contains(OxPalette.ptyCanvas),
    );
  });

  testWidgets('终端快捷键单次播报名称，辅助操作可启用修饰键和展开按键栏', (tester) async {
    final bridge = _WidgetFakeTerminalBridge();
    final controller = OxTerminalController(bridge: bridge);
    final theme = OxThemeController();
    addTearDown(bridge.dispose);
    addTearDown(controller.dispose);
    addTearDown(theme.dispose);
    await controller.createNewSession();
    await tester.pumpWidget(OxThemeHost(
      controller: theme,
      child: MaterialApp(home: TerminalSessionPage(controller: controller, v4ShellMode: true)),
    ));
    await tester.pumpAndSettle();
    final ctrl = find.semantics.byLabel('Ctrl');
    expect(ctrl, findsOne);
    expect(ctrl.evaluate().single.getSemanticsData().tooltip, isEmpty);
    tester.semantics.tap(ctrl);
    await tester.pump();
    expect(controller.ctrlState, OxModifierState.oneshot);
    expect(ctrl.evaluate().single.getSemanticsData().value, '仅下一次');
    tester.semantics.tap(find.semantics.byLabel('展开扩展快捷键'));
    await tester.pumpAndSettle();
    expect(find.semantics.byLabel('收起扩展快捷键'), findsOne);
  });

  testWidgets('单次 Ctrl 只修饰下一次输入，切换终端后按键独立', (tester) async {
    final keys = <Map<String, Object?>>[];
    final bridge = _CtrlCTestBridge(keys);
    final controller = OxTerminalController(bridge: bridge);
    final theme = OxThemeController();
    addTearDown(bridge.dispose);
    addTearDown(controller.dispose);
    addTearDown(theme.dispose);
    final first = (await controller.createNewSession(name: '书目'))!;
    final second = (await controller.createNewSession(name: '笔记'))!;
    await tester.pumpWidget(
      OxThemeHost(
        controller: theme,
        child: MaterialApp(
          home: TerminalSessionPage(controller: controller, v4ShellMode: true),
        ),
      ),
    );
    await tester.pumpAndSettle();
    Future<void> tapControl() async {
      await tester.tap(find.text('Ctrl'));
      await tester.pump();
    }

    Future<void> openIme() async {
      await tester.tap(find.bySemanticsLabel('终端屏幕'));
      await tester.pumpAndSettle();
    }

    void append(String text) {
      final input = tester.testTextInput;
      final value = "${input.editingState!['text']}$text";
      input.updateEditingValue(
        TextEditingValue(
          text: value,
          selection: TextSelection.collapsed(offset: value.length),
        ),
      );
    }

    await openIme();
    await tapControl();
    final pending = bridge.keyReply = Completer<void>();
    append('c');
    await tester.pump();
    append('x');
    await tester.pump();
    expect(keys.map((k) => (k['sessionId'], k['key'], k['modifiers'])), [
      (second.id, 99, OxPtyKeyCode.modCtrl),
    ]);
    expect(bridge.writes.map((w) => w['text']), ['x']);

    await tapControl();
    pending.complete();
    await tester.pump();
    expect(controller.ctrlState, OxModifierState.oneshot);
    await tester.tap(find.text('书目'));
    await tester.pumpAndSettle();
    expect(controller.activeSession!.id, first.id);
    expect(controller.ctrlState, OxModifierState.off);
    await openIme();
    await tapControl();
    append('正文');
    await tester.pump();
    append('d');
    await tester.pump();
    expect(
      bridge.writes
          .where((w) => w['sessionId'] == first.id)
          .map((w) => w['text']),
      ['正文', 'd'],
    );
    expect(keys.length, 1);
    expect(tester.takeException(), isNull);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('Android 连续提交、候选词和退格使用本次编辑的范围', (tester) async {
    final keys = <Map<String, Object?>>[];
    final bridge = _CtrlCTestBridge(keys);
    final controller = OxTerminalController(bridge: bridge);
    final theme = OxThemeController();
    addTearDown(bridge.dispose);
    addTearDown(controller.dispose);
    addTearDown(theme.dispose);
    await controller.createNewSession();
    await tester.pumpWidget(
      OxThemeHost(
        controller: theme,
        child: MaterialApp(home: TerminalSessionPage(controller: controller)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('终端屏幕'));
    await tester.pumpAndSettle();
    final input = tester.testTextInput;
    String placeholder() => input.editingState!['text'] as String;
    void edit(String text, {int? composingAt}) {
      input.updateEditingValue(
        TextEditingValue(
          text: text,
          selection: TextSelection.collapsed(offset: text.length),
          composing: composingAt == null
              ? TextRange.empty
              : TextRange(start: composingAt, end: text.length),
        ),
      );
    }

    var base = placeholder();
    edit('${base}A');
    edit('${base}AA');
    edit('${base}AAB');
    base = placeholder();
    edit('${base}shu', composingAt: 1);
    edit('$base书');
    edit('$base书shu', composingAt: 2);
    edit('$base书书');
    edit('$base书书mu', composingAt: 3);
    edit('$base书书');
    base = placeholder();
    edit('$base🌙');
    edit(base);
    base = placeholder();
    edit('${base}e');
    edit('${base}e\u0301');
    await tester.pump();
    expect(bridge.writes.map((w) => w['text']), [
      'A',
      'A',
      'B',
      '书',
      '书',
      '🌙',
      'e',
      '\u0301',
    ]);
    expect(keys.map((k) => k['key']), [OxPtyKeyCode.backspace]);
    expect(placeholder().trim(), isEmpty);
    edit('');
    base = placeholder();
    edit('${base}command', composingAt: 1);
    edit('${base}command\n');
    base = placeholder();
    edit('$base一\n二');
    await input.receiveAction(TextInputAction.newline);
    await tester.pump();
    expect(bridge.writes.last['text'], 'command');
    expect(bridge.pastes, ['一\n二']);
    expect(keys.map((k) => k['key']), [
      OxPtyKeyCode.backspace,
      OxPtyKeyCode.backspace,
      OxPtyKeyCode.enter,
      OxPtyKeyCode.enter,
    ]);
    expect(input.isVisible, true);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('进入输入时从历史回到当前帧，光标隐藏时仍预览组合', (tester) async {
    final bridge = _ViewportTerminalBridge()
      ..historyLines = 30
      ..cursorVisible = false;
    final controller = await _mountTerminal(tester, bridge);
    await controller.scrollByLines(6);
    await tester.pump();
    expect(bridge.frameReads.last, 6);

    final screen = find.bySemanticsLabel('终端屏幕');
    await tester.tap(screen);
    await tester.pumpAndSettle();
    final input = tester.testTextInput;
    expect(input.isVisible, isTrue);
    expect(bridge.frameReads.last, 0);
    final base = input.editingState!['text'] as String;

    await controller.scrollByLines(4);
    await tester.pump();
    expect(bridge.frameReads.last, 4);
    input.updateEditingValue(
      TextEditingValue(
        text: '${base}shu',
        selection: const TextSelection.collapsed(offset: 4),
        composing: const TextRange(start: 1, end: 4),
      ),
    );
    await tester.pumpAndSettle();
    expect(bridge.frameReads.last, 0);
    expect(bridge.writes, isEmpty);
    final paint = _terminalPaint();
    final frameSize = tester.getSize(paint);
    expect(
      tester.renderObject(paint),
      paints..paragraph(
        offset: predicate<Offset>(
          (position) => position.dx < frameSize.width - 20 && position.dy > 0,
        ),
      ),
    );

    input.updateEditingValue(
      TextEditingValue(
        text: '$base书',
        selection: const TextSelection.collapsed(offset: 2),
      ),
    );
    await tester.pump();
    expect(bridge.writes.map((call) => call['text']), ['书']);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('终端输入失焦丢弃未确认组合，显式回车仍发送组合和回车', (tester) async {
    final keys = <Map<String, Object?>>[];
    final bridge = _CtrlCTestBridge(keys);
    await _mountTerminal(tester, bridge);
    final terminal = find.byType(OxTerminalCanvas);
    await tester.tap(terminal);
    await tester.pumpAndSettle();
    final input = tester.testTextInput;
    void compose(String value) {
      final base = input.editingState!['text'] as String;
      input.updateEditingValue(
        TextEditingValue(
          text: '$base$value',
          selection: TextSelection.collapsed(offset: base.length + value.length),
          composing: TextRange(start: base.length, end: base.length + value.length),
        ),
      );
    }

    compose('shu');
    await tester.pump();
    final context = tester.element(terminal);
    unawaited(showDialog<void>(
      context: context,
      builder: (_) => const AlertDialog(content: TextField(autofocus: true)),
    ));
    await tester.pumpAndSettle();
    expect(bridge.writes, isEmpty);
    expect(keys, isEmpty);

    Navigator.of(context).pop();
    await tester.pumpAndSettle();
    await tester.tap(terminal);
    await tester.pumpAndSettle();
    expect((input.editingState!['text'] as String).trim(), isEmpty);
    compose('book');
    await input.receiveAction(TextInputAction.newline);
    await tester.pump();
    expect(bridge.writes.map((call) => call['text']), ['book']);
    expect(keys.map((call) => call['key']), [OxPtyKeyCode.enter]);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('键盘缩放时通过同一可见位置绘制光标并报告 IME 锚点', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 640);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetViewInsets);
    final bridge = _ViewportTerminalBridge();
    final controller = await _mountTerminal(tester, bridge);
    controller.setCursorStyle(OxTerminalCursorStyle.bar);
    final frameBeforeResize = controller.activeSession!.frame;
    await tester.tap(find.byType(OxTerminalCanvas));
    await tester.pumpAndSettle();
    final editable = find.bySubtype<EditableText>();
    final paint = _terminalPaint();
    final before = tester.getTopLeft(editable);
    final input = tester.testTextInput;
    expect(input.isVisible, isTrue);
    input.log.clear();

    final delayed = Completer<void>();
    bridge.resizeReply = delayed;
    final requestsBeforeIme = bridge.resizeRequests.length;
    tester.view.viewInsets = const FakeViewPadding(bottom: 96);
    await tester.pump(const Duration(milliseconds: 16));
    tester.view.viewInsets = const FakeViewPadding(bottom: 180);
    await tester.pump(const Duration(milliseconds: 16));
    tester.view.viewInsets = const FakeViewPadding(bottom: 240);
    await tester.pump(const Duration(milliseconds: 16));
    expect(bridge.resizeRequests.length, requestsBeforeIme);
    await tester.pump(const Duration(milliseconds: 80));
    expect(bridge.resizeRequests.length, requestsBeforeIme + 1);
    expect(bridge.resizeRequests.last.rows, lessThan(frameBeforeResize!.rows));
    expect(controller.activeSession!.frame, same(frameBeforeResize));
    expect(before.dy, greaterThan(tester.getBottomLeft(paint).dy));

    final anchor = tester.getTopLeft(editable);
    final lineHeight = tester.getSize(editable).height;
    expect(anchor.dy + lineHeight, lessThanOrEqualTo(tester.getBottomLeft(paint).dy));
    final localAnchor = anchor - tester.getTopLeft(paint);
    expect(
      tester.renderObject(paint),
      paints..rect(rect: localAnchor & Size(2, lineHeight)),
    );
    final transform = input.log.lastWhere(
      (call) => call.method == 'TextInput.setEditableSizeAndTransform',
    ).arguments['transform'] as List<dynamic>;
    expect(Offset(transform[12] as double, transform[13] as double), anchor);

    delayed.complete();
    bridge.resizeReply = null;
    await tester.pumpAndSettle();
    expect(controller.activeSession!.frame?.rows, bridge.resizeRequests.last.rows);
    tester.view.viewInsets = const FakeViewPadding();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(editable), before);
    expect(input.isVisible, isTrue);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('终端 Alt 输入使用键盘布局已解析的字符', (tester) async {
    final keys = <Map<String, Object?>>[];
    final bridge = _CtrlCTestBridge(keys);
    final controller = OxTerminalController(bridge: bridge);
    final theme = OxThemeController();
    addTearDown(bridge.dispose);
    addTearDown(controller.dispose);
    addTearDown(theme.dispose);
    await controller.createNewSession();
    await tester.pumpWidget(
      OxThemeHost(
        controller: theme,
        child: MaterialApp(
          home: TerminalSessionPage(controller: controller, v4ShellMode: true),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('终端屏幕'));
    await tester.pumpAndSettle();

    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyA, character: 'a');
    await tester.sendKeyEvent(LogicalKeyboardKey.semicolon, character: 'ö');
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyA, character: 'A');
    await tester.sendKeyEvent(LogicalKeyboardKey.digit1, character: '!');
    await tester.sendKeyDownEvent(LogicalKeyboardKey.slash, character: '?');
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.slash, character: '?');
    await tester.sendKeyUpEvent(LogicalKeyboardKey.slash);
    await tester.sendKeyEvent(LogicalKeyboardKey.semicolon, character: 'Ö');
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyC, character: 'C');
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();

    const alt = OxPtyKeyCode.modAlt;
    const shiftedAlt = alt | OxPtyKeyCode.modShift;
    final sessionId = controller.activeSession!.id;
    expect(
      keys.map((key) => [key['key'], key['modifiers'], key['unicode'], key['sessionId']]),
      [
        ['a'.runes.single, alt, true, sessionId],
        ['ö'.runes.single, alt, true, sessionId],
        for (final char in ['A', '!', '?', '?', 'Ö'])
          [char.runes.single, shiftedAlt, true, sessionId],
        [OxPtyKeyCode.arrowLeft, alt, false, sessionId],
        ['c'.runes.single, OxPtyKeyCode.modCtrl | OxPtyKeyCode.modShift, true, sessionId],
      ],
    );
    expect(bridge.writes, isEmpty);
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

  testWidgets('终端硬件编辑键保留方向、前删与修饰键', (tester) async {
    final keys = <Map<String, Object?>>[];
    final bridge = _CtrlCTestBridge(keys);
    final controller = OxTerminalController(bridge: bridge);
    final theme = OxThemeController();
    addTearDown(bridge.dispose);
    addTearDown(controller.dispose);
    addTearDown(theme.dispose);
    await controller.createNewSession();
    await tester.pumpWidget(
      OxThemeHost(
        controller: theme,
        child: MaterialApp(home: TerminalSessionPage(controller: controller)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('终端屏幕'));
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    for (final key in [
      LogicalKeyboardKey.home,
      LogicalKeyboardKey.end,
      LogicalKeyboardKey.delete,
      LogicalKeyboardKey.insert,
      LogicalKeyboardKey.pageUp,
      LogicalKeyboardKey.pageDown,
    ]) {
      await tester.sendKeyEvent(key);
    }
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    expect(keys.map((k) => k['key']), [
      OxPtyKeyCode.home,
      OxPtyKeyCode.end,
      OxPtyKeyCode.forwardDelete,
      OxPtyKeyCode.insert,
      OxPtyKeyCode.pageUp,
      OxPtyKeyCode.pageDown,
    ]);
    expect(
      keys.every(
        (k) =>
            k['modifiers'] == OxPtyKeyCode.modShift &&
            k['sessionId'] == controller.activeSession!.id,
      ),
      isTrue,
    );
    expect(bridge.writes, isEmpty);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('逐键与候选输入各自绑定会话，切换时丢弃旧的未确认组合', (tester) async {
    final bridge = _WidgetFakeTerminalBridge();
    final controller = OxTerminalController(bridge: bridge);
    final theme = OxThemeController();
    addTearDown(bridge.dispose);
    addTearDown(controller.dispose);
    addTearDown(theme.dispose);
    await controller.createNewSession();
    await tester.pumpWidget(
      OxThemeHost(
        controller: theme,
        child: MaterialApp(home: TerminalSessionPage(controller: controller)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('终端屏幕'));
    await tester.pumpAndSettle();
    final input = tester.testTextInput;
    expect(input.setClientArgs!['enableSuggestions'], true);
    expect(input.setClientArgs!['enableIMEPersonalizedLearning'], false);
    input.updateEditingValue(
      const TextEditingValue(
        text: ' ni',
        selection: TextSelection.collapsed(offset: 3),
        composing: TextRange(start: 1, end: 3),
      ),
    );
    final old = tester
        .widget<EditableText>(find.bySubtype<EditableText>())
        .controller;
    await tester.ensureVisible(find.text('切换到逐键输入'));
    await tester.tap(find.text('切换到逐键输入'));
    await tester.pumpAndSettle();
    expect(input.isVisible, true);
    expect(input.setClientArgs!['enableSuggestions'], false);
    old.value = const TextEditingValue(
      text: ' 你',
      selection: TextSelection.collapsed(offset: 2),
    );
    input.enterText(' q');
    await tester.pump();
    expect(bridge.writes.map((w) => w['text']), ['q']);
    await controller.createNewSession();
    await tester.pumpAndSettle();
    expect(input.isVisible, false);
    await tester.tap(find.bySemanticsLabel('终端屏幕'));
    await tester.pumpAndSettle();
    expect(input.setClientArgs!['enableSuggestions'], true);
    await tester.tap(find.text('tty1'));
    await tester.pumpAndSettle();
    expect(find.text('切换到候选词输入'), findsOneWidget);
    expect(bridge.writes.length, 1);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  Future<void> linuxPaste(WidgetTester tester, {bool insert = false, bool repeat = false}) async {
    if (!insert) await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    final key = insert ? LogicalKeyboardKey.insert : LogicalKeyboardKey.keyV;
    await tester.sendKeyDownEvent(key);
    if (repeat) await tester.sendKeyRepeatEvent(key);
    await tester.sendKeyUpEvent(key);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    if (!insert) await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
  }

  testWidgets('Linux 两种粘贴键单次发送完整原文，Ctrl+C/V 与方向键重复仍送入 PTY', (tester) async {
    final keys = <Map<String, Object?>>[];
    final bridge = _CtrlCTestBridge(keys);
    final controller = OxTerminalController(bridge: bridge);
    final theme = OxThemeController();
    addTearDown(bridge.dispose);
    addTearDown(controller.dispose);
    addTearDown(theme.dispose);
    const text = '  原文\r\nsecond 🧭\n';
    var reads = 0;
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method != 'Clipboard.getData') return null;
      expect(call.arguments, Clipboard.kTextPlain);
      reads++;
      return {'text': text};
    });
    addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await controller.createNewSession();
    await tester.pumpWidget(OxThemeHost(controller: theme,
      child: MaterialApp(home: TerminalSessionPage(controller: controller))));
    await tester.pumpAndSettle();
    await linuxPaste(tester, repeat: true);
    await linuxPaste(tester, insert: true, repeat: true);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowLeft);
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.arrowLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    expect(reads, 2);
    expect(bridge.pastes, [text, text]);
    final id = controller.activeSession!.id;
    expect(bridge.pasteSessions, [id, id]);
    expect(bridge.writes, isEmpty);
    expect(keys.map((k) => [k['key'], k['modifiers'], k['unicode'], k['sessionId']]), [
      ['c'.codeUnitAt(0), OxPtyKeyCode.modCtrl, true, id],
      ['v'.codeUnitAt(0), OxPtyKeyCode.modCtrl, true, id],
      [OxPtyKeyCode.arrowLeft, 0, false, id],
      [OxPtyKeyCode.arrowLeft, 0, false, id],
    ]);

    final input = tester.widget<EditableText>(
      find.byWidgetPredicate((widget) => widget is EditableText),
    );
    input.focusNode.unfocus();
    await tester.pump();
    expect(input.focusNode.hasFocus, isFalse);
    final pasteButton = find.text('粘贴');
    await tester.ensureVisible(pasteButton);
    await tester.tap(pasteButton);
    await tester.pumpAndSettle();
    expect(bridge.pastes, [text, text, text]);
    expect(input.focusNode.hasPrimaryFocus, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(keys.last['key'], OxPtyKeyCode.enter);
    expect(keys.last['sessionId'], id);
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

  testWidgets('Linux 剪贴板返回前切会话、移开画布焦点或关页均撤销粘贴', (tester) async {
    final bridge = _WidgetFakeTerminalBridge();
    final controller = OxTerminalController(bridge: bridge);
    final theme = OxThemeController();
    addTearDown(bridge.dispose);
    addTearDown(controller.dispose);
    addTearDown(theme.dispose);
    final reads = <Completer<Map<String, Object?>>>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method != 'Clipboard.getData') return null;
      final pending = Completer<Map<String, Object?>>();
      reads.add(pending);
      return pending.future;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await controller.createNewSession();
    await controller.createNewSession();
    controller.switchSession(0);
    final inlineText = TextEditingController(), dialogText = TextEditingController();
    addTearDown(inlineText.dispose);
    addTearDown(dialogText.dispose);
    await tester.pumpWidget(OxThemeHost(
      controller: theme,
      child: MaterialApp(home: Scaffold(body: Column(children: [
        TextField(key: const ValueKey('inline'), controller: inlineText),
        Expanded(child: TerminalSessionPage(controller: controller)),
      ]))),
    ));
    await tester.pumpAndSettle();
    await linuxPaste(tester);
    expect(reads, hasLength(1));
    controller.switchSession(1);
    controller.switchSession(0);
    await tester.pumpAndSettle();
    reads[0].complete({'text': '旧会话'});
    await tester.pump();

    await linuxPaste(tester);
    expect(reads, hasLength(2));
    final canvasContext = tester.element(find.byType(OxTerminalCanvas));
    final nav = Navigator.of(canvasContext);
    unawaited(showDialog<void>(context: canvasContext, builder: (_) =>
      AlertDialog(content: TextField(autofocus: true, controller: dialogText))));
    await tester.pumpAndSettle();
    await linuxPaste(tester, insert: true);
    expect(reads, hasLength(3));
    reads[2].complete({'text': '填写弹窗'});
    await tester.pump();
    expect(dialogText.text, '填写弹窗');
    nav.pop();
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('终端屏幕'));
    await tester.pumpAndSettle();
    reads[1].complete({'text': '旧焦点'});
    await tester.pump();

    await linuxPaste(tester);
    expect(reads, hasLength(4));
    await tester.tap(find.byKey(const ValueKey('inline')));
    await tester.pump();
    await linuxPaste(tester, insert: true);
    expect(reads, hasLength(5));
    reads[4].complete({'text': '填写当前页面'});
    await tester.pump();
    expect(inlineText.text, '填写当前页面');
    await tester.tap(find.bySemanticsLabel('终端屏幕'));
    await tester.pump();
    reads[3].complete({'text': '旧输入目标'});
    await tester.pump();
    await linuxPaste(tester);
    expect(reads, hasLength(6));
    await tester.pumpWidget(const SizedBox.shrink());
    reads[5].complete({'text': '旧页面'});
    await tester.pump();
    expect(bridge.pastes, isEmpty);
    expect(bridge.writes, isEmpty);
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

  testWidgets('读取剪贴板期间切换往返会话，旧粘贴失效', (tester) async {
    final bridge = _WidgetFakeTerminalBridge();
    final controller = OxTerminalController(bridge: bridge);
    addTearDown(bridge.dispose);
    addTearDown(controller.dispose);
    await controller.createNewSession();
    await controller.createNewSession();
    controller.switchSession(0);
    final clipboard = Completer<Map<String, Object?>>();
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.getData') return clipboard.future;
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    final pending = controller.pasteFromClipboard();
    controller.switchSession(1);
    controller.switchSession(0);
    clipboard.complete({'text': '第一行\n第二行'});
    await pending;
    expect(bridge.pastes, isEmpty);
    await controller.pasteFromClipboard();
    expect(bridge.pastes, ['第一行\n第二行']);
  });

  testWidgets('缓慢下拉逐行查看更早的输出，反向拖动回到末尾', (tester) async {
    final bridge = _WidgetFakeTerminalBridge()..historyLines = 80;
    final controller = OxTerminalController(bridge: bridge);
    final theme = OxThemeController();
    addTearDown(bridge.dispose);
    addTearDown(controller.dispose);
    addTearDown(theme.dispose);
    await controller.createNewSession();
    await tester.pumpWidget(OxThemeHost(
      controller: theme,
      child: MaterialApp(home: TerminalSessionPage(controller: controller)),
    ));
    await tester.pumpAndSettle();
    final center = tester.getCenter(find.byType(OxTerminalCanvas));
    final drag = await tester.startGesture(center);
    await drag.moveBy(const Offset(0, 24));
    for (var i = 0; i < 48; i++) {
      await drag.moveBy(const Offset(0, 2));
      await tester.pump();
    }
    expect(controller.activeSession!.scrollOffset, greaterThan(2));
    expect(bridge.frameReads.last, controller.activeSession!.scrollOffset);
    for (var i = 0; i < 64; i++) {
      await drag.moveBy(const Offset(0, -2));
      await tester.pump();
    }
    await drag.up();
    expect(bridge.frameReads.last, 0);
    expect(tester.testTextInput.isVisible, isFalse);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('鼠标滚轮向上查看历史、向下回到当前输出', (tester) async {
    final bridge = _WidgetFakeTerminalBridge()..historyLines = 30;
    final controller = OxTerminalController(bridge: bridge);
    final theme = OxThemeController();
    addTearDown(bridge.dispose);
    addTearDown(controller.dispose);
    addTearDown(theme.dispose);
    await controller.createNewSession();
    await tester.pumpWidget(OxThemeHost(
      controller: theme,
      child: MaterialApp(home: TerminalSessionPage(controller: controller)),
    ));
    await tester.pumpAndSettle();
    final center = tester.getCenter(find.byType(OxTerminalCanvas));
    Future<void> wheel(double dy) async {
      await tester.sendEventToBinding(PointerScrollEvent(
        position: center,
        kind: PointerDeviceKind.mouse,
        scrollDelta: Offset(0, dy),
      ));
      await tester.pump();
    }
    for (var i = 0; i < 28; i++) {
      await wheel(-2);
    }
    expect(bridge.frameReads.last, greaterThan(0));
    await wheel(2000);
    expect(bridge.frameReads.last, 0);
  });

  testWidgets('扩展快捷栏在键盘上方滚动，终端和返回按钮保持可用', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 500);
    tester.view.viewInsets = const FakeViewPadding(bottom: 220);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetViewInsets);
    final bridge = _WidgetFakeTerminalBridge();
    final controller = OxTerminalController(bridge: bridge);
    final providers = OxAppProviders();
    addTearDown(bridge.dispose);
    addTearDown(controller.dispose);
    addTearDown(providers.dispose);
    providers.updateTerminalShortcuts([
      ...OxTerminalShortcutItem.defaults(),
      for (var i = 0; i < 24; i++)
        OxTerminalShortcutItem(
          id: 'extra-$i',
          label: 'F${i + 1}',
          sequence: 'x',
          primary: false,
        ),
    ]);
    await controller.createNewSession();
    var returns = 0;
    await tester.pumpWidget(
      OxThemeHost(
        controller: providers.themeController,
        child: MaterialApp(
          home: TerminalSessionPage(
            providers: providers,
            controller: controller,
            v4ShellMode: true,
            onReturnToOriginCard: () => returns++,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final canvas = find.byType(OxTerminalCanvas);
    final collapsedHeight = tester.getSize(canvas).height;
    await tester.tap(find.bySemanticsLabel('展开扩展快捷键'));
    await tester.pumpAndSettle();

    final returnButton = find.text('‹ 回到工具卡');
    final extraKeys = find.byKey(const ValueKey('terminal-expanded-keys'));
    expect(tester.getSize(canvas).height, lessThan(collapsedHeight));
    expect(tester.getSize(canvas).height, greaterThan(50));
    expect(
      tester.getBottomLeft(canvas).dy,
      lessThan(tester.getTopLeft(returnButton).dy),
    );
    expect(
      tester.getBottomLeft(returnButton).dy,
      lessThan(tester.getTopLeft(extraKeys).dy),
    );
    expect(tester.getBottomLeft(find.text('Ctrl')).dy, lessThan(280));
    await tester.scrollUntilVisible(
      find.text('F24').hitTestable(),
      90,
      scrollable: find.descendant(of: extraKeys, matching: find.byType(Scrollable)),
    );
    await tester.pumpAndSettle();
    expect(find.text('F24').hitTestable(), findsOneWidget);
    await tester.tap(returnButton);
    expect(returns, 1);
    await tester.tap(find.bySemanticsLabel('收起扩展快捷键'));
    await tester.pumpAndSettle();
    expect(tester.getSize(canvas).height, collapsedHeight);
    expect(tester.takeException(), isNull);
  });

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

    final editable = tester.widget<EditableText>(find.bySubtype<EditableText>());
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

  testWidgets('终端按随包字宽调整列数，中文占两列后继续绘制数字', (tester) async {
    await tester.runAsync(() async {
      for (final (family, path) in [
        ('JetBrains Mono', 'assets/fonts/JetBrainsMono-Variable.ttf'),
        ('Noto Serif SC', 'assets/fonts/NotoSerifSC-Variable.ttf'),
      ]) {
        await (FontLoader(family)..addFont(rootBundle.load(path))).load();
      }
    });
    final cells = Int32List(8 + 4 * 10);
    for (final (column, glyph, width) in [(0, 'A', 1), (1, '中', 2), (3, '4', 1)]) {
      final at = 8 + 10 * column;
      cells[at] = glyph.runes.single;
      cells[at + 9] = width;
    }
    final bridge = _ViewportTerminalBridge()..cells = cells;
    final controller = await _mountTerminal(tester, bridge);
    controller.setFontSize(20);
    await tester.pumpAndSettle();
    final paint = _terminalPaint();
    expect(bridge.columns, (tester.getSize(paint).width / 12).floor());
    expect(tester.renderObject(paint), paints
      ..paragraph(offset: Offset.zero)
      ..paragraph(offset: offsetMoreOrLessEquals(const Offset(12, 0), epsilon: 0.01))
      ..paragraph(offset: offsetMoreOrLessEquals(const Offset(36, 0), epsilon: 0.01)));
  });
}
