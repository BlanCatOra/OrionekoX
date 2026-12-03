import 'dart:io';

import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/app/ox_router.dart';
import 'package:orionekox/core/services/harness/harness_types.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/widgets/ox_button.dart';
import 'package:orionekox/core/widgets/ox_list_tile.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_segmented_control.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';
import 'package:orionekox/features/settings/harness_connection_page.dart';
import 'package:orionekox/main.dart';

final _chat = find.byType(ChatWorkbenchPage);
final _composer = find.byKey(const ValueKey('chat_composer'));
final _configureModel = _quickAction('配置模型');
final _pairDevice = _quickAction('设备配对');
final _connectionChooser = find.text('选择连接方式');

Finder _quickAction(String label) =>
    find.descendant(of: _chat, matching: find.widgetWithText(OxButton, label));

Finder _connectionOption(String title) =>
    find.widgetWithText(OxListTile, title);

Future<void> _showConnectionChooser(WidgetTester tester) async {
  await tester.tap(_configureModel);
  await tester.pumpAndSettle();
  expect(_connectionChooser.hitTestable(), findsOneWidget);
}

Future<void> _chooseWithKeyboard(WidgetTester tester, String title) async {
  final option = _connectionOption(title);
  final label = find.descendant(of: option, matching: find.text(title));
  expect(option.hitTestable(), findsOneWidget);
  expect(tester.getSize(option).height, greaterThanOrEqualTo(44));
  expect(
    tester.renderObject<RenderParagraph>(label).didExceedMaxLines,
    isFalse,
  );
  final focus = Focus.of(tester.element(label), createDependency: false);
  for (var i = 0; i < 5 && !focus.hasPrimaryFocus; i++) {
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
  }
  expect(focus.hasPrimaryFocus, isTrue);
  await tester.sendKeyEvent(LogicalKeyboardKey.enter);
  await tester.pumpAndSettle();
}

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

    await _showConnectionChooser(tester);
    expect(router.activeSubEntry, isNull);
    await tester.tap(_connectionOption('Provider'));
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

    final providers = tester.widget<ChatWorkbenchPage>(_chat).providers;
    providers.upsertProvider(
      const OxProviderConfig(
        id: 'project-provider',
        name: '项目接口',
        endpoint: 'http://127.0.0.1:18763/v1',
        models: ['project-model'],
        selectedModel: 'project-model',
        authType: 'none',
      ),
    );
    providers.setActiveProvider('project-provider');
    await tester.pumpAndSettle();
    expect(chat.activeEffectiveModel, 'project-model');
    expect(_configureModel, findsNothing);
    expect(_pairDevice.hitTestable(), findsOneWidget);
    expect(_connectionChooser, findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

  testWidgets('小窗大字下可键盘选择 Provider 或当前助手的本机 CLI', (tester) async {
    final router = await _mountEmptyChat(
      tester,
      const Size(480, 480),
      textScale: 1.8,
    );
    final page = tester.widget<ChatWorkbenchPage>(_chat);
    final chat = page.runtime!;
    const agent = OxAgentSummary(id: 'engineering', name: '工程助手');
    page.providers.upsertAgent(agent);
    final session = chat.createSession('工程对话', agentId: agent.id);
    await tester.pumpAndSettle();
    expect(chat.messages, isEmpty);

    await _showConnectionChooser(tester);
    expect(router.activeSubEntry, isNull);
    await _chooseWithKeyboard(tester, 'Provider');
    expect(router.activeSubEntry?.subRoute, OxSubRouteId.providers);
    expect(_connectionChooser, findsNothing);
    expect(router.pop(), isTrue);
    await tester.pumpAndSettle();
    expect(chat.activeSessionId, session.id);

    await _showConnectionChooser(tester);
    await _chooseWithKeyboard(tester, '本机 CLI');
    final harness = find.byType(HarnessConnectionPage);
    expect(tester.widget<HarnessConnectionPage>(harness).agentId, agent.id);
    expect(find.text('Harness 连接').hitTestable(), findsOneWidget);
    final source = find.byWidgetPredicate(
      (widget) =>
          widget is OxSegmentedControl<String> &&
          widget.items.any((item) => item.value == oxDesktopHarnessEndpoint),
    );
    expect(
      tester.widget<OxSegmentedControl<String>>(source).selectedValue,
      oxDesktopHarnessEndpoint,
    );
    expect(router.activeSubEntry, isNull);
    expect(_connectionChooser, findsNothing);

    await tester.tap(find.byType(OxTopBarBackAction));
    await tester.pumpAndSettle();
    expect(harness, findsNothing);
    expect(_connectionChooser, findsNothing);
    expect(_configureModel.hitTestable(), findsOneWidget);
    expect(chat.activeSessionId, session.id);
    expect(
      OxAppProviders.sameHarnessSettings(page.providers.currentAgent, agent),
      isTrue,
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

  testWidgets('手机大字号与键盘下的快捷操作换行并避开输入框', (tester) async {
    const viewport = Size(320, 760);
    final router = await _mountEmptyChat(tester, viewport, textScale: 1.8);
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

    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    await tester.ensureVisible(_configureModel);
    await tester.tap(_configureModel);
    await tester.pumpAndSettle();
    expect(router.activeSubEntry?.subRoute, OxSubRouteId.providers);
    expect(_connectionChooser, findsNothing);
    expect(router.pop(), isTrue);
    await tester.pumpAndSettle();
    expect(_configureModel.hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));
}
