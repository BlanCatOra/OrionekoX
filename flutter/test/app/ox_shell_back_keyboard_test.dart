import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/app/ox_router.dart';
import 'package:orionekox/app/ox_shell.dart';
import 'package:orionekox/app/ox_v4_drawer.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';
import 'package:orionekox/main.dart';

final _android = TargetPlatformVariant.only(TargetPlatform.android);

void main() {
  Future<({OxRouter router, OxAppProviders providers})> mountAndroidShell(
    WidgetTester tester, {
    bool motionEnabled = false,
  }) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final dir = Directory.systemTemp.createTempSync('ox_back_kb_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final disk = OxPersistenceService(filePath: '${dir.path}/state.json');
    disk.saveSync({'onboardingCompleted': true});
    final router = OxRouter();
    final providers = OxAppProviders(persistence: disk)
      ..updateMotion(OxMotionConfig(enabled: motionEnabled));
    addTearDown(router.dispose);
    addTearDown(providers.dispose);
    await tester.pumpWidget(
      OxApp(persistence: disk, router: router, providers: providers),
    );
    await tester.pumpAndSettle();
    return (router: router, providers: providers);
  }

  List<String> mockLifecycleChannel(WidgetTester tester) {
    const channel = MethodChannel('orionekox/lifecycle');
    final calls = <String>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    return calls;
  }

  testWidgets('Android 输入法停靠与悬浮模式下返回均先收起键盘而非退出应用', (tester) async {
    final calls = mockLifecycleChannel(tester);
    await mountAndroidShell(tester);

    final composerField = find.descendant(
      of: find.byKey(const ValueKey('chat_composer')),
      matching: find.byType(EditableText),
    );
    await tester.tap(composerField);
    await tester.pumpAndSettle();
    expect(tester.widget<EditableText>(composerField).focusNode.hasFocus, isTrue);

    // 1. 停靠键盘（viewInsets.bottom > 0）
    tester.view.viewInsets = const FakeViewPadding(bottom: 280);
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(calls, contains('hideKeyboard'));
    expect(calls, isNot(contains('moveTaskToBack')));
    expect(tester.widget<EditableText>(composerField).focusNode.hasFocus, isFalse);

    // 2. 悬浮键盘（viewInsets.bottom == 0，但输入框仍持有焦点）
    calls.clear();
    tester.view.viewInsets = FakeViewPadding.zero;
    await tester.tap(composerField);
    await tester.pumpAndSettle();
    expect(tester.widget<EditableText>(composerField).focusNode.hasFocus, isTrue);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(calls, contains('hideKeyboard'));
    expect(calls, isNot(contains('moveTaskToBack')));
    expect(tester.widget<EditableText>(composerField).focusNode.hasFocus, isFalse);

    await tester.pumpWidget(const SizedBox.shrink());
  }, variant: _android);

  testWidgets('Android 启用「返回两次回到桌面」并持久化，首次提示、2秒内二次退到后台', (tester) async {
    final calls = mockLifecycleChannel(tester);
    final dir = Directory.systemTemp.createTempSync('ox_double_back_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final disk = OxPersistenceService(filePath: '${dir.path}/state.json');
    disk.saveSync({'onboardingCompleted': true});
    final providers = OxAppProviders(persistence: disk);
    final router = OxRouter();
    addTearDown(router.dispose);

    expect(providers.doubleBackToExit, isFalse);
    providers.updateDoubleBackToExit(true);
    expect(providers.doubleBackToExit, isTrue);

    final reloaded = OxAppProviders(persistence: disk)..restoreFromDisk();
    addTearDown(reloaded.dispose);
    expect(reloaded.doubleBackToExit, isTrue);
    providers.dispose();

    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      OxApp(persistence: disk, router: router, providers: reloaded),
    );
    await tester.pumpAndSettle();

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('再按一次返回桌面'), findsOneWidget);
    expect(calls, isNot(contains('moveTaskToBack')));

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(calls, contains('moveTaskToBack'));

    await tester.pumpWidget(const SizedBox.shrink());
  }, variant: _android);

  testWidgets('侧栏收起动画干脆完成且收起期间不拦截底层页面滑动', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final dir = Directory.systemTemp.createTempSync('ox_drawer_passthrough_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final disk = OxPersistenceService(filePath: '${dir.path}/state.json');
    final s = OxChatSessionMeta(
      id: 's_scroll',
      title: '滑动穿透测试',
      agentId: 'ox',
      updatedAt: '2026-12-05T10:00:00Z',
    );
    disk.saveSync({
      'onboardingCompleted': true,
      'activeChatSessionId': 's_scroll',
      'chatSessions': [s.toJson()],
      'chatMessages': {
        's_scroll': [
          for (var i = 0; i < 20; i++)
            OxChatMessage(
              id: 'msg_$i',
              isUser: i.isEven,
              text: '用于测试侧栏关闭期间滚动穿透的第 $i 条消息内容。\n附加一行确保超出屏幕高度。',
            ).toJson(),
        ],
      },
    });
    final router = OxRouter();
    final providers = OxAppProviders(persistence: disk)
      ..restoreFromDisk()
      ..updateMotion(const OxMotionConfig(enabled: true));
    addTearDown(router.dispose);
    addTearDown(providers.dispose);
    await tester.pumpWidget(
      OxApp(persistence: disk, router: router, providers: providers),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.bySemanticsLabel('打开 OrionekoX 导航面板'));
    await tester.pumpAndSettle();
    final drawer = find.byType(OxV4DrawerPanel);
    expect(drawer, findsOneWidget);

    final width = OxV4DrawerPanel.widthFor(390);
    await tester.tapAt(const Offset(380, 200));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    expect(tester.getTopLeft(drawer).dx, inExclusiveRange(-width, 0));

    // 收起动画进行中时，直接在屏幕中央竖直拖动应穿透到底层聊天页而不是被侧栏吞掉。
    final list = find
        .descendant(
          of: find.byType(ChatWorkbenchPage),
          matching: find.byType(Scrollable),
        )
        .first;
    final posBefore = tester.state<ScrollableState>(list).position.pixels;
    await tester.drag(find.byType(OxShell), const Offset(0, 180));
    await tester.pump(const Duration(milliseconds: 180));
    final posAfter = tester.state<ScrollableState>(list).position.pixels;
    expect(posAfter, lessThan(posBefore));

    await tester.pump(const Duration(milliseconds: 60));
    expect(drawer, findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  }, variant: _android);

  testWidgets('设置页「返回两次回到桌面」不渲染冗余描述性副标题', (tester) async {
    await mountAndroidShell(tester);
    await tester.tap(find.bySemanticsLabel('打开 OrionekoX 导航面板'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('设置'));
    await tester.pumpAndSettle();

    final toggleTitle = find.text('返回两次回到桌面');
    await tester.scrollUntilVisible(
      toggleTitle,
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();

    expect(toggleTitle, findsOneWidget);
    expect(
      find.text('在首页连续按两次返回键再退回桌面，防止误触'),
      findsNothing,
    );
    await tester.pumpWidget(const SizedBox.shrink());
  }, variant: _android);
}
