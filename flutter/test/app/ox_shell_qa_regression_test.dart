import 'dart:io';
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/app/ox_router.dart';
import 'package:orionekox/app/ox_shell.dart';
import 'package:orionekox/app/ox_v4_drawer.dart';
import 'package:orionekox/core/design_tokens/ox_appearance_types.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/services/attachments/ox_workspace_store.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/providers/ox_provider_probe.dart';
import 'package:orionekox/core/services/providers/ox_provider_protocol.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/core/widgets/ox_search_field.dart';
import 'package:orionekox/features/about/about_page.dart';
import 'package:orionekox/features/about/accessibility_page.dart';
import 'package:orionekox/features/agent/agent_detail_page.dart';
import 'package:orionekox/features/agent/agent_today_page.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';
import 'package:orionekox/features/providers/providers_page.dart';
import 'package:orionekox/features/search/search_page.dart';
import 'package:orionekox/features/tools/tool_execution_chain_page.dart';
import 'package:orionekox/features/workspace/workspace_page.dart';
import 'package:orionekox/main.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('OxShell QA 回归契约', () {
    testWidgets('设置二级页向前推入，返回时从原位置反向进入', (tester) async {
      final router = OxRouter();
      final providers = OxAppProviders();
      addTearDown(router.dispose);
      addTearDown(providers.dispose);
      await tester.pumpWidget(OxApp(router: router, providers: providers));
      await tester.pumpAndSettle();
      router.switchTab(OxMainTab.settings);
      router.pushSubRoute(OxSubRouteId.about);
      await tester.pumpAndSettle();
      final about = find.byType(AboutPage);
      final originX = tester.getTopLeft(about).dx;
      router.pushSubRoute(OxSubRouteId.accessibility);
      await tester.pump();
      final detail = find.byType(AccessibilityPage);
      final enteringX = tester.getTopLeft(detail).dx;
      expect(enteringX, greaterThan(originX + 12));
      expect(about.hitTestable(), findsNothing);
      await tester.pump(const Duration(milliseconds: 110));
      expect(tester.getTopLeft(detail).dx, lessThan(enteringX - 4));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(detail).dx, closeTo(originX, .5));

      expect(router.pop(), isTrue);
      await tester.pump();
      expect(tester.getTopLeft(about).dx, lessThan(originX - 12));
      expect(detail.hitTestable(), findsNothing);
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(about).dx, closeTo(originX, .5));
      expect(tester.takeException(), isNull);
    });

    testWidgets('聊天窗格缩短后大标题随实际滚动位置收起', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(800, 800);
      addTearDown(tester.view.reset);
      final router = OxRouter();
      final providers = OxAppProviders();
      addTearDown(router.dispose);
      addTearDown(providers.dispose);
      await tester.pumpWidget(OxApp(router: router, providers: providers));
      await tester.pumpAndSettle();
      final workbench = find.byType(ChatWorkbenchPage);
      final chat = tester.widget<ChatWorkbenchPage>(workbench).runtime!;
      chat.createSession('旧标题', agentId: chat.activeSession.agentId);
      chat.messages.addAll([
        OxChatMessage(id: 'harbor-question', text: '今天去海边吗？', isUser: true),
        OxChatMessage(
          id: 'harbor-reply',
          text: List.generate(6, (i) => '第 ${i + 1} 段记录了港口的潮位和灯光。').join('\n\n'),
          isUser: false,
        ),
      ]);
      chat.renameActiveSession('海港会话');
      await tester.pumpAndSettle();
      final title = find.descendant(of: workbench, matching: find.text('海港会话'));
      const barHeight = ChatWorkbenchPage.navigationHeight;
      expect(tester.getCenter(title).dy, greaterThan(barHeight));

      tester.view.physicalSize = const Size(800, 321);
      await tester.pumpAndSettle();
      expect(tester.getCenter(title).dy, lessThan(barHeight));
      expect(tester.takeException(), isNull);

      tester.view.physicalSize = const Size(800, 800);
      await tester.pumpAndSettle();
      expect(tester.getCenter(title).dy, greaterThan(barHeight));
    });

    testWidgets('聊天顶栏的阅读状态进入原 Agent 的个人空间，停止后收回', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 760);
      tester.platformDispatcher.textScaleFactorTestValue = 1.8;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final router = OxRouter();
      final providers = OxAppProviders();
      addTearDown(router.dispose);
      addTearDown(providers.dispose);
      await tester.pumpWidget(OxApp(router: router, providers: providers));
      await tester.pumpAndSettle();
      final chat = tester.widget<ChatWorkbenchPage>(find.byType(ChatWorkbenchPage)).runtime!;
      final agent = chat.activeSession.agentId;
      final origin = chat.activeSessionId;
      providers.workspaceStore.upsert(const OxWorkspaceFile(
        path: '状态样页.md',
        content: '状态样页只有一段正文。',
      ));
      final page = (await tester.runAsync(() async {
        final item = await providers.agentReading.enqueue(agent, '状态样页.md');
        return providers.agentReading.readPage(agent, itemId: item.id);
      }))!;
      final status = find.bySemanticsLabel('正在读《状态样页.md》');
      expect(status, findsNothing);
      final operation = Object();
      providers.agentPresence.beginReading(operation, page.item);
      await tester.pumpAndSettle();
      expect(find.text('OrionekoX'), findsOneWidget);
      expect(status, findsOneWidget);
      chat.createSession('另一段同 Agent 对话', agentId: agent);
      await tester.pumpAndSettle();
      expect(status, findsOneWidget);
      providers.upsertAgent(const OxAgentSummary(id: 'neighbor', name: '邻居'));
      chat.createSession('其他 Agent 对话', agentId: 'neighbor');
      await tester.pumpAndSettle();
      expect(status, findsNothing);
      chat.switchSession(origin);
      await tester.pumpAndSettle();
      await tester.tap(status);
      await tester.pumpAndSettle();
      expect(router.activeSubEntry?.subRoute, OxSubRouteId.agentToday);
      final today = tester.widget<AgentTodayPage>(find.byType(AgentTodayPage));
      expect(today.agentId, agent);
      expect(find.descendant(of: find.byType(AgentTodayPage), matching: status), findsOneWidget);
      providers.agentPresence.end(operation);
      await tester.pumpAndSettle();
      expect(status, findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('桌面搜索快捷键保留来源并让出弹窗和终端按键', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      try {
        final router = OxRouter();
        final providers = OxAppProviders();
        addTearDown(router.dispose);
        addTearDown(providers.dispose);
        await tester.pumpWidget(OxApp(router: router, providers: providers));
        await tester.pumpAndSettle();
        router.switchTab(OxMainTab.settings);
        router.pushSubRoute(OxSubRouteId.about);
        router.pushSubRoute(OxSubRouteId.accessibility);
        await tester.pumpAndSettle();
        final origin = router.activeSubEntry;
        final context = tester.element(find.byType(OxShell));

        Future<void> searchShortcut() async {
          await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
          await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
          await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
          await tester.pumpAndSettle();
        }

        final dialog = showDialog<void>(
          context: context,
          builder: (_) => const AlertDialog(title: Text('确认配置')),
        );
        await tester.pumpAndSettle();
        await searchShortcut();
        expect(router.activeSubEntry, same(origin));
        Navigator.of(context).pop();
        await tester.pumpAndSettle();
        await dialog;

        await searchShortcut();
        final search = router.activeSubEntry;
        expect(search?.subRoute, OxSubRouteId.search);
        expect(router.currentDepth, OxRouter.maxSubDepth);
        await searchShortcut();
        expect(router.activeSubEntry, same(search));
        final searchField = find.byType(EditableText);
        expect(
          tester.widget<EditableText>(searchField).focusNode.hasFocus,
          isTrue,
        );
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(router.activeSubEntry, same(origin));

        router.pushSubRoute(OxSubRouteId.terminal);
        await tester.pumpAndSettle();
        await searchShortcut();
        expect(router.activeSubEntry?.subRoute, OxSubRouteId.terminal);
        router.popToRootOfTab();
        await tester.pumpAndSettle();
        expect(router.tab, OxMainTab.settings);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(router.tab, OxMainTab.chat);
        await tester.pumpWidget(const SizedBox.shrink());
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });

    testWidgets('桌面搜索切换时清除离场页的悬停提示', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1140, 780);
      addTearDown(tester.view.reset);
      final router = OxRouter();
      final providers = OxAppProviders();
      addTearDown(router.dispose);
      addTearDown(providers.dispose);
      providers.workspaceStore.upsert(const OxWorkspaceFile(
        path: 'tide.txt',
        content: '档案里有潮差刻度。',
      ));
      await tester.pumpWidget(OxApp(router: router, providers: providers));
      await tester.pumpAndSettle();
      final chat = tester.widget<ChatWorkbenchPage>(
        find.byType(ChatWorkbenchPage),
      ).runtime!;
      final origin = chat.activeSession;
      final result = chat.createSession('巡查记录', agentId: origin.agentId);
      chat.messages.add(OxChatMessage(
        id: 'tide-reading',
        isUser: true,
        text: '今日潮位记录。',
      ));
      chat.switchSession(origin.id);
      chat.saveDraft('尚未发送的巡查计划');
      await tester.pumpAndSettle();

      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      const away = Offset(700, 660);
      await mouse.addPointer(location: away);
      final searchButton = find.bySemanticsLabel('全局搜索');
      final navigation = find.bySemanticsLabel('打开 OrionekoX 导航面板');
      final search = find.byType(SearchPage);
      final query = find.descendant(
        of: search,
        matching: find.byType(EditableText),
      );
      Finder bubble(String text) =>
          find.text(text, findRichText: true, skipOffstage: false);
      Future<void> hover(Finder anchor, String text) async {
        await mouse.moveTo(tester.getCenter(anchor.hitTestable()));
        await tester.pumpAndSettle();
        expect(bubble(text), findsOneWidget);
      }

      const quickSearchTip = '全局搜索 (Ctrl+K)';
      await hover(searchButton, quickSearchTip);
      await mouse.moveTo(away);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect(bubble(quickSearchTip), findsNothing);
      await hover(searchButton, quickSearchTip);
      await mouse.down(tester.getCenter(searchButton));
      await mouse.up();
      await tester.pumpAndSettle();
      expect(search, findsOneWidget);
      expect(bubble(quickSearchTip), findsNothing);

      await mouse.moveTo(away);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      await hover(navigation, '打开导航');
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(search, findsOneWidget);
      expect(bubble('打开导航'), findsNothing);
      expect(tester.widget<EditableText>(query).focusNode.hasPrimaryFocus, isTrue);

      tester.testTextInput.enterText('潮位记录');
      await tester.pumpAndSettle();
      await hover(find.byTooltip('清空搜索'), '清空搜索');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(chat.activeSessionId, result.id);
      expect(chat.highlightedMessageId, 'tide-reading');
      expect(bubble('清空搜索'), findsNothing);
      await hover(find.bySemanticsLabel('返回搜索结果'), '返回搜索结果');
      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await tester.pumpAndSettle();
      expect(bubble('返回搜索结果'), findsNothing);
      expect(tester.widget<EditableText>(query).controller.text, '潮位记录');
      expect(tester.widget<EditableText>(query).focusNode.hasPrimaryFocus, isTrue);
      expect(chat.activeSessionId, origin.id);
      expect(chat.currentDraft, '尚未发送的巡查计划');

      await mouse.moveTo(away);
      tester.testTextInput.enterText('潮差刻度');
      await tester.pump(const Duration(milliseconds: 180));
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.byType(WorkspacePage), findsOneWidget);
      expect(bubble(quickSearchTip), findsNothing);
      expect(bubble('打开导航'), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(tester.widget<EditableText>(query).controller.text, '潮差刻度');
      expect(tester.widget<EditableText>(query).focusNode.hasPrimaryFocus, isTrue);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      await hover(navigation, '打开导航');
      await mouse.removePointer();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect(bubble('打开导航'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    }, variant: const TargetPlatformVariant({TargetPlatform.linux}));

    testWidgets('全局放大镜在原位展开为搜索框，返回收回到同一入口', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 780);
      addTearDown(tester.view.reset);
      final router = OxRouter();
      final providers = OxAppProviders();
      addTearDown(router.dispose);
      addTearDown(providers.dispose);
      await tester.pumpWidget(OxApp(router: router, providers: providers));
      await tester.pumpAndSettle();
      final source = find.bySemanticsLabel('全局搜索');
      final start = tester.getRect(source);
      await tester.tap(source);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 55));
      final search = find.byType(OxSearchField);
      final surface = find.descendant(of: search, matching: find.byType(Material));
      final editable = find.descendant(of: search, matching: find.byType(TextField));
      final mid = tester.getRect(surface);
      final element = tester.element(editable);
      await tester.pumpAndSettle();
      final end = tester.getRect(surface);
      expect(router.activeSubEntry?.subRoute, OxSubRouteId.search);
      expect(mid.width, greaterThan(start.width));
      expect(mid.width, lessThan(end.width));
      expect(mid.center.dx, lessThan(start.center.dx));
      expect(mid.center.dx, greaterThan(end.center.dx));
      expect(tester.element(editable), same(element));
      expect(tester.widget<EditableText>(
        find.descendant(of: search, matching: find.byType(EditableText)),
      ).focusNode.hasPrimaryFocus, isTrue);
      await tester.tap(find.bySemanticsLabel('返回'));
      await tester.pumpAndSettle();
      expect(router.activeSubEntry, isNull);
      expect(tester.getRect(source), start);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('全局搜索设置按术语打开真实页面或选项，返回保留搜索词', (tester) async {
      final router = OxRouter();
      final providers = OxAppProviders();
      addTearDown(router.dispose);
      addTearDown(providers.dispose);
      await tester.pumpWidget(OxApp(router: router, providers: providers));
      await tester.pumpAndSettle();
      router.pushSubRoute(OxSubRouteId.about);
      router.pushSubRoute(OxSubRouteId.search);
      await tester.pumpAndSettle();

      final field = find.byType(EditableText).first;
      await tester.enterText(field, 'FONT');
      await tester.pumpAndSettle();
      await tester.tap(find.text('字体设置', findRichText: true).first);
      await tester.pumpAndSettle();
      expect(router.activeSubEntry?.subRoute, OxSubRouteId.appearanceFont);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(tester.widget<EditableText>(field).controller.text, 'FONT');

      await tester.enterText(field, '启动页');
      await tester.pumpAndSettle();
      await tester.tap(find.text('默认起始页', findRichText: true).first);
      await tester.pumpAndSettle();
      expect(find.text('当前'), findsOneWidget);
      expect(router.activeSubEntry?.subRoute, OxSubRouteId.search);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(tester.widget<EditableText>(field).controller.text, '启动页');
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(router.activeSubEntry?.subRoute, OxSubRouteId.about);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('窄屏搜索从设置返回保留筛选栏的位置', (tester) async {
      tester.view.physicalSize = const Size(320, 760);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 1.8;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final router = OxRouter();
      final providers = OxAppProviders();
      addTearDown(router.dispose);
      addTearDown(providers.dispose);
      await tester.pumpWidget(OxApp(router: router, providers: providers));
      await tester.pumpAndSettle();
      router.pushSubRoute(OxSubRouteId.search);
      await tester.pumpAndSettle();
      final entry = router.activeSubEntry;
      final page = find.byType(SearchPage);
      final scopes = find.descendant(of: page, matching: find.byType(OxChoiceChipGroup<SearchScope>));
      final settings = find.descendant(of: scopes, matching: find.text('设置'));
      final field = find.descendant(of: page, matching: find.byType(EditableText));
      final track = find.descendant(
        of: scopes,
        matching: find.byWidgetPredicate((widget) =>
            widget is SingleChildScrollView && widget.scrollDirection == Axis.horizontal),
      );
      ScrollPosition position() => Scrollable.of(tester.element(settings)).position;
      position().jumpTo(position().maxScrollExtent);
      await tester.pumpAndSettle();
      final offset = position().pixels;
      expect(offset, greaterThan(0));
      await tester.tap(settings);
      await tester.enterText(field, 'FONT');
      await tester.pumpAndSettle();

      for (final systemBack in [false, true]) {
        final result = find.descendant(of: page, matching: find.text('字体设置', findRichText: true));
        await tester.tap(result);
        await tester.pumpAndSettle();
        expect(router.activeSubEntry?.subRoute, OxSubRouteId.appearanceFont);
        if (systemBack) {
          await tester.binding.handlePopRoute();
        } else {
          await tester.tap(find.bySemanticsLabel('返回').hitTestable().first);
        }
        await tester.pumpAndSettle();
        expect(router.activeSubEntry, same(entry));
        expect(tester.widget<EditableText>(field).controller.text, 'FONT');
        expect(tester.widget<OxChoiceChipGroup<SearchScope>>(scopes).selectedValue, SearchScope.settings);
        expect(position().pixels, closeTo(offset, 0.5));
        expect(tester.getRect(track).contains(tester.getCenter(settings)), isTrue);
      }
      await tester.pumpWidget(const SizedBox.shrink());
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));

    testWidgets('从搜索查看消息或 Agent 后，返回恢复同一查询和原会话草稿', (tester) async {
      final router = OxRouter();
      final providers = OxAppProviders();
      addTearDown(router.dispose);
      addTearDown(providers.dispose);
      providers.upsertAgent(const OxAgentSummary(id: 'guide', name: '山野向导'));
      await tester.pumpWidget(OxApp(router: router, providers: providers));
      await tester.pumpAndSettle();
      final chat = tester.widget<ChatWorkbenchPage>(
        find.byType(ChatWorkbenchPage),
      ).runtime!;
      final original = chat.activeSession;
      final target = chat.createSession('走访记录', agentId: original.agentId);
      chat.messages.add(OxChatMessage(
        id: 'market-note',
        isUser: true,
        text: '市集明天八点开放。',
      ));
      chat.switchSession(original.id);
      chat.saveDraft('继续写旅行计划');
      router.pushSubRoute(OxSubRouteId.about);
      router.pushSubRoute(OxSubRouteId.search);
      await tester.pumpAndSettle();
      final search = find.descendant(
        of: find.byType(OxSearchField),
        matching: find.byType(EditableText),
      );
      await tester.enterText(search, '市集');
      await tester.pumpAndSettle();
      final hit = find.text('走访记录 > 第 1 条消息', findRichText: true);
      expect(hit, findsOneWidget);
      await tester.tap(hit);
      await tester.pumpAndSettle();
      expect(chat.activeSessionId, target.id);
      expect(chat.highlightedMessageId, 'market-note');
      expect(find.bySemanticsLabel('返回搜索结果'), findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(router.activeSubEntry?.subRoute, OxSubRouteId.search);
      expect(tester.widget<EditableText>(search).controller.text, '市集');
      expect(hit, findsOneWidget);
      expect(chat.activeSessionId, original.id);
      expect(chat.currentDraft, '继续写旅行计划');

      await tester.enterText(search, '山野向导');
      await tester.pumpAndSettle();
      final agentHit = find.text('智能体 · 跟随默认', findRichText: true);
      await tester.tap(agentHit);
      await tester.pumpAndSettle();
      expect(
        tester.widget<AgentDetailPage>(find.byType(AgentDetailPage)).agentId,
        'guide',
      );
      expect(providers.currentAgentId, original.agentId);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(tester.widget<EditableText>(search).controller.text, '山野向导');
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(router.activeSubEntry?.subRoute, OxSubRouteId.about);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('从消息返回全局搜索后可以继续输入并重新打开所选结果', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1140, 780);
      addTearDown(tester.view.reset);
      final router = OxRouter();
      final providers = OxAppProviders();
      addTearDown(router.dispose);
      addTearDown(providers.dispose);
      await tester.pumpWidget(OxApp(router: router, providers: providers));
      await tester.pumpAndSettle();
      final chat = tester.widget<ChatWorkbenchPage>(
        find.byType(ChatWorkbenchPage),
      ).runtime!;
      final original = chat.activeSession;
      final other = chat.createSession('巡查记录', agentId: original.agentId);
      chat.messages.addAll([
        OxChatMessage(id: 'morning', isUser: true, text: '观测笔记记录上午水位。'),
        OxChatMessage(id: 'evening', isUser: true, text: '观测笔记记录晚上水位。'),
      ]);
      chat.switchSession(original.id);
      chat.saveDraft('尚未发送的巡查计划');
      await tester.pumpAndSettle();

      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      final entry = router.activeSubEntry;
      expect(entry?.subRoute, OxSubRouteId.search);
      final page = find.byType(SearchPage);
      final pageElement = tester.element(page);
      final input = find.descendant(of: page, matching: find.byType(EditableText));
      final focus = tester.widget<EditableText>(input).focusNode;
      expect(focus.hasPrimaryFocus, isTrue);
      tester.testTextInput.enterText('观测');
      await tester.pumpAndSettle();
      expect(find.text('共 2 条'), findsOneWidget);

      final selected = find.descendant(
        of: page,
        matching: find.byWidgetPredicate(
          (widget) => widget is Semantics &&
              widget.properties.selected == true &&
              widget.properties.liveRegion == true,
        ),
      );
      Key? selection() => tester.widget<Semantics>(selected).key;
      final first = selection();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      final second = selection();
      expect(second, isNot(first));
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(chat.activeSessionId, other.id);
      final opened = chat.highlightedMessageId;
      expect(opened, anyOf('morning', 'evening'));

      void expectSearch(String query, Key? selectedKey) {
        expect(router.activeSubEntry, same(entry));
        expect(tester.element(page), same(pageElement));
        expect(chat.activeSessionId, original.id);
        expect(chat.currentDraft, '尚未发送的巡查计划');
        final editable = tester.widget<EditableText>(input);
        expect(editable.focusNode, same(focus));
        expect(focus.hasPrimaryFocus, isTrue);
        expect(editable.controller.text, query);
        expect(selection(), selectedKey);
      }

      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await tester.pumpAndSettle();
      expectSearch('观测', second);

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(chat.activeSessionId, other.id);
      expect(chat.highlightedMessageId, opened);
      await tester.tap(find.bySemanticsLabel('返回搜索结果'));
      await tester.pumpAndSettle();
      expectSearch('观测', second);

      tester.testTextInput.enterText('观测笔');
      await tester.pumpAndSettle();
      expectSearch('观测笔', first);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(selection(), second);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pumpAndSettle();
      expect(selection(), first);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(chat.activeSessionId, other.id);
      expect(chat.highlightedMessageId, anyOf('morning', 'evening'));
      expect(chat.highlightedMessageId, isNot(opened));

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expectSearch('观测笔', first);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(router.activeSubEntry, isNull);
      expect(chat.activeSessionId, original.id);
      expect(chat.currentDraft, '尚未发送的巡查计划');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    }, variant: const TargetPlatformVariant({TargetPlatform.linux}));

    testWidgets('退到后台时保存已收到的流式正文', (tester) async {
      final messenger = TestDefaultBinaryMessengerBinding
          .instance.defaultBinaryMessenger;
      Future<void> lifecycle(AppLifecycleState state) async {
        await messenger.handlePlatformMessage(
          SystemChannels.lifecycle.name,
          const StringCodec().encodeMessage(state.toString()),
          null,
        );
      }

      final directory = Directory.systemTemp.createTempSync('ox-chat-');
      addTearDown(() => directory.deleteSync(recursive: true));
      final statePath = '${directory.path}/state.json';
      final router = OxRouter();
      final providers = OxAppProviders(
        persistence: OxPersistenceService(filePath: statePath),
      );
      addTearDown(router.dispose);
      addTearDown(providers.dispose);
      await tester.pumpWidget(OxApp(router: router, providers: providers));
      await tester.pumpAndSettle();
      await tester.tap(find.text('稍后'));
      await tester.pumpAndSettle();
      final runtime = tester
          .widget<ChatWorkbenchPage>(find.byType(ChatWorkbenchPage))
          .runtime!;

      runtime.sendStreaming('后台保存');
      await tester.pump(const Duration(milliseconds: 175));
      final received = runtime.messages.last.text;
      expect(received, isNotEmpty);
      await lifecycle(AppLifecycleState.paused);
      expect(runtime.messages.last.deliveryState, 'streaming');

      final restored = OxChatRuntimeController(
        persistence: OxPersistenceService(filePath: statePath),
      );
      addTearDown(restored.dispose);
      expect(restored.messages.last.text, received);
      expect(restored.messages.last.deliveryState, 'interrupted');
      await lifecycle(AppLifecycleState.resumed);
      runtime.stopStream();
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('运行中返回先关闭抽屉，再将 Android 任务退到后台', (tester) async {
      const channel = MethodChannel('orionekox/lifecycle');
      final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final methods = <String>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        methods.add(call.method);
        return true;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final router = OxRouter();
      final providers = OxAppProviders();
      addTearDown(router.dispose);
      addTearDown(providers.dispose);
      await tester.pumpWidget(OxApp(router: router, providers: providers));
      await tester.pumpAndSettle();
      final runtime = tester.widget<ChatWorkbenchPage>(find.byType(ChatWorkbenchPage)).runtime!;
      await tester.tap(find.text('OrionekoX'));
      await tester.pumpAndSettle();
      runtime.sendStreaming('测试任务');
      await tester.pump();

      await tester.binding.handlePopRoute();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 800));
      await tester.pump();
      expect(methods, isEmpty);
      expect(find.byType(OxV4DrawerPanel), findsNothing);
      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(methods, ['moveTaskToBack']);
      expect(runtime.messages.last.deliveryState, 'streaming');
      runtime.stopStream();
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('主题面板圆角即时应用到抽屉外侧', (tester) async {
      final router = OxRouter();
      final providers = OxAppProviders();
      addTearDown(router.dispose);
      addTearDown(providers.dispose);
      await tester.pumpWidget(OxApp(router: router, providers: providers));
      await tester.pumpAndSettle();
      await tester.tap(find.text('OrionekoX'));
      await tester.pumpAndSettle();

      final drawer = find.byType(OxV4DrawerPanel);
      final edge = find.descendant(of: drawer, matching: find.byType(ClipRRect)).first;
      final initialRadius = tester.widget<ClipRRect>(edge).borderRadius;
      providers.themeController.applyCommittedSkin(
        variant: OxThemeVariant.paperInk,
        config: const OxAppearanceConfig(customRadius: 20),
      );
      await tester.pumpAndSettle();

      final tokens = OxThemeScope.of(tester.element(drawer));
      final updatedRadius = tester.widget<ClipRRect>(edge).borderRadius;
      expect(updatedRadius, isNot(initialRadius));
      expect(
        updatedRadius,
        BorderRadius.horizontal(right: Radius.circular(tokens.radius.panel)),
      );
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('侧栏搜索跨越键盘布局变化时保留焦点并随会话更新', (tester) async {
      tester.view.physicalSize = const Size(360, 720);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetViewInsets);
      final router = OxRouter();
      final providers = OxAppProviders();
      addTearDown(router.dispose);
      addTearDown(providers.dispose);
      await tester.pumpWidget(OxApp(router: router, providers: providers));
      await tester.pumpAndSettle();

      final runtime = tester
          .widget<ChatWorkbenchPage>(find.byType(ChatWorkbenchPage))
          .runtime!;
      await tester.tap(find.text('OrionekoX'));
      await tester.pumpAndSettle();
      final drawer = find.byType(OxV4DrawerPanel);
      final agentGroup = find.descendant(
        of: drawer,
        matching: find.bySemanticsLabel('Agent'),
      );
      final search = find.descendant(
        of: drawer,
        matching: find.byType(TextField),
      );
      final editable = find.descendant(
        of: search,
        matching: find.byType(EditableText),
      );
      final searchWidth = tester.getSize(search).width;
      expect(
        tester.getCenter(search).dy,
        greaterThan(tester.getCenter(agentGroup).dy),
      );
      await tester.enterText(search, '评审');
      final focus = tester.widget<EditableText>(editable).focusNode;
      expect(focus.hasFocus, isTrue);
      expect(tester.testTextInput.isVisible, isTrue);

      tester.view.viewInsets = const FakeViewPadding(bottom: 490);
      await tester.pumpAndSettle();
      expect(tester.widget<EditableText>(editable).focusNode, same(focus));
      expect(focus.hasFocus, isTrue);
      expect(tester.widget<TextField>(search).controller!.text, '评审');
      expect(tester.testTextInput.isVisible, isTrue);
      expect(tester.getRect(search).bottom, lessThan(230));
      expect(tester.getSize(search).width, lessThan(searchWidth));
      final renameResult = find.descendant(
        of: drawer,
        matching: find.text('评审记录'),
      );
      expect(renameResult, findsNothing);
      runtime.createSession('评审记录', agentId: providers.currentAgentId);
      await tester.pumpAndSettle();
      expect(renameResult, findsOneWidget);
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      expect(tester.widget<EditableText>(editable).focusNode, same(focus));
      expect(focus.hasFocus, isTrue);
      expect(tester.widget<TextField>(search).controller!.text, '评审');
      expect(tester.getSize(search).width, searchWidth);
      expect(renameResult, findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('侧栏取消拖动恢复原位且系统返回优先关闭侧栏', (tester) async {
      final router = OxRouter();
      final providers = OxAppProviders();
      addTearDown(router.dispose);
      addTearDown(providers.dispose);
      await tester.pumpWidget(OxApp(router: router, providers: providers));
      await tester.pumpAndSettle();
      router.switchTab(OxMainTab.life);
      await tester.pumpAndSettle();
      await tester.tap(find.text('OrionekoX'));
      await tester.pumpAndSettle();

      final drawer = find.byType(OxV4DrawerPanel);
      final restingX = tester.getTopLeft(drawer).dx;
      final drag = await tester.startGesture(tester.getCenter(drawer));
      await drag.moveBy(const Offset(-30, 0));
      await drag.moveBy(const Offset(-30, 0));
      await tester.pump();
      expect(tester.getTopLeft(drawer).dx, lessThan(restingX));
      await drag.cancel();
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(drawer).dx, closeTo(restingX, 0.5));

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(drawer, findsNothing);
      expect(router.tab, OxMainTab.life);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('更多菜单从按钮展开并在返回时收起，使用独立搜索入口', (tester) async {
      tester.view.physicalSize = const Size(360, 480);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final router = OxRouter();
      final providers = OxAppProviders()..updateFontScale(1.35);
      addTearDown(router.dispose);
      addTearDown(providers.dispose);
      await tester.pumpWidget(OxApp(router: router, providers: providers));
      await tester.pumpAndSettle();

      expect(find.bySemanticsLabel('全局搜索'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('更多操作'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
      final option = find.text('会话设置');
      expect(option, findsOneWidget);
      final animatingY = tester.getCenter(option).dy;
      await tester.pumpAndSettle();
      expect(tester.getCenter(option).dy, isNot(closeTo(animatingY, 0.5)));
      expect(find.text('全局搜索'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(option, findsNothing);
      expect(find.bySemanticsLabel('全局搜索'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('对话空态完成首次 Provider 配置并返回原会话', (tester) async {
      tester.view.physicalSize = const Size(360, 720);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetViewInsets);

      final router = OxRouter();
      final providers = OxAppProviders();
      addTearDown(router.dispose);
      addTearDown(providers.dispose);
      await tester.pumpWidget(OxApp(router: router, providers: providers));
      await tester.pumpAndSettle();

      final conversation = tester.widget<ChatWorkbenchPage>(
        find.byType(ChatWorkbenchPage),
      ).runtime!.activeSession.id;
      final setup = find.text('配置模型');
      final devices = find.text('设备配对');
      expect(setup, findsOneWidget);
      expect(devices, findsOneWidget);
      expect(tester.getCenter(setup).dy, tester.getCenter(devices).dy);
      await tester.tap(setup);
      await tester.pumpAndSettle();

      expect(find.byType(ProvidersPage), findsOneWidget);
      expect(find.text('Provider'), findsOneWidget);
      expect(find.text('尚未添加 Provider'), findsOneWidget);
      expect(find.byType(OxTopBarBackAction), findsOneWidget);

      await tester.tap(find.widgetWithText(OxButton, '添加 Provider'));
      await tester.pumpAndSettle();
      expect(tester.testTextInput.isVisible, isFalse);

      Finder field(String label) => find.descendant(
        of: find.widgetWithText(OxTextField, label),
        matching: find.byType(EditableText),
      );
      final name = field('名称');
      final endpoint = field('Base URL');
      final key = field('API Key');
      final submit = find.widgetWithText(OxButton, '添加并启用');
      expect(submit.hitTestable(), findsOneWidget);
      final submitBeforeScroll = tester.getRect(submit);
      await tester.ensureVisible(key);
      expect(tester.getRect(submit), submitBeforeScroll);

      await tester.ensureVisible(name);
      await tester.enterText(name, '测试接口');
      await tester.testTextInput.receiveAction(TextInputAction.next);
      await tester.pumpAndSettle();
      expect(tester.widget<EditableText>(endpoint).focusNode.hasFocus, isTrue);

      await tester.enterText(endpoint, 'ftp://example.com/v1');
      await tester.ensureVisible(submit);
      await tester.pumpAndSettle();
      await tester.tap(submit);
      await tester.pumpAndSettle();
      expect(
        find.text('请输入 http:// 或 https:// 地址。'),
        findsOneWidget,
      );
      expect(tester.widget<EditableText>(endpoint).focusNode.hasFocus, isTrue);
      expect(providers.visibleProviders, isEmpty);

      tester.view.viewInsets = const FakeViewPadding(bottom: 460);
      await tester.pumpAndSettle();
      expect(tester.getRect(endpoint).bottom, lessThanOrEqualTo(260));
      expect(tester.takeException(), isNull);
      await tester.enterText(endpoint, 'http://127.0.0.1:11434/v1');
      await tester.testTextInput.receiveAction(TextInputAction.next);
      await tester.pumpAndSettle();
      expect(tester.widget<EditableText>(key).focusNode.hasFocus, isTrue);
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();

      final addModel = find.widgetWithText(OxButton, '手动添加');
      await tester.ensureVisible(addModel);
      await tester.tap(addModel);
      await tester.pumpAndSettle();
      await tester.enterText(field('模型 ID'), 'chat-test');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(tester.widget<EditableText>(key).focusNode.hasFocus, isFalse);

      await tester.ensureVisible(submit);
      await tester.pumpAndSettle();
      await tester.tap(submit);
      await tester.pumpAndSettle();
      expect(find.text('尚未添加 Provider'), findsNothing);
      expect(find.text('测试接口'), findsOneWidget);
      expect(find.text('测试连接'), findsOneWidget);
      expect(providers.activeProvider!.name, '测试接口');
      expect(providers.activeProvider!.selectedModel, 'chat-test');

      await tester.tap(find.byType(OxTopBarBackAction));
      await tester.pumpAndSettle();

      expect(find.byType(ProvidersPage), findsNothing);
      expect(find.text('OrionekoX'), findsOneWidget);
      expect(setup, findsNothing);
      expect(devices, findsOneWidget);
      expect(
        tester.widget<ChatWorkbenchPage>(
          find.byType(ChatWorkbenchPage),
        ).runtime!.activeSession.id,
        conversation,
      );
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('弹层景深动画保留下层页面与当前标签', (tester) async {
      final router = OxRouter();
      final providers = OxAppProviders();
      addTearDown(router.dispose);
      addTearDown(providers.dispose);
      await tester.pumpWidget(OxApp(router: router, providers: providers));
      router.pushSubRoute(OxSubRouteId.toolChain);
      await tester.pumpAndSettle();
      await tester.tap(find.text('MCP 与技能'));
      await tester.pumpAndSettle();
      expect(find.text('预览 Operit 工具包'), findsOneWidget);
      final page = find.byType(ToolExecutionChainPage);
      final state = tester.state(page);
      final closed = OxSheet.show<bool>(
        tester.element(page),
        title: '预览',
        child: Builder(builder: (context) => OxButton(
          label: '保存预览',
          onPressed: () => Navigator.of(context).pop(true),
        )),
      );
      await tester.pumpAndSettle();
      expect(tester.state(page), same(state));
      await tester.tap(find.text('保存预览'));
      await tester.pumpAndSettle();
      expect(await closed, isTrue);
      expect(tester.state(page), same(state));
      expect(find.text('预览 Operit 工具包'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('深色主题向 OxSheet 与 OxDialog 正确传递作用域', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.625;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final router = OxRouter();
      final providers = OxAppProviders();
      providers.themeController
        ..select(OxThemeVariant.obsidianGlass)
        ..setBrightnessMode(OxBrightnessMode.dark);

      await tester.pumpWidget(
        OxApp(router: router, providers: providers),
      );
      await tester.pumpAndSettle();

      final shellContext = tester.element(find.byType(OxShell));
      expect(Theme.of(shellContext).brightness, Brightness.dark);
      expect(OxThemeScope.of(shellContext).id, 'obsidian_glass');

      Brightness? sheetBrightness;
      String? sheetThemeId;
      OxSheet.show<void>(
        shellContext,
        title: '深色弹层校验',
        child: Builder(
          builder: (ctx) {
            sheetBrightness = Theme.of(ctx).brightness;
            sheetThemeId = OxThemeScope.of(ctx).id;
            return const Text('dark_sheet_ok');
          },
        ),
      );
      await tester.pumpAndSettle();

      expect(sheetBrightness, Brightness.dark);
      expect(sheetThemeId, 'obsidian_glass');

      Navigator.of(shellContext).pop();
      await tester.pumpAndSettle();

      Brightness? dialogBrightness;
      String? dialogThemeId;
      OxDialog.confirm(
        shellContext,
        title: '深色确认框',
        message: '验证对话框延续深色主题作用域',
      );
      await tester.pumpAndSettle();

      final dialogCtx = tester.element(find.text('深色确认框'));
      dialogBrightness = Theme.of(dialogCtx).brightness;
      dialogThemeId = OxThemeScope.of(dialogCtx).id;
      expect(dialogBrightness, Brightness.dark);
      expect(dialogThemeId, 'obsidian_glass');

      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();

      await tester.pumpWidget(const SizedBox.shrink());
      router.dispose();
      providers.dispose();
    });

    testWidgets('关闭会话切换 Sheet 退出动画期间不发生控制器提前释放异常', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.625;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final router = OxRouter();
      final providers = OxAppProviders();
      providers.upsertProvider(
        providers.providers.first.copyWith(apiKey: 'sk-test-key'),
      );
      await tester.pumpWidget(
        OxApp(router: router, providers: providers),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('新对话').first);
      await tester.pumpAndSettle();
      expect(find.text('会话设置'), findsOneWidget);

      await tester.tap(find.text('保存'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
      router.dispose();
      providers.dispose();
    });

    testWidgets('记忆系统二级页单顶栏渲染且焦点隔离后可返回对话页', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.625;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final router = OxRouter();
      final providers = OxAppProviders();

      await tester.pumpWidget(
        OxApp(router: router, providers: providers),
      );
      await tester.pumpAndSettle();

      router.pushSubRoute(OxSubRouteId.memoryWorkbench);
      await tester.pumpAndSettle();

      expect(find.text('记忆系统'), findsOneWidget);
      final focusGuards =
          tester.widgetList<ExcludeFocus>(find.byType(ExcludeFocus)).toList();
      expect(focusGuards, isNotEmpty);
      expect(focusGuards.every((w) => !w.excluding), isTrue);

      final backFinder = find.descendant(
        of: find.byType(OxTopBarBackAction),
        matching: find.byType(InkWell),
      );
      await tester.tap(backFinder.first);
      await tester.pumpAndSettle();

      expect(find.text('OrionekoX'), findsOneWidget);
      expect(find.text('记忆系统'), findsNothing);

      await tester.pumpWidget(const SizedBox.shrink());
      router.dispose();
      providers.dispose();
    });

    test('非法 Endpoint 地址被规范化拦截而非崩溃', () async {
      expect(
        () => OxProviderProtocol.parseHttpUri('http://:bad', 'http://:bad'),
        throwsFormatException,
      );
      final res = await probeOxProvider(
        protocolId: 'openai',
        endpoint: 'http://:bad',
        apiKey: '',
        authType: 'bearer',
        authHeaderName: 'Authorization',
        customHeaders: const <String, String>{},
        timeout: const Duration(seconds: 2),
      );
      expect(res.ok, isFalse);
      expect(res.detail, contains('无效'));
    });
  });
}
