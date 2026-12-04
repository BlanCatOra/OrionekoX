import 'dart:io';

import 'package:flutter/foundation.dart' show TargetPlatform, debugDefaultTargetPlatformOverride;
import 'package:flutter/gestures.dart' show PointerDeviceKind, PointerScrollEvent;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/app/ox_v4_drawer.dart';
import 'package:orionekox/core/services/memory/ox_harness_memory.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/chat_features/ox_reply_split.dart';
import 'package:orionekox/core/widgets/ox_toolbar_surface.dart';
import 'package:orionekox/features/chat/chat_find_page.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';
import 'package:orionekox/features/chat/session_settings_page.dart';
import 'package:orionekox/main.dart';
import 'package:ox_glass/ox_glass.dart' show OxGlassScope;

void main() {
  group('聊天入口首装空态、单处错误提示与会话模型设置 Widget 测试', () {
    late Directory tempDir;
    late String stateFilePath;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('ox_chat_widget_test_');
      stateFilePath = '${tempDir.path}${Platform.pathSeparator}state.json';
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    testWidgets('窄屏大字号下会话标题随滚动进入顶栏，仍能重命名和打开导航', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(340, 760);
      const statusBar = FakeViewPadding(top: 24);
      tester.view.viewPadding = statusBar;
      tester.view.padding = statusBar;
      final dispatcher = tester.binding.platformDispatcher;
      dispatcher.textScaleFactorTestValue = 1.7;
      addTearDown(dispatcher.clearTextScaleFactorTestValue);
      addTearDown(tester.view.reset);

      final persistence = OxPersistenceService(filePath: stateFilePath);
      final providers = OxAppProviders(persistence: persistence);
      addTearDown(providers.dispose);
      const id = 'reading-thread';
      const title = '周末散步时的几条阅读记录';
      persistence.saveSync({
        'onboardingCompleted': true,
        'activeChatSessionId': id,
        'chatSessions': [
          OxChatSessionMeta(
            id: id,
            title: title,
            agentId: providers.currentAgentId,
            updatedAt: '',
          ).toJson(),
        ],
        'chatMessages': {
          id: List.generate(20, (index) => OxChatMessage(
            id: 'record-$index',
            isUser: index.isEven,
            text: '阅读记录 $index\n河边还有一段没读完的内容。',
          ).toJson()),
        },
      });
      await tester.pumpWidget(OxApp(persistence: persistence, providers: providers));
      await tester.pumpAndSettle();

      final history = find.descendant(
        of: find.byType(ChatWorkbenchPage),
        matching: find.byType(ListView),
      );
      final position = tester.state<ScrollableState>(
        find.descendant(of: history, matching: find.byType(Scrollable)).first,
      ).position;
      final heading = find.text(title);
      final nav = find.bySemanticsLabel('打开 OrionekoX 导航面板');
      final toolbar = find.byType(OxToolbarSurface);
      final glass = find.descendant(
        of: toolbar,
        matching: find.byType(BackdropFilter),
      );

      await tester.dragFrom(const Offset(200, 255), const Offset(0, 160));
      await tester.pumpAndSettle();
      position.jumpTo(0);
      await tester.pumpAndSettle();
      expect(heading, findsOneWidget);
      final element = tester.element(heading);
      final large = tester.getRect(heading);
      expect(large.top, greaterThan(tester.getRect(nav).bottom));
      expect(tester.widget<BackdropFilter>(glass).enabled, isFalse);

      position.jumpTo(36);
      await tester.pumpAndSettle();
      expect(tester.element(heading), same(element));
      final moving = tester.getRect(heading);
      expect(moving.top, lessThan(large.top));
      expect(moving.height, lessThanOrEqualTo(large.height));

      position.jumpTo(180);
      await tester.pumpAndSettle();
      expect(tester.element(heading), same(element));
      final small = tester.getRect(heading);
      expect(small.left, greaterThanOrEqualTo(tester.getRect(nav).right));
      expect(small.bottom, lessThanOrEqualTo(tester.getRect(glass).bottom));
      expect(tester.widget<OxToolbarSurface>(toolbar).scrolledUnder, isTrue);
      expect(tester.widget<BackdropFilter>(glass).enabled,
          OxGlassScope.allowsBlur(tester.element(toolbar)));
      final compactTitle = tester.widget<Text>(heading);
      final compactGlass = tester.widget<BackdropFilter>(glass);
      position.jumpTo(360);
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(heading), same(compactTitle));
      expect(tester.widget<BackdropFilter>(glass), same(compactGlass));
      expect(tester.getRect(heading), small);

      await tester.tap(find.bySemanticsLabel('会话标题：$title，点击重命名'));
      await tester.pumpAndSettle();
      expect(find.text('重命名对话'), findsOneWidget);
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      await tester.tap(nav);
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('关闭导航'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets(
      '大标题收起途中保留导航触区与标题重命名',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(420, 940);
        addTearDown(tester.view.reset);
        final persistence = OxPersistenceService(filePath: stateFilePath);
        final providers = OxAppProviders(persistence: persistence);
        addTearDown(providers.dispose);
        const sessionId = 'weather-thread';
        const title = '山地气象';
        persistence.saveSync({
          'onboardingCompleted': true,
          'activeChatSessionId': sessionId,
          'chatSessions': [
            OxChatSessionMeta(
              id: sessionId,
              title: title,
              agentId: providers.currentAgentId,
              updatedAt: '',
            ).toJson(),
          ],
          'chatMessages': {
            sessionId: List.generate(
              20,
              (index) => OxChatMessage(
                id: 'weather-$index',
                isUser: index.isEven,
                text: '观测站 $index 的读数。\n第二段记录了站点海拔。',
              ).toJson(),
            ),
          },
        });
        await tester.pumpWidget(
          OxApp(persistence: persistence, providers: providers),
        );
        await tester.pumpAndSettle();

        final viewport = find.descendant(
          of: find.byType(ChatWorkbenchPage),
          matching: find.byWidgetPredicate(
            (widget) => widget is ListView && widget.controller != null,
          ),
        );
        final position = tester.widget<ListView>(viewport).controller!.position;
        expect(position.maxScrollExtent, greaterThan(180));
        final navigation = find.bySemanticsLabel('打开 OrionekoX 导航面板');
        final heading = find.byWidgetPredicate(
          (widget) =>
              widget is Semantics &&
              widget.properties.header == true &&
              widget.properties.label == '会话标题：$title，点击重命名',
        );
        final drawer = find.byType(OxV4DrawerPanel);
        final rename = find.text('重命名对话');

        position.jumpTo(position.maxScrollExtent);
        await tester.pumpAndSettle();
        await tester.sendEventToBinding(
          PointerScrollEvent(
            kind: PointerDeviceKind.mouse,
            position: tester.getCenter(viewport),
            scrollDelta: const Offset(0, -180),
          ),
        );
        await tester.pumpAndSettle();
        expect(position.extentAfter, greaterThan(100));
        expect(
          find.byKey(const ValueKey('chat_scroll_to_latest_fab')).hitTestable(),
          findsOneWidget,
        );

        Future<void> showOffset(double offset) async {
          position.jumpTo(offset);
          await tester.pumpAndSettle();
          expect(position.extentBefore, closeTo(offset, 0.1));
        }

        await showOffset(0);
        final expanded = tester.getRect(heading);
        final headingElement = tester.element(heading);
        const middleOffset = 38.0;
        await showOffset(middleOffset);
        final moving = tester.getRect(heading);
        expect(tester.element(heading), same(headingElement));
        expect(moving.top, lessThan(expanded.top));
        final overlap = moving.intersect(tester.getRect(navigation));
        expect(overlap.isEmpty, isFalse);
        final navigationPoint = overlap.center;

        Future<void> openNavigationAt(Offset point) async {
          expect(tester.getRect(navigation).contains(point), isTrue);
          await tester.tapAt(point);
          await tester.pumpAndSettle();
          expect(drawer, findsOneWidget);
          expect(rename, findsNothing);
          await tester.binding.handlePopRoute();
          await tester.pumpAndSettle();
          expect(drawer, findsNothing);
        }

        await openNavigationAt(navigationPoint);
        for (final offset in [0.0, 180.0]) {
          await showOffset(offset);
          await openNavigationAt(navigationPoint);
        }

        await showOffset(middleOffset);
        final titleBounds = tester.getRect(heading);
        final navigationBounds = tester.getRect(navigation);
        final titlePoint = Offset(
          titleBounds.center.dx,
          (titleBounds.bottom + navigationBounds.bottom) / 2,
        );
        expect(titleBounds.contains(titlePoint), isTrue);
        expect(navigationBounds.contains(titlePoint), isFalse);
        await tester.tapAt(titlePoint);
        await tester.pumpAndSettle();
        expect(rename, findsOneWidget);
        expect(drawer, findsNothing);
        await tester.tap(find.text('取消'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      },
      variant: TargetPlatformVariant.only(TargetPlatform.android),
    );

    testWidgets('恢复长会话停在最新消息，键盘保留贴底状态和历史阅读位置', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 740);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetViewInsets);
      final persistence = OxPersistenceService(filePath: stateFilePath);
      final providers = OxAppProviders(persistence: persistence);
      addTearDown(providers.dispose);
      const sessionId = 'long-thread';
      persistence.saveSync({
        'sessionId': sessionId,
        'chatSessions': [
          OxChatSessionMeta(
            id: sessionId,
            title: '长会话',
            agentId: providers.currentAgentId,
            updatedAt: '刚刚',
          ).toJson(),
        ],
        'chatMessages': {
          sessionId: List.generate(35, (i) => OxChatMessage(
            id: 'archive-$i',
            isUser: i.isEven,
            text: '历史消息 $i\n${List.filled(i % 5 + 1, '核对滚动位置').join('\n')}',
          ).toJson()),
        },
      });

      await tester.pumpWidget(OxApp(persistence: persistence, providers: providers));
      await tester.pumpAndSettle();
      final history = find.byType(ListView).first;
      final position = tester.state<ScrollableState>(
        find.descendant(of: history, matching: find.byType(Scrollable)).first,
      ).position;
      double distanceToLatest() => position.maxScrollExtent - position.pixels;
      expect(distanceToLatest(), lessThan(3));

      tester.view.viewInsets = const FakeViewPadding(bottom: 285);
      await tester.pumpAndSettle();
      expect(distanceToLatest(), lessThan(3));

      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      final fullViewport = position.viewportDimension;
      await tester.tap(find.bySemanticsLabel('添加附件'));
      await tester.pumpAndSettle();
      expect(fullViewport - position.viewportDimension, greaterThan(0));
      expect(fullViewport - position.viewportDimension, lessThan(285));
      expect(find.text('相册图片'), findsOneWidget);
      expect(distanceToLatest(), lessThan(3));

      final historyBounds = tester.getRect(history);
      for (var i = 0; i < 2; i++) {
        await tester.dragFrom(
          historyBounds.topLeft +
              const Offset(120, ChatWorkbenchPage.navigationHeight + 50),
          const Offset(0, 260),
        );
        await tester.pumpAndSettle();
      }
      expect(distanceToLatest(), greaterThan(140));
      final offset = position.pixels;
      await tester.tap(find.bySemanticsLabel('收起附件面板'));
      await tester.pumpAndSettle();
      expect(position.pixels, closeTo(offset, 2));
      tester.view.viewInsets = const FakeViewPadding(bottom: 285);
      await tester.pumpAndSettle();
      expect(position.pixels, closeTo(offset, 2));
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      expect(position.pixels, closeTo(offset, 2));
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('从聊天查找消息后恢复原阅读位置或最新回复', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 800);
      const statusBar = FakeViewPadding(top: 24);
      tester.view.viewPadding = statusBar;
      tester.view.padding = statusBar;
      addTearDown(tester.view.reset);
      final persistence = OxPersistenceService(filePath: stateFilePath);
      final providers = OxAppProviders(persistence: persistence);
      addTearDown(providers.dispose);
      const current = 'reading';
      const other = 'another';
      final owner = providers.currentAgentId;
      final future = DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch;
      persistence.saveSync({
        'sessionId': current,
        'chatSessions': [
          for (final id in [current, other])
            OxChatSessionMeta(id: id, title: id, agentId: owner, updatedAt: '').toJson(),
        ],
        'chatMessages': {
          current: [
            for (var i = 0; i < 12; i++)
              OxChatMessage(id: 'archive-$i', isUser: true,
                text: '正文第 ${i + 1} 段 · 岸线').toJson(),
            OxChatMessage(id: 'scheduled', isUser: false, text: '已到达。下一段岸线。',
              replySegments: [OxReplySegment('已到达。', 1), OxReplySegment('下一段岸线。', future)]).toJson(),
          ],
          other: [OxChatMessage(id: 'other-message', isUser: true, text: '别处的岸线').toJson()],
        },
        'chatDrafts': {current: '尚未发送的草稿'},
      });
      await tester.pumpWidget(OxApp(persistence: persistence, providers: providers));
      await tester.pumpAndSettle();
      final chat = find.byType(ChatWorkbenchPage);
      final runtime = tester.widget<ChatWorkbenchPage>(chat).runtime!;
      ScrollPosition chatScroll() => tester.state<ScrollableState>(find.descendant(
        of: chat,
        matching: find.byWidgetPredicate(
          (widget) => widget is Scrollable && widget.axisDirection == AxisDirection.down,
        ),
      ).first).position;
      final page = find.byType(ChatFindPage);
      final input = find.descendant(of: page, matching: find.byType(TextField));
      Future<void> openSearch() async {
        await tester.tap(find.bySemanticsLabel('更多操作'));
        await tester.pumpAndSettle();
        final action = find.text('查找聊天记录');
        await tester.ensureVisible(action);
        await tester.tap(action);
        await tester.pumpAndSettle();
        expect(tester.widget<TextField>(input).focusNode?.hasFocus, isTrue);
        tester.view.viewInsets = const FakeViewPadding(bottom: 260);
        await tester.enterText(input, '岸线');
        await tester.pump(const Duration(milliseconds: 200));
        await tester.pumpAndSettle();
        expect(find.text('12 条消息'), findsOneWidget);
      }

      expect(chatScroll().extentAfter, lessThan(2));
      await tester.dragFrom(const Offset(180, 260), const Offset(0, 300));
      await tester.pumpAndSettle();
      expect(chatScroll().extentAfter, greaterThan(200));
      final readingRows = <Finder, double>{};
      for (var i = 1; i <= 12; i++) {
        final row = find.text('正文第 $i 段 · 岸线').hitTestable();
        if (row.evaluate().isNotEmpty && tester.getTopLeft(row).dy > 100) {
          readingRows[row] = tester.getTopLeft(row).dy;
        }
      }
      expect(readingRows.length, greaterThan(1));

      await openSearch();
      final searchInputBounds = tester.getRect(input);
      final result = find.descendant(of: page, matching: find.text('正文第 2 段 · 岸线', findRichText: true));
      Future<void> openOldResult() async {
        await tester.scrollUntilVisible(
          result,
          120,
          scrollable: find.descendant(
            of: page,
            matching: find.byWidgetPredicate(
              (widget) => widget is Scrollable && widget.axisDirection == AxisDirection.down,
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(result);
        tester.view.resetViewInsets();
        await tester.pumpAndSettle();
      }

      await openOldResult();
      expect(runtime.highlightedMessageId, 'archive-1');
      expect(runtime.currentDraft, '尚未发送的草稿');
      expect(runtime.activeSessionId, current);
      expect(find.text('正文第 2 段 · 岸线').hitTestable(), findsOneWidget);
      expect(find.bySemanticsLabel('返回搜索结果'), findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(tester.getRect(input), searchInputBounds);
      final resultsFade = find.descendant(
        of: page,
        matching: find.byType(SliverFadeTransition),
      );
      expect(tester.widget<SliverFadeTransition>(resultsFade).opacity.value, 1.0);
      expect(chat, findsNothing);
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(input).controller?.text, '岸线');
      expect(find.text('12 条消息'), findsOneWidget);
      expect(result.hitTestable(), findsOneWidget);
      expect(find.byTooltip('上次查看'), findsOneWidget);
      final next = find.descendant(
        of: page,
        matching: find.text('正文第 3 段 · 岸线', findRichText: true),
      );
      await tester.ensureVisible(next);
      await tester.tap(next);
      await tester.pumpAndSettle();
      expect(runtime.highlightedMessageId, 'archive-2');
      await tester.tap(find.bySemanticsLabel('返回搜索结果'));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(input).controller?.text, '岸线');
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(page, findsNothing);
      expect(runtime.currentDraft, '尚未发送的草稿');
      for (final MapEntry(key: row, value: top) in readingRows.entries) {
        expect(tester.getTopLeft(row).dy, closeTo(top, 1));
      }

      await tester.tap(find.bySemanticsLabel('回到最新'));
      await tester.pumpAndSettle();
      expect(chatScroll().extentAfter, lessThan(2));
      final latest = find.text('已到达。').hitTestable();
      final latestTop = tester.getTopLeft(latest).dy;
      await openSearch();
      await openOldResult();
      expect(runtime.highlightedMessageId, 'archive-1');
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(chatScroll().extentAfter, lessThan(2));
      expect(tester.getTopLeft(latest).dy, closeTo(latestTop, 1));
      expect(find.bySemanticsLabel('回到最新'), findsNothing);

      await openSearch();
      await openOldResult();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      runtime.sendStreaming('搜索时收到的新记录');
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(runtime.messages.last.text, contains('搜索时收到的新记录'));
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(chatScroll().extentAfter, lessThan(2));
      expect(find.textContaining('已收到：「搜索时收到的新记录」').hitTestable(), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('切换会话后各自恢复查询、命中及草稿', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 820);
      addTearDown(tester.view.reset);
      final disk = OxPersistenceService(filePath: stateFilePath);
      final providers = OxAppProviders(persistence: disk);
      addTearDown(providers.dispose);
      const atlas = 'atlas';
      const clock = 'clock';
      disk.saveSync({
        'onboardingCompleted': true,
        'sessionId': atlas,
        'chatSessions': [
          for (final (id, title) in [(atlas, '地图档案'), (clock, '仪表记录')])
            OxChatSessionMeta(
              id: id, title: title, agentId: providers.currentAgentId, updatedAt: '',
            ).toJson(),
        ],
        'chatMessages': {
          atlas: [OxChatMessage(id: 'map', isUser: true, text: '地质图谱的页码').toJson()],
          clock: [OxChatMessage(id: 'time', isUser: true, text: '石英钟在走时').toJson()],
        },
        'chatDrafts': {atlas: '地图草稿', clock: '仪表草稿'},
      });
      await tester.pumpWidget(OxApp(persistence: disk, providers: providers));
      await tester.pumpAndSettle();
      final runtime = tester.widget<ChatWorkbenchPage>(find.byType(ChatWorkbenchPage)).runtime!;
      final page = find.byType(ChatFindPage);
      final input = find.descendant(of: page, matching: find.byType(TextField));

      Future<void> open() async {
        await tester.tap(find.bySemanticsLabel('更多操作'));
        await tester.pumpAndSettle();
        final action = find.text('查找聊天记录');
        await tester.ensureVisible(action);
        await tester.tap(action);
        await tester.pumpAndSettle();
      }

      Future<void> close() async {
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(page, findsNothing);
      }

      Future<void> type(String query) async {
        await tester.enterText(input, query);
        await tester.pump(const Duration(milliseconds: 180));
        await tester.pumpAndSettle();
      }

      void hasQuery(String query, String source) {
        expect(tester.widget<TextField>(input).controller!.text, query);
        expect(find.text('1 条消息'), findsOneWidget);
        expect(find.descendant(of: page, matching: find.text(source, findRichText: true)),
            findsOneWidget);
      }

      await open();
      await type('图谱');
      hasQuery('图谱', '地质图谱的页码');
      await close();
      runtime.switchSession(clock);
      await tester.pumpAndSettle();
      await open();
      expect(tester.widget<TextField>(input).controller!.text, isEmpty);
      await type('石英');
      hasQuery('石英', '石英钟在走时');
      await close();
      expect(runtime.currentDraft, '仪表草稿');
      runtime.switchSession(atlas);
      await tester.pumpAndSettle();
      await open();
      hasQuery('图谱', '地质图谱的页码');
      await type('');
      await close();
      expect(runtime.currentDraft, '地图草稿');
      runtime.switchSession(clock);
      await tester.pumpAndSettle();
      await open();
      hasQuery('石英', '石英钟在走时');
      await close();
      runtime.switchSession(atlas);
      await tester.pumpAndSettle();
      await open();
      expect(tester.widget<TextField>(input).controller!.text, isEmpty);
      await tester.pumpWidget(const SizedBox.shrink());
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));

    testWidgets('首装空态渲染、未配置单处错误反馈保留草稿、会话设置绑定真实已配置模型并落盘', (WidgetTester tester) async {
      final persistence = OxPersistenceService(filePath: stateFilePath);
      final providers = OxAppProviders(persistence: persistence);
      addTearDown(providers.dispose);
      await tester.pumpWidget(
        OxApp(persistence: persistence, providers: providers),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('稍后'));
      await tester.pumpAndSettle();
      // 1) 首装空态正确渲染
      expect(find.text('当前会话暂无消息'), findsOneWidget);

      // 2) 输入草稿并点击发送，校验未配置模型提示仅出现一处（无重复 Toast），且草稿保留
      final inputField = find.byType(TextField).first;
      await tester.enterText(inputField, '未配置密钥时的草稿内容');
      await tester.pump(const Duration(milliseconds: 350));

      await tester.tap(find.bySemanticsLabel('发送'));
      await tester.pumpAndSettle();

      expect(find.textContaining('尚未配置可用的服务商或模型'), findsOneWidget);
      final textFieldWidget = tester.widget<TextField>(inputField);
      expect(textFieldWidget.controller?.text, equals('未配置密钥时的草稿内容'));

      // 3) 配置真实服务商后，通过顶栏更多菜单进入会话设置页，仅显示已配置服务商的模型
      providers.upsertProvider(
        const OxProviderConfig(
          id: 'deepseek',
          name: 'DeepSeek',
          endpoint: 'https://api.deepseek.com/v1',
          models: <String>['deepseek-chat', 'deepseek-reasoner'],
          selectedModel: 'deepseek-chat',
          apiKey: 'sk-test-configured-key',
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.bySemanticsLabel('更多操作'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('会话设置'));
      await tester.pumpAndSettle();
      expect(find.byType(SessionSettingsPage), findsOneWidget);

      expect(find.text('deepseek-reasoner'), findsOneWidget);
      expect(find.text('gpt-6.2-astra'), findsNothing);
      await tester.tap(find.text('deepseek-reasoner'));
      await tester.pumpAndSettle();

      // 4) 校验持久化文件中准确写入实际所选 modelOverride
      final reloaded = OxPersistenceService(filePath: stateFilePath).loadSync();
      final savedSessions = reloaded['chatSessions'] as List<dynamic>;
      expect(savedSessions.first['modelOverride'], equals('deepseek-reasoner'));
    });

    testWidgets('桌面输入区用 Ctrl+Enter 提交当前草稿', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      try {
        final providers = OxAppProviders();
        addTearDown(providers.dispose);
        await tester.pumpWidget(OxApp(providers: providers));
        await tester.pumpAndSettle();
        final input = find.byType(TextField).first;
        await tester.enterText(input, '键盘发送示例');
        await tester.pump();
        expect(find.textContaining('尚未配置可用的服务商或模型'), findsNothing);
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pumpAndSettle();
        expect(find.textContaining('尚未配置可用的服务商或模型'), findsOneWidget);
        expect(tester.widget<TextField>(input).controller?.text, '键盘发送示例');
        await tester.pumpWidget(const SizedBox.shrink());
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });

    testWidgets('现有会话设置保存当前 Harness 的记忆授权', (tester) async {
      final persistence = OxPersistenceService(filePath: stateFilePath);
      final providers = OxAppProviders(persistence: persistence);
      providers.upsertAgent(const OxAgentSummary(
        id: 'test-agent',
        name: 'Test Agent',
        harness: 'codex',
        harnessEndpoint: 'http://127.0.0.1:8000',
      ));
      final runtime = OxChatRuntimeController(
        appProviders: providers,
        seedInitialDemo: false,
      )..createSession('Harness conversation', agentId: 'test-agent');
      addTearDown(() {
        runtime.dispose();
        providers.dispose();
      });
      await tester.pumpWidget(MaterialApp(
        home: SessionSettingsPage(providers: providers, runtime: runtime),
      ));
      expect(runtime.effectiveMemoryScope(runtime.activeSession), OxHarnessMemoryScope.off);
      final option = find.text('仅本会话');
      await tester.ensureVisible(option);
      await tester.tap(option);
      await tester.pumpAndSettle();
      expect(runtime.effectiveMemoryScope(runtime.activeSession), OxHarnessMemoryScope.session);
      final state = persistence.loadSync();
      final saved = (state['chatSessions'] as List).firstWhere(
        (session) => session['id'] == runtime.activeSessionId,
      );
      expect(saved['memoryScope'], 'session');
      expect(saved['memoryBinding'], isNotEmpty);
    });
  });
}
