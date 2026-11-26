import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/app/ox_router.dart';
import 'package:orionekox/app/ox_v4_drawer.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';
import 'package:orionekox/main.dart';

void main() {
  Future<({OxRouter router, OxChatRuntimeController chat})> mountShell(
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final router = OxRouter();
    final providers = OxAppProviders()
      ..updateMotion(const OxMotionConfig(enabled: false));
    addTearDown(router.dispose);
    addTearDown(providers.dispose);
    await tester.pumpWidget(OxApp(router: router, providers: providers));
    await tester.pumpAndSettle();
    final page = tester.widget<ChatWorkbenchPage>(
      find.byType(ChatWorkbenchPage),
    );
    return (router: router, chat: page.runtime!);
  }

  final trayItem = find.text('本地文件').hitTestable();

  Future<void> openTray(WidgetTester tester) async {
    await tester.tap(find.bySemanticsLabel('添加附件'));
    await tester.pumpAndSettle();
    expect(trayItem, findsOneWidget);
  }

  testWidgets('空闲聊天先关闭更多菜单和附件托盘，随后交还系统返回', (tester) async {
    final (:router, chat: _) = await mountShell(tester);
    final messenger = tester.binding.defaultBinaryMessenger;
    var systemPops = 0;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'SystemNavigator.pop') systemPops++;
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    await openTray(tester);
    await tester.tap(find.bySemanticsLabel('更多操作'));
    await tester.pumpAndSettle();

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(trayItem, findsOneWidget);
    expect(systemPops, 0);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(trayItem, findsNothing);
    expect(router.tab, OxMainTab.chat);
    expect(systemPops, 0);
    await tester.binding.handlePopRoute();
    expect(systemPops, 1);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('有上一标签时系统返回先收起聊天附件', (tester) async {
    final (:router, :chat) = await mountShell(tester);
    final sessionId = chat.activeSessionId;
    router.switchTab(OxMainTab.life);
    await tester.pumpAndSettle();
    router.switchTab(OxMainTab.chat);
    await tester.pumpAndSettle();
    await openTray(tester);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(router.tab, OxMainTab.chat);
    expect(chat.activeSessionId, sessionId);
    expect(trayItem, findsNothing);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(router.tab, OxMainTab.life);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('生成中按返回依次关闭抽屉、附件托盘，再退到后台', (tester) async {
    final (:chat, :router) = await mountShell(tester);
    const lifecycle = MethodChannel('orionekox/lifecycle');
    final messenger = tester.binding.defaultBinaryMessenger;
    final methods = <String>[];
    messenger.setMockMethodCallHandler(lifecycle, (call) async {
      methods.add(call.method);
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(lifecycle, null));
    await openTray(tester);
    await tester.tap(find.text('OrionekoX'));
    await tester.pumpAndSettle();
    chat.sendStreaming('整理记录');
    await tester.pump();

    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(find.byType(OxV4DrawerPanel), findsNothing);
    expect(trayItem, findsOneWidget);
    expect(methods, isEmpty);

    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(trayItem, findsNothing);
    expect(methods, isEmpty);
    expect(router.tab, OxMainTab.chat);

    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(methods, ['moveTaskToBack']);
    expect(chat.messages.last.deliveryState, 'streaming');
    chat.stopStream();
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('从抽屉切换会话时收起附件托盘并恢复目标草稿', (tester) async {
    final (:chat, router: _) = await mountShell(tester);
    final original = chat.activeSessionId;
    chat.createSession('旅行计划');
    chat.saveDraft('查看列车班次');
    chat.switchSession(original);
    await tester.pumpAndSettle();
    await openTray(tester);
    await tester.tap(find.text('OrionekoX'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(OxV4DrawerPanel),
        matching: find.text('旅行计划'),
      ),
    );
    await tester.pumpAndSettle();

    expect(chat.activeSession.title, '旅行计划');
    expect(find.text('查看列车班次'), findsOneWidget);
    expect(trayItem, findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('离开聊天后其他标签、终端和二级页可直接返回', (tester) async {
    final (:router, chat: _) = await mountShell(tester);
    await openTray(tester);
    router.switchTab(OxMainTab.life);
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(router.tab, OxMainTab.chat);
    expect(trayItem, findsNothing);

    for (final route in [OxSubRouteId.terminal, OxSubRouteId.chatSessions]) {
      await openTray(tester);
      router.pushSubRoute(route);
      await tester.pumpAndSettle();
      expect(router.activeSubEntry?.subRoute, route);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(router.activeSubEntry, isNull);
      expect(trayItem, findsNothing);
    }
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('独立聊天路由首个系统返回收起托盘，再返回上一页', (tester) async {
    final providers = OxAppProviders();
    addTearDown(providers.dispose);
    final navigatorKey = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigatorKey,
        home: const Scaffold(body: Text('会话列表')),
      ),
    );
    navigatorKey.currentState!.push<void>(
      MaterialPageRoute(
        builder: (_) => OxThemeScope(
          tokens: OxThemes.paperInk,
          child: ChatWorkbenchPage(providers: providers),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await openTray(tester);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(ChatWorkbenchPage), findsOneWidget);
    expect(trayItem, findsNothing);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('会话列表'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
