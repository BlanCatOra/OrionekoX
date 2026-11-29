import 'dart:async' show unawaited;
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/app/ox_router.dart';
import 'package:orionekox/app/ox_shell.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/phone_display/ox_phone_display_service.dart';
import 'package:orionekox/core/widgets/ox_list_tile.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_switch.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';
import 'package:orionekox/features/phone_display/ox_phone_display_page.dart';

void main() {
  testWidgets('预览以 Agent 名称跟随手势，取消和接管会清除光标', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 900);
    addTearDown(tester.view.reset);
    final providers = OxAppProviders()
      ..upsertAgent(const OxAgentSummary(id: 'reader', name: '绘图助手'))
      ..updateMotion(const OxMotionConfig(reduceMotion: true));
    addTearDown(providers.dispose);
    const service = OxPhoneDisplayService();
    final messenger = tester.binding.defaultBinaryMessenger;
    var agentOwns = true;
    final pixel = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAACklEQVR4nGMAAQAABQABDQottAAAAABJRU5ErkJggg==',
    );
    Map<String, Object?> status() => {
      'supported': true,
      'connection': 'ready',
      'session': {
        'id': 'markers',
        'displayId': 9,
        'width': 720,
        'height': 1280,
        'label': '画板',
        'owner': agentOwns ? 'agent' : 'user',
        'agentId': agentOwns ? 'reader' : null,
        'chatSessionId': agentOwns ? 'authorized' : null,
        'controlEpoch': agentOwns ? 7 : 8,
        'foregroundEpoch': 3,
      },
    };
    messenger.setMockMethodCallHandler(service.channel, (call) async {
      switch (call.method) {
        case 'status':
          return status();
        case 'capture':
          return pixel;
        case 'setOwner':
          agentOwns = false;
          return status();
        default:
          fail('未预期的副屏调用 ${call.method}');
      }
    });
    service.setPreviewRequestHandler(() {});
    addTearDown(() {
      messenger.setMockMethodCallHandler(service.channel, null);
      service.setPreviewRequestHandler(null);
    });
    Future<void> gesture(
      int foreground, {
      int id = 1,
      String phase = 'active',
      List<double> points = const [.3, .4, .7, .6],
    }) async {
      await messenger.handlePlatformMessage(
        service.channel.name,
        const StandardMethodCodec().encodeMethodCall(
          MethodCall('agentGesture', {
            'sessionId': 'markers',
            'controlEpoch': 7,
            'foregroundEpoch': foreground,
            'operationId': id,
            'kind': 'pinch',
            'phase': phase,
            'points': points,
          }),
        ),
        (_) {},
      );
      await tester.pump();
    }

    await tester.pumpWidget(
      MaterialApp(
        home: OxThemeHost(
          controller: providers.themeController,
          child: OxPhoneDisplayPage(providers: providers),
        ),
      ),
    );
    await tester.pumpAndSettle();
    for (var i = 0; i < 20 && find.byType(RawImage).evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 15)),
      );
      await tester.pump(const Duration(milliseconds: 32));
    }
    expect(find.byType(RawImage), findsOneWidget);
    final marker = find.bySemanticsLabel('绘图助手 双指缩放副屏');
    await gesture(2);
    expect(marker, findsNothing);
    await gesture(3);
    expect(marker, findsOneWidget);
    expect(find.text('绘图助手'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 670));
    expect(marker, findsOneWidget);
    await gesture(3, phase: 'completed', points: [.23, .31, .72, .69]);
    await tester.pump(const Duration(milliseconds: 670));
    await tester.pump();
    expect(marker, findsNothing);

    await tester.tap(find.byTooltip('全屏预览副屏'));
    await tester.pumpAndSettle();
    await gesture(3, id: 2, points: [.16, .33]);
    expect(marker, findsOneWidget);
    await gesture(3, id: 2, phase: 'cancelled', points: []);
    expect(marker, findsNothing);
    await gesture(3, id: 3);
    expect(marker, findsOneWidget);
    await tester.tap(find.text('我来接管'));
    await tester.pumpAndSettle();
    await gesture(3, id: 3);
    expect(marker, findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final standalone in [false, true]) {
    testWidgets('全屏预览映射触点并收起到控制页 · 独立路由 $standalone', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 900);
      addTearDown(tester.view.reset);
      const channel = MethodChannel(OxPhoneDisplayService.channelName);
      final pixel = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAACklEQVR4nGMAAQAABQABDQottAAAAABJRU5ErkJggg==',
      );
      final taps = <Map<Object?, Object?>>[];
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        switch (call.method) {
          case 'status':
            return {
              'supported': true,
              'connection': 'ready',
              'textInputAvailable': true,
              'session': {
                'id': 'preview-display',
                'displayId': 9,
                'width': 720,
                'height': 1280,
                'label': '画板',
                'owner': 'user',
                'controlEpoch': 4,
                'foregroundEpoch': 7,
              },
            };
          case 'capture':
            return pixel;
          case 'tap':
            taps.add(Map.of(call.arguments as Map));
            return null;
          default:
            fail('未预期的副屏调用 ${call.method}');
        }
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final providers = OxAppProviders()
        ..updateMotion(const OxMotionConfig(reduceMotion: true));
      final router = OxRouter();
      addTearDown(providers.dispose);
      addTearDown(router.dispose);
      final navigation = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: navigation,
          home: standalone
              ? const SizedBox.expand()
              : OxShell(router: router, providers: providers),
        ),
      );
      if (standalone) {
        unawaited(
          navigation.currentState!.push(
            OxSwipeBackRoute<void>(
              builder: (_) => OxThemeHost(
                controller: providers.themeController,
                child: OxPhoneDisplayPage(providers: providers),
              ),
            ),
          ),
        );
      } else {
        router.pushSubRoute(OxSubRouteId.phoneDisplay);
      }
      await tester.pumpAndSettle();
      final image = find.byType(RawImage);
      for (var i = 0; i < 20 && image.evaluate().isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 15)),
        );
        await tester.pump(const Duration(milliseconds: 32));
      }
      final normal = tester.getRect(image);
      final open = find.byTooltip('全屏预览副屏');
      await tester.tap(open);
      await tester.pumpAndSettle();
      expect(open, findsNothing);
      final expanded = tester.getRect(image);
      expect(expanded.height, greaterThan(normal.height));
      expect(expanded.width / expanded.height, closeTo(720 / 1280, .001));
      await tester.tapAt(
        Offset(
          expanded.left + expanded.width * .73,
          expanded.top + expanded.height * .81,
        ),
      );
      await tester.pumpAndSettle();
      expect(taps.single, {
        'sessionId': 'preview-display',
        'controlEpoch': 4,
        'foregroundEpoch': 7,
        'x': closeTo(.73, .002),
        'y': closeTo(.81, .002),
      });

      if (standalone) {
        await tester.dragFrom(const Offset(2, 390), const Offset(300, 0));
      } else {
        await tester.binding.handlePopRoute();
      }
      await tester.pumpAndSettle();
      expect(open, findsOneWidget);
      expect(tester.getRect(image), normal);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('聊天菜单可打开副屏并切回授权对话', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 900);
    addTearDown(tester.view.reset);
    const channel = MethodChannel(OxPhoneDisplayService.channelName);
    final providers = OxAppProviders()
      ..updateMotion(const OxMotionConfig(reduceMotion: true));
    final router = OxRouter();
    addTearDown(router.dispose);
    addTearDown(providers.dispose);
    late String authorized;
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'capture') return null;
      expect(call.method, 'status');
      return {
        'supported': true,
        'connection': 'ready',
        'session': {
          'id': 'screen-from-chat',
          'displayId': 9,
          'width': 720,
          'height': 1280,
          'label': '记事',
          'owner': 'agent',
          'agentId': 'ox',
          'chatSessionId': authorized,
          'controlEpoch': 4,
        },
      };
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(
      MaterialApp(
        home: OxShell(router: router, providers: providers),
      ),
    );
    await tester.pumpAndSettle();
    final chat = tester
        .widget<ChatWorkbenchPage>(find.byType(ChatWorkbenchPage))
        .runtime!;
    chat.createSession('副屏原对话', agentId: 'ox');
    authorized = chat.activeSessionId;
    chat.createSession('另一对话', agentId: 'ox');
    await tester.pumpAndSettle();

    await tester.tap(find.bySemanticsLabel('更多操作'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('手机副屏'));
    await tester.pumpAndSettle();
    expect(router.activeSubEntry?.subRoute, OxSubRouteId.phoneDisplay);
    expect(find.text('已授权「副屏原对话」'), findsOneWidget);
    await tester.tap(find.text('回到授权对话'));
    await tester.pumpAndSettle();
    expect(router.hasSubRoute, isFalse);
    expect(chat.activeSessionId, authorized);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('副屏返回后采用实际应用，任务结束后仍可在原副屏打开应用', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 900);
    addTearDown(tester.view.reset);
    const channel = MethodChannel(OxPhoneDisplayService.channelName);
    const note = 'sample.notes/.Main';
    const board = 'sample.board/.Main';
    String? component = board;
    var foreground = 8;
    final keys = <Object?>[];
    final switches = <Object?>[];
    Map<String, Object?> status() => {
      'supported': true,
      'connection': 'ready',
      'switchAppAvailable': true,
      'textInputAvailable': component != null,
      'session': {
        'id': 'display-back',
        'displayId': 15,
        'width': 720,
        'height': 1280,
        'label': switch (component) {
          note => '记事',
          board => '画板',
          _ => '未打开应用',
        },
        'owner': 'user',
        'controlEpoch': 5,
        'foregroundEpoch': foreground,
        'component': component,
        'hasForegroundApp': component != null,
      },
    };
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'status':
          return status();
        case 'capture':
          return null;
        case 'pressBack':
          component = component == board ? note : null;
          foreground++;
          return null;
        case 'pressKey':
          keys.add(call.arguments);
          return null;
        case 'listApps':
          return [
            {'component': board, 'label': '画板'},
          ];
        case 'switchApp':
          switches.add(call.arguments);
          component = board;
          foreground++;
          return status();
        default:
          fail('未预期的副屏调用 ${call.method}');
      }
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final providers = OxAppProviders();
    addTearDown(providers.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: OxThemeHost(
          controller: providers.themeController,
          child: OxPhoneDisplayPage(providers: providers),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final back = find.byTooltip('副屏返回');
    expect(find.text('画板'), findsOneWidget);
    await tester.tap(back);
    await tester.pumpAndSettle();
    expect(find.text('记事'), findsOneWidget);
    expect(find.text('画板'), findsNothing);

    final enter = find.byTooltip('回车');
    await tester.ensureVisible(enter);
    await tester.tap(enter);
    await tester.pumpAndSettle();
    expect(keys.single, {
      'sessionId': 'display-back',
      'controlEpoch': 5,
      'foregroundEpoch': 9,
      'key': 'enter',
    });
    await tester.ensureVisible(back);
    await tester.tap(back);
    await tester.pumpAndSettle();
    expect(find.text('未打开应用'), findsOneWidget);
    expect(enter, findsNothing);
    expect(find.byTooltip('切换为横屏'), findsNothing);
    await tester.tap(find.text('选择应用'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('画板'));
    await tester.pumpAndSettle();
    expect(switches.single, {
      'sessionId': 'display-back',
      'controlEpoch': 5,
      'component': board,
    });
    expect(find.text('画板'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('授权面板显示当前对话，切换中可回到授权对话或接管', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 760);
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    const channel = MethodChannel(OxPhoneDisplayService.channelName);
    final providers = OxAppProviders()..ensureBuiltinTools();
    addTearDown(providers.dispose);
    final chat = OxChatRuntimeController(
      appProviders: providers,
      seedInitialDemo: false,
    );
    addTearDown(chat.dispose);
    final agent = providers.currentAgentId;
    final otherConversation = chat.activeSessionId;
    chat.createSession('授权测试对话', agentId: agent);
    final authorized = (agentId: agent, sessionId: chat.activeSessionId);
    var agentOwns = false;
    var epoch = 5;
    String? grantedConversation;
    OxPhoneDisplayConversation? openedConversation;
    final requests = <Object?>[];
    Map<String, Object?> status() => {
      'supported': true,
      'connection': 'ready',
      'switchAppAvailable': true,
      'session': {
        'id': 'phone-screen',
        'displayId': 9,
        'width': 720,
        'height': 1280,
        'label': '画板',
        'component': 'sample.album/.Main',
        'owner': agentOwns ? 'agent' : 'user',
        'controlEpoch': epoch,
        'ownerEpoch': agentOwns ? 6 : epoch,
        'changing': agentOwns,
        if (agentOwns) 'agentId': agent,
        if (agentOwns) 'chatSessionId': grantedConversation,
        'openedApps': [
          {'id': '1', 'label': '记事', 'component': 'sample.notes/.Main'},
          {'id': '2', 'label': '画板', 'component': 'sample.album/.Main'},
        ],
      },
    };
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'status':
          return status();
        case 'capture':
          return null;
        case 'setOwner':
          requests.add(call.arguments);
          final args = call.arguments as Map;
          agentOwns = args['owner'] == 'agent';
          grantedConversation = args['chatSessionId'] as String?;
          epoch = agentOwns ? 7 : 9;
          return status();
        default:
          fail('未预期的副屏调用 ${call.method}');
      }
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(
      MaterialApp(
        home: OxThemeHost(
          controller: providers.themeController,
          child: OxPhoneDisplayPage(
            providers: providers,
            chat: chat,
            onOpenConversation: (conversation) =>
                openedConversation = conversation,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('授权当前对话'));
    await tester.pumpAndSettle();
    expect(find.textContaining('授权测试对话'), findsOneWidget);
    chat.switchSession(otherConversation);
    await tester.tap(find.text('授权'));
    await tester.pumpAndSettle();
    expect(requests, isEmpty);
    chat.switchSession(authorized.sessionId);
    await tester.tap(find.text('授权当前对话'));
    await tester.pumpAndSettle();
    final scopeSwitch = find.byType(OxSwitch);
    expect(tester.widget<OxSwitch>(scopeSwitch).value, isFalse);
    expect(find.text('记事、画板'), findsOneWidget);
    await tester.tap(scopeSwitch);
    await tester.pumpAndSettle();
    await tester.tap(find.text('授权'));
    await tester.pumpAndSettle();
    expect(find.text('正在切换副屏应用'), findsOneWidget);
    expect(find.text('已授权「授权测试对话」'), findsOneWidget);
    chat.switchSession(otherConversation);
    final returnToChat = find.text('回到授权对话');
    await tester.ensureVisible(returnToChat);
    await tester.tap(returnToChat);
    expect(openedConversation, authorized);
    await tester.tap(find.text('我来接管'));
    await tester.pumpAndSettle();
    expect(requests, [
      {
        'sessionId': 'phone-screen',
        'controlEpoch': 5,
        'agentId': agent,
        'chatSessionId': authorized.sessionId,
        'owner': 'agent',
        'allowAppSwitch': true,
      },
      {'sessionId': 'phone-screen', 'controlEpoch': 6, 'owner': 'user'},
    ]);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('副屏应用列表选中当前项，切换沿用会话并使用新控制代次', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 760);
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    const channel = MethodChannel(OxPhoneDisplayService.channelName);
    const note = 'sample.notes/.Main';
    const album = 'sample.album/.Gallery';
    var component = note;
    var epoch = 5;
    var agentOwns = false;
    final switches = <Map<Object?, Object?>>[];
    Map<String, Object?> snapshot() => {
      'supported': true,
      'connection': 'ready',
      'switchAppAvailable': true,
      'session': {
        'id': 'phone-screen',
        'displayId': 9,
        'width': 720,
        'height': 1280,
        'owner': agentOwns ? 'agent' : 'user',
        if (agentOwns) 'agentId': 'reader',
        'controlEpoch': epoch,
        'component': component,
        'label': component == note ? '记事' : '相册',
      },
    };

    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'status':
          return snapshot();
        case 'capture':
          return null;
        case 'listApps':
          return [
            {'component': album, 'label': '相册'},
            {'component': note, 'label': '记事'},
          ];
        case 'switchApp':
          final args = Map<Object?, Object?>.from(call.arguments as Map);
          switches.add(args);
          component = args['component']! as String;
          epoch++;
          return snapshot();
        default:
          fail('未预期的副屏调用 ${call.method}');
      }
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final providers = OxAppProviders();
    addTearDown(providers.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: OxThemeHost(
          controller: providers.themeController,
          child: OxPhoneDisplayPage(providers: providers),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final switchButton = find.byTooltip('切换副屏应用');
    Future<void> choose(String current, String next) async {
      await tester.tap(switchButton);
      await tester.pumpAndSettle();
      final rows = tester.widgetList<OxListTile>(find.byType(OxListTile));
      expect(rows.where((tile) => tile.selected).single.title, current);
      await tester.tap(find.text(next).last);
      await tester.pumpAndSettle();
      expect(find.text(next), findsOneWidget);
      expect(find.text(current), findsNothing);
    }

    await choose('记事', '相册');
    await choose('相册', '记事');
    expect(switches, [
      {'sessionId': 'phone-screen', 'controlEpoch': 5, 'component': album},
      {'sessionId': 'phone-screen', 'controlEpoch': 6, 'component': note},
    ]);
    agentOwns = true;
    epoch++;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(switchButton, findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('预览双指只发一次缩放，取消和第三根手指不触发操作', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 810);
    addTearDown(tester.view.reset);
    const channel = MethodChannel(OxPhoneDisplayService.channelName);
    final pixel = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAACklEQVR4nGMAAQAABQABDQottAAAAABJRU5ErkJggg==',
    );
    final inputs = <MethodCall>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'status':
          return {
            'supported': true,
            'connection': 'ready',
            'session': {
              'id': 'display-1',
              'displayId': 9,
              'width': 720,
              'height': 1280,
              'owner': 'user',
              'controlEpoch': 4,
              'foregroundEpoch': 7,
              'label': '照片',
            },
          };
        case 'capture':
          return pixel;
        default:
          inputs.add(call);
          return null;
      }
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final providers = OxAppProviders();
    addTearDown(providers.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: OxThemeHost(
          controller: providers.themeController,
          child: OxPhoneDisplayPage(providers: providers),
        ),
      ),
    );
    final preview = find.byType(RawImage);
    for (var i = 0; i < 20 && preview.evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 15)),
      );
      await tester.pump(const Duration(milliseconds: 32));
    }
    final bounds = tester.getRect(preview);
    Offset point(double x) =>
        Offset(bounds.left + bounds.width * x, bounds.center.dy);
    Future<void> pinch({bool cancel = false, bool third = false}) async {
      final one = await tester.startGesture(point(.4));
      final two = await tester.startGesture(point(.6));
      final extra = third ? await tester.startGesture(point(.5)) : null;
      await one.moveTo(point(.25));
      await two.moveTo(point(.75));
      await tester.pump(const Duration(milliseconds: 28));
      if (cancel) {
        await one.cancel();
      } else {
        await one.up();
      }
      await two.up();
      await extra?.up();
      await tester.pumpAndSettle();
    }

    await pinch();
    final sent = inputs.single.arguments as Map;
    expect(inputs.single.method, 'pinch');
    expect(sent['sessionId'], 'display-1');
    expect(sent['controlEpoch'], 4);
    expect(sent['foregroundEpoch'], 7);
    expect(
      sent['from'],
      [.4, .5, .6, .5].map((n) => closeTo(n, .001)).toList(),
    );
    expect(
      sent['to'],
      [.25, .5, .75, .5].map((n) => closeTo(n, .001)).toList(),
    );
    await pinch(cancel: true);
    await pinch(third: true);
    expect(inputs, hasLength(1));
    await tester.tapAt(bounds.center);
    await tester.pumpAndSettle();
    expect(inputs.map((call) => call.method), ['pinch', 'tap']);
    expect((inputs.last.arguments as Map)['foregroundEpoch'], 7);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('副屏草稿在切换方向后可重试，按键使用新的控制代次', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 760);
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final semantics = tester.ensureSemantics();

    const channel = MethodChannel(OxPhoneDisplayService.channelName);
    const draft = 'Draft 42!';
    const unmappedDraft = '$draft😀';
    const unmappable = '副屏键盘无法映射第 10 个 Unicode 码点 U+1F600。整段文字未派发。';
    var enabled = false;
    var agentOwns = false;
    var landscape = false;
    var epoch = 8;
    var hasFocusedInput = false;
    final writes = <Object?>[];
    final keyPresses = <Object?>[];
    final rotations = <Object?>[];
    final monitors = <Object?>[];
    Map<String, Object?> snapshot() => {
      'supported': true,
      'connection': 'ready',
      'textInputAvailable': enabled,
      'monitorAvailable': enabled,
      'session': {
        'id': 'sample-display',
        'displayId': 7,
        'width': landscape ? 1280 : 720,
        'height': landscape ? 720 : 1280,
        'owner': agentOwns ? 'agent' : 'user',
        'controlEpoch': epoch,
        if (agentOwns) 'agentId': 'reader',
        'label': '绘图笔记',
      },
    };
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'status':
          return snapshot();
        case 'rotate':
          rotations.add(call.arguments);
          landscape = !landscape;
          epoch++;
          return snapshot();
        case 'capture':
          return null;
        case 'openMonitor':
          monitors.add(call.arguments);
          return null;
        case 'pressKey':
          keyPresses.add(call.arguments);
          return null;
        case 'typeText':
          if ((call.arguments as Map)['text'] == unmappedDraft) {
            throw PlatformException(
              code: 'text_unmappable',
              message: unmappable,
            );
          }
          if (!hasFocusedInput) {
            throw PlatformException(
              code: 'text_target_unavailable',
              message: '请先在副屏点选输入框。',
            );
          }
          writes.add(call.arguments);
          return null;
        default:
          fail('未预期的副屏调用 ${call.method}');
      }
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    final providers = OxAppProviders();
    addTearDown(providers.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: OxThemeHost(
          controller: providers.themeController,
          child: OxPhoneDisplayPage(providers: providers),
        ),
      ),
    );
    await tester.pumpAndSettle();

    Future<void> tap(Finder target) async {
      await tester.ensureVisible(target);
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    final textAction = find.byTooltip('输入文字');
    final deleteKey = find.byTooltip('退格');
    final monitor = find.byTooltip('在小窗查看副屏');
    expect(textAction, findsNothing);
    expect(deleteKey, findsNothing);
    expect(monitor, findsNothing);
    enabled = true;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(writes, isEmpty);

    await tap(textAction);
    final field = find.byType(EditableText);
    await tester.enterText(field, '$draft\n');
    await tester.pumpAndSettle();
    expect(find.text('请输入单行文字。换行或确认可使用副屏回车键。'), findsOneWidget);
    await tester.enterText(field, unmappedDraft);
    await tester.pumpAndSettle();
    await tap(find.text('输入'));
    expect(find.text(unmappable), findsOneWidget);
    expect(tester.widget<EditableText>(field).controller.text, unmappedDraft);
    expect(writes, isEmpty);

    await tester.enterText(field, draft);
    await tester.pumpAndSettle();
    await tap(find.text('输入'));
    expect(find.text('请先在副屏点选输入框。'), findsOneWidget);
    expect(tester.widget<EditableText>(field).controller.text, draft);
    await tap(find.bySemanticsLabel('关闭面板'));
    await tap(find.byTooltip('切换为横屏'));
    expect(find.byTooltip('切换为竖屏'), findsOneWidget);
    expect(rotations.single, {
      'sessionId': 'sample-display',
      'controlEpoch': 8,
    });

    hasFocusedInput = true;
    await tap(textAction);
    expect(tester.widget<EditableText>(field).controller.text, draft);
    await tap(find.text('输入'));
    expect(find.text('输入到副屏'), findsNothing);
    expect(find.text('已派发 9 个字符的按键。请核对副屏输入框。'), findsOneWidget);
    expect(writes.single, {
      'sessionId': 'sample-display',
      'controlEpoch': 9,
      'text': draft,
    });
    await tap(textAction);
    expect(tester.widget<EditableText>(field).controller.text, isEmpty);
    await tap(find.bySemanticsLabel('关闭面板'));
    await tap(deleteKey);
    expect(keyPresses.single, {
      'sessionId': 'sample-display',
      'controlEpoch': 9,
      'key': 'backspace',
    });
    agentOwns = true;
    epoch++;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(deleteKey, findsNothing);
    expect(find.byTooltip('切换为竖屏'), findsNothing);
    expect(find.text('待重新授权'), findsOneWidget);
    expect(find.text('请接管后回到目标对话，重新授权手机副屏。'), findsOneWidget);
    await tap(monitor);
    expect(monitors.single, {'sessionId': 'sample-display'});
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    semantics.dispose();
  });
}
