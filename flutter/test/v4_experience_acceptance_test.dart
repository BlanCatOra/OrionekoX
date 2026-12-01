import 'package:orionekox/features/chat/chat_find_page.dart';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/app/ox_router.dart';
import 'package:orionekox/app/ox_shell.dart';
import 'package:orionekox/app/ox_v4_drawer.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/settings/ox_wireless_pairing.dart' show OxWirelessState;
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';
import 'package:orionekox/features/cross_platform/ox_v4_devices_page.dart';
import 'package:orionekox/features/life/ox_companion_page.dart';
import 'package:orionekox/features/life/ox_v4_apps_desk_page.dart';
import 'package:orionekox/features/search/search_page.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('v4 外壳与新装空态', () {
    testWidgets('新装冷启动无演示数据且仅以纯 OrionekoX 字标开启双栏抽屉', (tester) async {
      tester.view.physicalSize = const Size(1170, 2532);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final router = OxRouter();
      final providers = OxAppProviders();

      await tester.pumpWidget(
        MaterialApp(
          home: OxShell(router: router, providers: providers),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('OrionekoX'), findsOneWidget);
      expect(find.byIcon(Icons.menu), findsNothing);
      expect(providers.homeAppsStore.apps, isEmpty);
      expect(providers.wirelessPairing.hasTarget, isFalse);
      expect(find.textContaining('nas.local'), findsNothing);

      // 点按字标展开双栏抽屉
      await tester.tap(find.text('OrionekoX'));
      await tester.pumpAndSettle();
      expect(find.byType(OxV4DrawerPanel), findsOneWidget);
      expect(find.text('Ox 助手'), findsOneWidget);
      expect(find.text('近期对话'), findsOneWidget);

      // 点击新建对话自动关闭抽屉且不强弹输入法
      await tester.tap(find.text('新建对话'));
      await tester.pumpAndSettle();
      expect(find.byType(OxV4DrawerPanel), findsNothing);

      final inputField = tester.widget<TextField>(
        find.descendant(
          of: find.byType(ChatWorkbenchPage),
          matching: find.byType(TextField),
        ),
      );
      expect(inputField.focusNode?.hasFocus, isFalse);

      await tester.pumpWidget(const SizedBox.shrink());
      router.dispose();
      providers.dispose();
    });

    testWidgets('全局搜索进入另一长会话并定位未挂载的消息', (tester) async {
      final router = OxRouter();
      final providers = OxAppProviders()
        ..updateMotion(const OxMotionConfig(reduceMotion: true));
      addTearDown(router.dispose);
      addTearDown(providers.dispose);
      await tester.pumpWidget(
        MaterialApp(home: OxShell(router: router, providers: providers)),
      );
      await tester.pumpAndSettle();
      final chat = tester.widget<ChatWorkbenchPage>(find.byType(ChatWorkbenchPage));
      final runtime = chat.runtime!;
      runtime.createSession('异高消息', agentId: 'ox');
      final targetSession = runtime.activeSessionId;
      const phrase = '搜索准确定位验收';
      for (var i = 0; i < 90; i++) {
        runtime.messages.add(OxChatMessage(
          id: 'search-$i',
          isUser: true,
          text: i == 20
              ? phrase
              : List.filled(i.isEven ? 2 : 11, '普通条目 $i').join('\n'),
        ));
      }
      runtime.createSession('当前会话', agentId: 'ox');
      await tester.pumpAndSettle();

      router.pushSubRoute(OxSubRouteId.search);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.descendant(of: find.byType(SearchPage), matching: find.byType(TextField)),
        phrase,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.descendant(
        of: find.byType(SearchPage),
        matching: find.text('异高消息'),
      ).first);
      await tester.pumpAndSettle();

      expect(runtime.activeSessionId, targetSession);
      expect(runtime.highlightedMessageId, 'search-20');
      expect(find.text(phrase).hitTestable(), findsOneWidget);
      final list = find.descendant(
        of: find.byType(ChatWorkbenchPage),
        matching: find.byType(Scrollable),
      ).first;
      tester.state<ScrollableState>(list).position.jumpTo(-360);
      await tester.pumpAndSettle();
      expect(find.textContaining('普通条目 19').hitTestable(), findsOneWidget);
      await tester.tap(
        find.byKey(const ValueKey<String>('chat_scroll_to_latest_fab')),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('普通条目 89').hitTestable(), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('终端打开期间收到流式回复，返回时仍定位原工具卡', (tester) async {
      tester.view.physicalSize = const Size(1170, 2532);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final router = OxRouter();
      final providers = OxAppProviders();

      await tester.pumpWidget(
        MaterialApp(
          home: OxShell(router: router, providers: providers),
        ),
      );
      await tester.pumpAndSettle();

      final chatPage = tester.widget<ChatWorkbenchPage>(
        find.byType(ChatWorkbenchPage),
      );
      final runtime = chatPage.runtime!;
      for (var i = 0; i < 8; i++) {
        runtime.messages.add(
          OxChatMessage(
            id: 'm_pad_$i',
            isUser: i.isEven,
            text: '历史段落记录条目 $i，用于验证长列表滚动保持与原位回跳表现。',
          ),
        );
      }
      runtime.messages.add(
        OxChatMessage(
          id: 'm_tool_origin',
          isUser: false,
          text: '**快照检查已完成。**\n\n| 本地快照 | 4 个文件 · 64.2 KB |\n| 目标节点 | `host-a` · 待同步 |',
          toolChain: const <OxToolCallTrace>[
            OxToolCallTrace(
              id: 'tc_origin_1',
              toolName: 'shell_exec',
              argsSummary: '{"command":"pwd"}',
              outputSummary: 'ok',
              durationMs: 18,
              success: true,
              outcome: OxToolCallOutcome.success,
            ),
          ],
        ),
      );
      runtime.notifyListeners();
      await tester.pumpAndSettle();

      final scrollableFinder = find.descendant(
        of: find.byType(ChatWorkbenchPage),
        matching: find.byType(Scrollable),
      );
      await tester.scrollUntilVisible(
        find.byTooltip('打开终端'),
        220,
        scrollable: scrollableFinder.first,
      );
      await tester.pumpAndSettle();

      final scrollState = tester.state<ScrollableState>(scrollableFinder.first);
      await tester.tap(find.text('执行终端命令'));
      await tester.pumpAndSettle();
      expect(find.text('执行结果'), findsOneWidget);
      scrollState.position.jumpTo(scrollState.position.maxScrollExtent);
      await tester.pumpAndSettle();
      final offsetBefore = scrollState.position.pixels;
      final originalCard = find.byTooltip('打开终端');
      final cardTop = tester.getTopLeft(originalCard).dy;
      expect(offsetBefore, greaterThan(50));

      await tester.tap(originalCard);
      await tester.pumpAndSettle();

      expect(router.activeSubEntry?.subRoute, OxSubRouteId.terminal);
      expect(find.text('‹ 对话'), findsOneWidget);
      expect(find.text('‹ 回到工具卡'), findsOneWidget);

      runtime.phase = OxStreamPhase.streaming;
      runtime.streamingSessionId = runtime.activeSessionId;
      final preceding = runtime.messages.firstWhere((m) => m.id == 'm_pad_7');
      preceding.text += '\n\n迟到的详情。\n\n该段落更新了页面高度。';
      preceding.rawMarkdown = preceding.text;
      runtime.messages.add(
        OxChatMessage(
          id: 'm_background_reply',
          isUser: false,
          text: List.generate(32, (i) => '后台回复第 $i 行').join('\n\n'),
          deliveryState: 'streaming',
        ),
      );
      runtime.notifyListeners();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      // 点击浮动「‹ 回到工具卡」回到原对话并保持滚动位置与高亮态
      await tester.tap(find.text('‹ 回到工具卡'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(router.activeSubEntry, isNull);
      expect(runtime.highlightedMessageId, 'm_tool_origin');
      expect(tester.getTopLeft(originalCard).dy, closeTo(cardTop, 1.0));
      expect(find.text('执行结果'), findsOneWidget);
      final restored = scrollState.position.pixels;
      expect(restored, greaterThan(offsetBefore));
      runtime.notifyListeners();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(scrollState.position.pixels, closeTo(restored, 1.0));

      runtime.phase = OxStreamPhase.idle;
      runtime.streamingSessionId = null;
      runtime.messages.last.deliveryState = 'sent';
      runtime.notifyListeners();
      await tester.pumpAndSettle();
      await tester.tap(originalCard);
      await tester.pumpAndSettle();
      expect(router.activeSubEntry?.subRoute, OxSubRouteId.terminal);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(router.activeSubEntry, isNull);
      expect(tester.getTopLeft(originalCard).dy, closeTo(cardTop, 1.0));
      expect(find.text('执行结果'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      router.dispose();
      providers.dispose();
    });

    testWidgets('会话内搜索反复打开同一条消息都能定位', (tester) async {
      final providers = OxAppProviders();
      final runtime = OxChatRuntimeController(
        appProviders: providers,
        seedInitialDemo: false,
      );
      addTearDown(providers.dispose);
      addTearDown(runtime.dispose);
      const phrase = '定位会话内的消息';
      for (var i = 0; i < 40; i++) {
        runtime.messages.add(OxChatMessage(
          id: 'local-search-$i',
          isUser: true,
          text: i == 8 ? phrase : List.filled(i.isEven ? 2 : 8, '消息 $i').join('\n'),
        ));
      }
      await tester.pumpWidget(
        MaterialApp(
          home: OxThemeHost(
            controller: providers.themeController,
            child: ChatWorkbenchPage(providers: providers, runtime: runtime),
          ),
        ),
      );
      await tester.pumpAndSettle();
      for (var attempt = 0; attempt < 2; attempt++) {
        await tester.tap(find.text('搜索'));
        await tester.pumpAndSettle();
        final page = find.byType(ChatFindPage);
        await tester.enterText(find.descendant(of: page, matching: find.byType(TextField)), phrase);
        await tester.pump(const Duration(milliseconds: 180));
        await tester.pumpAndSettle();
        final results = find.descendant(of: page, matching: find.byType(SliverList));
        await tester.tap(find.descendant(of: results, matching: find.text(phrase, findRichText: true)));
        await tester.pumpAndSettle();
        expect(find.text(phrase).hitTestable(), findsOneWidget);
        final list = find.byType(Scrollable).first;
        tester.state<ScrollableState>(list).position.jumpTo(720);
        await tester.pumpAndSettle();
      }
      await tester.pumpWidget(const SizedBox.shrink());
    });
  });

  group('对话胶囊输入栏与纸墨 Markdown', () {
    testWidgets('内联模式变形、玻璃上下文托盘、代码块与双栏细线表正常交互', (tester) async {
      final providers = OxAppProviders();
      final runtime = OxChatRuntimeController(
        appProviders: providers,
        seedInitialDemo: false,
      );

      runtime.messages.add(
        OxChatMessage(
          id: 'md_1',
          isUser: false,
          text: '**校验摘要**\n\n```sh\nrsync -az ./snap backup:/srv\n```\n\n| 本地快照 | 4 个文件 |\n| 校验状态 | `sha256` 一致 |',
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: OxThemeHost(
            controller: providers.themeController,
            child: ChatWorkbenchPage(
              providers: providers,
              runtime: runtime,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('本地快照'), findsOneWidget);
      expect(find.text('复制'), findsOneWidget);
      // 精简胶囊输入栏：直连附件入口，不再包含对话/命令/审阅切换与弹窗托盘
      expect(find.bySemanticsLabel(RegExp(r'^添加附件')), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp(r'^切换输入模式')), findsNothing);
      expect(find.bySemanticsLabel(RegExp(r'^展开输入工具')), findsNothing);

      await tester.pumpWidget(const SizedBox.shrink());
      runtime.dispose();
      providers.dispose();
    });
  });

  group('应用桌面网格与陪伴', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('ox_v4_desk_');
    });

    tearDown(() async {
      if (tempDir.existsSync()) {
        await tempDir.delete(recursive: true);
      }
    });

    testWidgets('添加预设、取消回滚、保存持久化与打开陪伴', (tester) async {
      final persistence = OxPersistenceService(
        filePath: '${tempDir.path}/state.json',
      );
      final providers = OxAppProviders(persistence: persistence);

      await tester.pumpWidget(
        MaterialApp(
          home: OxThemeHost(
            controller: providers.themeController,
            child: Scaffold(
              body: OxV4AppsDeskPage(
                providers: providers,
                initialDate: DateTime(2026, 11, 18),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('尚未添加桌面应用'), findsOneWidget);

      final addApp = find.bySemanticsLabel(RegExp(r'^添加桌面应用'));
      final editApps = find.bySemanticsLabel('编辑桌面应用');
      final cancelLayout = find.bySemanticsLabel('取消编辑并恢复布局');
      final saveLayout = find.bySemanticsLabel('保存应用布局');

      await tester.tap(addApp);
      await tester.pumpAndSettle();
      await tester.tap(find.text('+ 倒数日'));
      await tester.pumpAndSettle();

      await tester.tap(addApp);
      await tester.pumpAndSettle();
      await tester.tap(find.text('+ 待办'));
      await tester.pumpAndSettle();

      await tester.tap(addApp);
      await tester.pumpAndSettle();
      await tester.tap(find.text('+ 陪伴'));
      await tester.pumpAndSettle();
      expect(find.byType(OxCompanionPage), findsOneWidget);
      expect(find.byType(OxCompanionPortrait), findsOneWidget);
      expect(find.bySemanticsLabel('陪伴设置'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('返回'));
      await tester.pumpAndSettle();
      expect(providers.homeAppsStore.apps.length, 3);

      await tester.tap(editApps);
      await tester.pumpAndSettle();
      expect(cancelLayout, findsOneWidget);
      expect(saveLayout, findsOneWidget);
      expect(addApp, findsOneWidget);

      await tester.tap(addApp);
      await tester.pumpAndSettle();
      await tester.tap(find.text('+ 天气'));
      await tester.pumpAndSettle();
      expect(providers.homeAppsStore.apps.length, 4);

      // 编辑态碰撞换位后点击取消，顺序应完整回滚
      final firstIdBefore = providers.homeAppsStore.apps.first.id;
      providers.homeAppsStore.moveTo(from: 0, to: 2);
      await tester.pumpAndSettle();
      expect(providers.homeAppsStore.apps.first.id, isNot(firstIdBefore));

      await tester.tap(cancelLayout);
      await tester.pumpAndSettle();
      expect(providers.homeAppsStore.apps.length, 3);
      expect(providers.homeAppsStore.apps.first.id, firstIdBefore);

      // 再次进入编辑态换位并保存，验证重启后顺序持久化
      await tester.tap(editApps);
      await tester.pumpAndSettle();
      providers.homeAppsStore.moveTo(from: 0, to: 1);
      await tester.tap(saveLayout);
      await tester.pumpAndSettle();
      final savedOrder = providers.homeAppsStore.apps.map((a) => a.id).toList();

      final openCompanion = find.bySemanticsLabel(RegExp('打开陪伴'));
      expect(openCompanion, findsOneWidget);
      await tester.ensureVisible(openCompanion);
      await tester.tap(openCompanion);
      await tester.pumpAndSettle();
      expect(find.byType(OxCompanionPortrait), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('返回'));
      await tester.pumpAndSettle();
      expect(find.byType(OxV4AppsDeskPage), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      providers.dispose();

      final restored = OxAppProviders(persistence: persistence)..restoreFromDisk();
      expect(restored.homeAppsStore.apps.map((a) => a.id).toList(), savedOrder);
      restored.dispose();
    });
  });

  group('设备 6 位配对码与真实校验反馈', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('ox_v4_pair_');
    });

    tearDown(() async {
      if (tempDir.existsSync()) {
        await tempDir.delete(recursive: true);
      }
    });

    testWidgets('整串粘贴、失败保留微震、成功保存且不落盘明文配对码', (tester) async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.getData') {
          return <String, dynamic>{'text': '482916'};
        }
        return null;
      });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, null);
      });

      final persistence = OxPersistenceService(
        filePath: '${tempDir.path}/state.json',
      );
      final providers = OxAppProviders(persistence: persistence);

      var shouldSucceed = false;
      await tester.pumpWidget(
        MaterialApp(
          home: OxThemeHost(
            controller: providers.themeController,
            child: Scaffold(
              body: OxV4DevicesPage(
                providers: providers,
                initialPairMode: true,
                verifier: ({
                  required String host,
                  required int port,
                  required String code,
                }) async {
                  expect(code, '482916');
                  if (!shouldSucceed) {
                    return const OxPairVerifyResult(
                      ok: false,
                      message: '配对端口拒绝握手，请核对 6 位验证码。',
                    );
                  }
                  return OxPairVerifyResult(
                    ok: true,
                    message: '已与 $host:$port 完成配对校验。',
                  );
                },
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).first, '192.0.2.10:37129');
      await tester.tap(find.text('从剪贴板粘贴'));
      await tester.pumpAndSettle();

      // 首次校验失败：保留已输入数字并展示真实错误原因
      await tester.tap(find.text('验证'));
      await tester.pumpAndSettle();
      expect(find.textContaining('配对端口拒绝握手'), findsOneWidget);
      expect(providers.wirelessPairing.hasTarget, isFalse);

      // 校验通过：更新目标主机且磁盘 JSON 不含明文验证码
      shouldSucceed = true;
      await tester.tap(find.text('验证'));
      await tester.pumpAndSettle();
      expect(providers.wirelessPairing.target, '192.0.2.10:37129');
      expect(providers.wirelessPairing.state, OxWirelessState.paired);

      final files = tempDir.listSync().whereType<File>();
      for (final f in files) {
        expect(f.readAsStringSync().contains('482916'), isFalse);
      }

      await tester.pumpWidget(const SizedBox.shrink());
      providers.dispose();
    });
  });

  group('窄屏大字、减弱动效与独立页面壁纸', () {
    testWidgets('360dp 宽度、1.35x 字号与减弱动效下全部 v4 视图零溢出', (tester) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final router = OxRouter();
      final providers = OxAppProviders()
        ..updateFontScale(1.35)
        ..updateMotion(
          const OxMotionConfig(enabled: true, reduceMotion: true),
        )
        ..updatePageBackgroundIntensity('apps', 0.45);

      expect(providers.effectiveBackgroundIntensity('chat'), closeTo(1.0, 0.01));
      expect(providers.effectiveBackgroundIntensity('apps'), closeTo(0.45, 0.01));

      await tester.pumpWidget(
        MaterialApp(
          home: OxShell(router: router, providers: providers),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // 侧滑面板
      await tester.tap(find.text('OrionekoX'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // 应用桌面
      await tester.tap(find.text('应用'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // 终端页
      await tester.tap(find.text('OrionekoX'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('终端'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // 设备页与深空主题切换
      providers.themeController.select(OxThemeVariant.obsidianGlass);
      await tester.pumpAndSettle();
      await tester.tap(find.text('OrionekoX'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('设备'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
      router.dispose();
      providers.dispose();
    });
  });
}
