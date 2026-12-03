import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show TargetPlatform;
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_router.dart';
import 'package:orionekox/app/ox_v4_drawer.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/terminal/ox_terminal_canvas.dart';
import 'package:orionekox/main.dart';

const _terminal = MethodChannel('orionekox/terminal');
const _events = MethodChannel('orionekox/terminal_events');
const _activeId = 'pty_main_1';
const _otherId = 'pty_main_2';
const _initialName = 'tty1';
const _longName = 'tty1 · harbor build with a long terminal session name';
const _menuName = 'build';

final _brand = find.bySemanticsLabel('打开 OrionekoX 导航面板');
final _more = find.bySemanticsLabel('更多操作');
final _drawer = find.byType(OxV4DrawerPanel);
Finder _heading(String title) =>
    find.bySemanticsLabel('终端会话 $title，重命名');
Finder _headingText(String title) =>
    find.descendant(of: _heading(title), matching: find.text(title));

Future<void> _tap(WidgetTester tester, Finder target) async {
  expect(target.hitTestable(), findsOneWidget);
  await tester.tap(target);
  await tester.pumpAndSettle();
}

void _checkToolbar(WidgetTester tester, String title, {required bool compact}) {
  final heading = _heading(title);
  final wordmark = find.descendant(of: _brand, matching: find.text('OrionekoX'));
  final titleText = _headingText(title);
  for (final target in [_brand, heading, _more]) {
    expect(target.hitTestable(), findsOneWidget);
    expect(tester.getSize(target).shortestSide, greaterThanOrEqualTo(44));
  }
  final brandRect = tester.getRect(_brand);
  final headingRect = tester.getRect(heading);
  final wordmarkRect = tester.getRect(wordmark);
  expect(brandRect.right, lessThanOrEqualTo(headingRect.left));
  expect(headingRect.right, lessThanOrEqualTo(tester.getRect(_more).left));
  expect(wordmarkRect.left, greaterThanOrEqualTo(brandRect.left));
  expect(wordmarkRect.right, lessThanOrEqualTo(brandRect.right));
  expect(wordmarkRect.width, greaterThan(80));
  expect(
    tester.renderObject<RenderParagraph>(wordmark).didExceedMaxLines,
    isFalse,
  );
  expect(
    tester.renderObject<RenderParagraph>(titleText).didExceedMaxLines,
    isFalse,
  );
  expect(tester.getSize(titleText).width, greaterThan(20));
  final edit = find.descendant(
    of: heading,
    matching: find.byIcon(Icons.edit_outlined),
  );
  expect(edit, compact ? findsNothing : findsOneWidget);
  expect(tester.getSemantics(heading).label, '终端会话 $title，重命名');
}

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    final fontChanged = Completer<void>();
    void onFontChanged() {
      if (!fontChanged.isCompleted) fontChanged.complete();
    }

    binding.systemFonts.addListener(onFontChanged);
    try {
      final loader = FontLoader(paperFontFamily)
        ..addFont(rootBundle.load('assets/fonts/NotoSerifSC-Variable.ttf'));
      await loader.load();
      await fontChanged.future.timeout(const Duration(seconds: 10));
    } finally {
      binding.systemFonts.removeListener(onFontChanged);
    }
  });

  testWidgets('桌面终端窄窗大字保留名称，标题、键盘和更多继续指向原会话', (tester) async {
    final scratch = Directory.systemTemp.createTempSync('ox-terminal-title-');
    addTearDown(() => scratch.deleteSync(recursive: true));
    final storage = OxPersistenceService(filePath: '${scratch.path}/state.json');
    storage.saveSync({
      'onboardingCompleted': true,
      'defaultStartupRoot': 'terminal',
    });
    final router = OxRouter();
    addTearDown(router.dispose);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(760, 550);
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    final calls = <MethodCall>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_events, (_) async => null);
    messenger.setMockMethodCallHandler(_terminal, (call) async {
      calls.add(call);
      return switch (call.method) {
        'runningSessions' => [
          for (final (id, name, selected) in [
            (_activeId, _initialName, true),
            (_otherId, 'diagnostics', false),
          ])
            {
              'sessionId': id,
              'name': name,
              'pid': selected ? 501 : 502,
              'cwd': scratch.path,
              'shell': '/bin/sh',
              'selected': selected,
              'agent': null,
              'alive': true,
            },
        ],
        _ => null,
      };
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(_events, null);
      messenger.setMockMethodCallHandler(_terminal, null);
    });

    await tester.pumpWidget(OxApp(router: router, persistence: storage));
    await tester.pumpAndSettle();
    final route = router.activeSubEntry;
    expect(route?.subRoute, OxSubRouteId.terminal);
    final controller = tester
        .widget<OxTerminalCanvas>(find.byType(OxTerminalCanvas))
        .controller;
    final original = controller.activeSession;
    expect(original?.id, _activeId);
    _checkToolbar(tester, _initialName, compact: false);

    tester.view.physicalSize = const Size(320, 480);
    tester.platformDispatcher.textScaleFactorTestValue = 1.8;
    await tester.pumpAndSettle();
    _checkToolbar(tester, _initialName, compact: true);

    await _tap(tester, _brand);
    expect(_drawer, findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(_drawer, findsNothing);
    expect(router.activeSubEntry, same(route));

    Finder prompt(String current) {
      expect(find.text('输入终端会话名称'), findsOneWidget);
      final editor = find.byType(EditableText).hitTestable();
      expect(editor, findsOneWidget);
      expect(tester.widget<EditableText>(editor).controller.text, current);
      return editor;
    }

    await _tap(tester, _heading(_initialName));
    await tester.enterText(prompt(_initialName), _longName);
    await _tap(tester, find.text('保存'));
    expect(controller.activeSession, same(original));
    expect(original?.name, _longName);
    final longHeading = _heading(_longName);
    final longText = _headingText(_longName);
    final paragraph = tester.renderObject<RenderParagraph>(longText);
    expect(paragraph.didExceedMaxLines, isTrue);
    expect(
      paragraph.getBoxesForSelection(
        const TextSelection(baseOffset: 0, extentOffset: 4),
      ),
      isNotEmpty,
    );
    expect(tester.getSemantics(longHeading).label, '终端会话 $_longName，重命名');
    final tooltip = find.descendant(
      of: longHeading,
      matching: find.byWidgetPredicate(
        (widget) => widget is RichText &&
            widget.maxLines == null &&
            widget.text.toPlainText() == _longName,
        description: '终端标题的完整悬浮提示',
      ),
    );
    expect(tooltip, findsNothing);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    const away = Offset(80, 160);
    await mouse.addPointer(location: away);
    await mouse.moveTo(tester.getCenter(longHeading.hitTestable()));
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pumpAndSettle();
    expect(tooltip, findsOneWidget);
    expect(
      tester.renderObject<RenderParagraph>(tooltip).didExceedMaxLines,
      isFalse,
    );
    final tooltipBounds = tester.getRect(tooltip);
    expect(tooltipBounds.left, greaterThanOrEqualTo(0));
    expect(tooltipBounds.right, lessThanOrEqualTo(320));
    expect(tooltipBounds.top, greaterThanOrEqualTo(0));
    expect(tooltipBounds.bottom, lessThanOrEqualTo(480));
    await mouse.moveTo(away);
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    expect(tooltip, findsNothing);
    await mouse.removePointer();

    await _tap(tester, _brand);
    expect(_drawer, findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    final brandText = find.descendant(
      of: _brand,
      matching: find.text('OrionekoX'),
    );
    expect(
      Focus.of(tester.element(brandText), createDependency: false)
          .hasPrimaryFocus,
      isTrue,
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(_drawer, findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    expect(
      Focus.of(tester.element(longText), createDependency: false)
          .hasPrimaryFocus,
      isTrue,
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    prompt(_longName);
    await _tap(tester, find.text('取消'));
    expect(original?.name, _longName);

    await _tap(tester, _more);
    await _tap(tester, find.text('重命名终端'));
    await tester.enterText(prompt(_longName), _menuName);
    await _tap(tester, find.text('保存'));
    expect(controller.activeSession, same(original));
    expect(original?.name, _menuName);
    expect(
      controller.sessions.singleWhere((entry) => entry.id == _otherId).name,
      'diagnostics',
    );
    expect(
      calls.where((call) => call.method == 'updateSession').map((call) => call.arguments),
      [
        for (final name in [_longName, _menuName])
          {
            'owner': 'main',
            'sessionId': _activeId,
            'name': name,
            'agent': null,
            'selected': true,
          },
      ],
    );
    expect(router.activeSubEntry, same(route));
    _checkToolbar(tester, _menuName, compact: true);
    await tester.pumpWidget(const SizedBox.shrink());
    expect(tester.takeException(), isNull);
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));
}
