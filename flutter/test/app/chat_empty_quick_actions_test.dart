import 'dart:io';

import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_router.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/widgets/ox_button.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';
import 'package:orionekox/main.dart';

final _chat = find.byType(ChatWorkbenchPage);
final _composer = find.byKey(const ValueKey('chat_composer'));
final _configureModel = _quickAction('配置模型');
final _pairDevice = _quickAction('设备配对');

Finder _quickAction(String label) =>
    find.descendant(of: _chat, matching: find.widgetWithText(OxButton, label));

Future<OxRouter> _mountEmptyChat(
  WidgetTester tester,
  Size viewport, {
  double textScale = 1.0,
}) async {
  final directory = Directory.systemTemp.createTempSync('ox-quick-actions-');
  addTearDown(() => directory.deleteSync(recursive: true));
  final persistence = OxPersistenceService(
    filePath: '${directory.path}/state.json',
  );
  persistence.saveSync({'onboardingCompleted': true});
  final router = OxRouter();
  addTearDown(router.dispose);
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = viewport;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  await tester.pumpWidget(OxApp(router: router, persistence: persistence));
  await tester.pumpAndSettle();
  return router;
}

void _expectComposerAxis(WidgetTester tester, Rect actions) {
  final composer = tester.getRect(_composer);
  expect(actions.left, closeTo(composer.left, 0.5));
  expect(actions.right, closeTo(composer.right, 0.5));
  expect(actions.bottom, lessThan(composer.top));
}

void main() {
  testWidgets('桌面新对话快捷操作与输入框对齐并保留页面入口', (tester) async {
    final router = await _mountEmptyChat(tester, const Size(640, 480));
    final chat = tester.widget<ChatWorkbenchPage>(_chat).runtime!;
    final session = chat.activeSessionId;
    expect(chat.messages, isEmpty);

    for (final viewport in [const Size(640, 480), const Size(1440, 900)]) {
      tester.view.physicalSize = viewport;
      await tester.pumpAndSettle();
      expect(_configureModel.hitTestable(), findsOneWidget);
      expect(_pairDevice.hitTestable(), findsOneWidget);
      final setup = tester.getRect(_configureModel);
      final pair = tester.getRect(_pairDevice);
      expect(setup.center.dy, closeTo(pair.center.dy, 0.5));
      expect(setup.right, lessThan(pair.left));
      expect(tester.getRect(_composer).width, lessThan(viewport.width));
      _expectComposerAxis(tester, setup.expandToInclude(pair));
      expect(find.text('OrionekoX'), findsOneWidget);
    }
    expect(tester.getRect(_composer).width, lessThanOrEqualTo(920));

    await tester.tap(_configureModel);
    await tester.pumpAndSettle();
    expect(router.activeSubEntry?.subRoute, OxSubRouteId.providers);
    expect(router.pop(), isTrue);
    await tester.pumpAndSettle();
    await tester.tap(_pairDevice);
    await tester.pumpAndSettle();
    expect(router.activeSubEntry?.subRoute, OxSubRouteId.crossPlatform);
    expect(router.activeSubEntry?.params['v4'], 'devices');
    expect(router.activeSubEntry?.params['origin'], 'chat');
    expect(router.pop(), isTrue);
    await tester.pumpAndSettle();
    expect(chat.activeSessionId, session);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

  testWidgets('手机大字号与键盘下的快捷操作换行并避开输入框', (tester) async {
    const viewport = Size(320, 760);
    await _mountEmptyChat(tester, viewport, textScale: 1.8);
    final edit = find.descendant(
      of: _composer,
      matching: find.byType(EditableText),
    );
    await tester.tap(edit);
    await tester.pumpAndSettle();
    final focus = tester.widget<EditableText>(edit).focusNode;

    const keyboard = 300.0;
    tester.view.viewInsets = const FakeViewPadding(bottom: keyboard);
    await tester.pumpAndSettle();
    expect(focus.hasPrimaryFocus, isTrue);
    final setup = tester.getRect(_configureModel);
    final pair = tester.getRect(_pairDevice);
    expect(setup.bottom, lessThan(pair.top));
    _expectComposerAxis(tester, setup);
    _expectComposerAxis(tester, pair);
    expect(
      tester.getRect(_composer).bottom,
      lessThan(viewport.height - keyboard),
    );
    for (final (action, text) in [
      (_configureModel, '配置模型'),
      (_pairDevice, '设备配对'),
    ]) {
      expect(action.hitTestable(), findsOneWidget);
      final label = find.descendant(of: action, matching: find.text(text));
      expect(
        tester.renderObject<RenderParagraph>(label).didExceedMaxLines,
        isFalse,
      );
    }

    tester.view.viewInsets = const FakeViewPadding(bottom: 430);
    await tester.pumpAndSettle();
    await tester.ensureVisible(_pairDevice);
    await tester.pumpAndSettle();
    expect(_pairDevice.hitTestable(), findsOneWidget);
    _expectComposerAxis(tester, tester.getRect(_pairDevice));
    expect(focus.hasPrimaryFocus, isTrue);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));
}
