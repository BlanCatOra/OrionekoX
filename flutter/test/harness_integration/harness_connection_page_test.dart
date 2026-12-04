import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/harness/harness_service.dart';
import 'package:orionekox/core/services/harness/harness_transport.dart';
import 'package:orionekox/core/services/harness/harness_types.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/widgets/ox_text_field.dart';
import 'package:orionekox/core/widgets/ox_list_tile.dart';
import 'package:orionekox/core/widgets/ox_segmented_control.dart';
import 'package:orionekox/features/settings/harness_connection_page.dart';

class _PendingHealthTransport extends OxHarnessTransport {
  final requests = <({String endpoint, Completer<OxHarnessHealthResult> reply})>[];

  @override
  Future<OxHarnessHealthResult> health(
    OxHarnessConnectionConfig config, {
    OxHarnessCall? call,
    void Function(String)? onConnection,
  }) {
    final reply = Completer<OxHarnessHealthResult>();
    requests.add((endpoint: config.endpoint, reply: reply));
    return reply.future;
  }

  void finish(int index, {required bool ready, String? authentication}) {
    requests[index].reply.complete(OxHarnessHealthResult(
      ok: ready,
      message: ready ? '已连接' : '后端未安装',
      capability: ready
          ? OxHarnessCapability.ready('codex', {'authentication': authentication})
          : OxHarnessCapability.failed('codex', '后端未安装'),
    ));
  }
}

void main() {
  late Directory tempDir;
  late OxAppProviders providers;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('harness_ui_');
    final statePath = '${tempDir.path}${Platform.pathSeparator}state.json';
    providers = OxAppProviders(
      persistence: OxPersistenceService(filePath: statePath),
      harnessService: OxHarnessService.fromStatePath(statePath),
    );
    providers.upsertAgent(
      const OxAgentSummary(id: 'h', name: 'Harness 助手'),
    );
  });

  tearDown(() async {
    if (await tempDir.exists()) await tempDir.delete(recursive: true);
  });

  Future<void> pumpPage(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: OxThemeHost(
          controller: providers.themeController,
          child: Builder(
            builder: (context) => HarnessConnectionPage(
              providers: providers,
              agentId: 'h',
            ),
          ),
        ),
      ),
    );
    // 页面有入场动画，用有限帧推进而不是等待稳定。
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 200));
  }

  group('页面渲染', () {
    testWidgets('默认渲染无异常', (tester) async {
      await pumpPage(tester);
      expect(find.byType(HarnessConnectionPage), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('连接方式在手机等宽排列，放大文字后保留完整选项', (tester) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      for (final (width, scale) in [(411.0, 1.0), (320.0, 1.8)]) {
        tester.view.physicalSize = Size(width, 820);
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        await pumpPage(tester);
        final group = find.byWidgetPredicate((w) => w is OxSegmentedControl<String> &&
          w.items.any((item) => item.value == 'remote'));
        Finder choice(String label) => find.descendant(
          of: group, matching: find.bySemanticsLabel(label),
        ).first;
        const labels = ['本地 Provider (API)', '远端主机', '本机 Ubuntu'];
        await tester.ensureVisible(group);
        await tester.pumpAndSettle();
        final boxes = labels.map((label) => tester.getRect(choice(label))).toList();
        final stacked = (boxes.first.top - boxes.last.top).abs() >= 1;
        for (final (i, rect) in boxes.indexed) {
          expect(rect.width, closeTo(boxes.first.width, 1));
          expect(rect.height, greaterThanOrEqualTo(44));
          if (stacked) {
            expect(rect.left, closeTo(boxes.first.left, 1));
            if (i > 0) expect(rect.top, greaterThanOrEqualTo(boxes[i - 1].bottom - 1));
          } else {
            expect(rect.top, closeTo(boxes.first.top, 1));
          }
        }
        if (scale > 1) {
          expect(stacked, isTrue);
          final rows = tester.widgetList<OxListTile>(
            find.descendant(of: group, matching: find.byType(OxListTile)));
          expect(rows.every((row) => row.wrapTitle), isTrue);
        }
        await tester.tap(choice('远端主机'));
        await tester.pumpAndSettle();
        expect(tester.widget<OxSegmentedControl<String>>(group).selectedValue, 'remote');
        final address = tester.widget<OxTextField>(find.byWidgetPredicate((w) => w is OxTextField && w.label == '桥接地址'));
        expect(address.hint, 'https://host.example');
        expect(address.controller!.text, isEmpty);
        await tester.tap(choice('本机 Ubuntu'));
        await tester.pumpAndSettle();
        expect(find.text('Ubuntu 容器'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));

    testWidgets('窄屏 360dp 不溢出', (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await pumpPage(tester);
      expect(tester.takeException(), isNull);
    });

    testWidgets('横屏不溢出', (tester) async {
      tester.view.physicalSize = const Size(900, 400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await pumpPage(tester);
      expect(tester.takeException(), isNull);
    });

    testWidgets('2 倍字号不溢出', (tester) async {
      tester.view.physicalSize = const Size(400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(2.0)),
          child: MaterialApp(
            home: OxThemeHost(
              controller: providers.themeController,
              child: Builder(
                builder: (context) => HarnessConnectionPage(
                  providers: providers,
                  agentId: 'h',
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump(const Duration(milliseconds: 200));
      expect(tester.takeException(), isNull);
    });
  });

  group('已保存配置的读取', () {
    testWidgets('连接码填入远端草稿，凭据遮蔽，错误时保留原草稿', (tester) async {
      providers.upsertAgent(
        const OxAgentSummary(
          id: 'h',
          name: 'Harness 助手',
          harness: 'codex',
          harnessEndpoint: 'http://old.example.com',
          harnessAuthType: 'custom',
          harnessKeyPool: 'old-key-pool',
        ),
      );
      tester.view.physicalSize = const Size(440, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final code = base64Url
          .encode(utf8.encode(jsonEncode({
            'endpoint': 'https://host.example.com/ox',
            'token': 'connection-code-fixture',
          })))
          .replaceAll('=', '');
      var clipboard = 'oxh1:$code';
      final messenger = TestDefaultBinaryMessengerBinding
          .instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async => call.method == 'Clipboard.getData'
            ? {'text': clipboard}
            : null,
      );
      addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));
      await pumpPage(tester);
      final paste = find.text('粘贴连接码');
      await tester.ensureVisible(paste);
      await tester.tap(paste);
      await tester.pump();

      OxTextField field(String label) => tester.widget<OxTextField>(
        find.byWidgetPredicate((widget) => widget is OxTextField && widget.label == label),
      );
      expect(field('桥接地址').controller!.text, 'https://host.example.com/ox');
      final token = field('访问令牌 (token)');
      expect(token.controller!.text, 'connection-code-fixture');
      final renderedToken = find.descendant(
        of: find.byWidgetPredicate((w) => w is OxTextField && w.label == '访问令牌 (token)'),
        matching: find.byType(EditableText),
      );
      expect(tester.widget<EditableText>(renderedToken).obscureText, isTrue);
      expect(field('多 Key 轮询池（可选）').controller!.text, isEmpty);
      expect(providers.resolveAgent('h').harnessEndpoint, 'http://old.example.com');

      final reveal = find.bySemanticsLabel('显示“访问令牌 (token)”的输入内容');
      await tester.ensureVisible(reveal);
      await tester.tap(reveal);
      await tester.pump();
      expect(tester.widget<EditableText>(renderedToken).obscureText, isFalse);
      clipboard = 'oxh1:${base64Url.encode(utf8.encode(jsonEncode({
        'endpoint': 'https://host.example.com/ox',
        'token': 'replacement-fixture',
      })))}';
      await tester.ensureVisible(paste);
      await tester.tap(paste);
      await tester.pump();
      expect(field('访问令牌 (token)').controller!.text, 'replacement-fixture');
      expect(tester.widget<EditableText>(renderedToken).obscureText, isTrue);

      clipboard = 'oxh1:invalid';
      await tester.ensureVisible(paste);
      await tester.tap(paste);
      await tester.pump();
      expect(field('桥接地址').controller!.text, 'https://host.example.com/ox');
      expect(field('桥接地址').errorText, contains('连接码无效'));
    });

    testWidgets('已保存地址出现在页面中', (tester) async {
      providers.upsertAgent(
        const OxAgentSummary(
          id: 'h',
          name: 'Harness 助手',
          harness: 'opencode',
          harnessEndpoint: 'http://127.0.0.1:9999',
          harnessCwd: '/work',
        ),
      );
      await pumpPage(tester);
      expect(find.textContaining('9999'), findsWidgets);
    });

    testWidgets('未配置时页面仍可渲染', (tester) async {
      await pumpPage(tester);
      expect(tester.takeException(), isNull);
      final agent = providers.resolveAgent('h');
      expect(agent.harness, 'api');
      expect(providers.agentUsesHarness(agent), isFalse);
    });
  });

  testWidgets('旧电脑仍在响应时可测试另一台，切换地址显示各自结果', (tester) async {
    final transport = _PendingHealthTransport();
    final path = '${tempDir.path}/probe.json';
    providers = OxAppProviders(
      persistence: OxPersistenceService(filePath: path),
      harnessService: OxHarnessService(transport: transport),
    );
    const first = 'https://first.example.com';
    const second = 'https://second.example.com';
    providers.upsertAgent(const OxAgentSummary(
      id: 'h', name: 'Harness 助手', harness: 'codex', harnessEndpoint: first,
    ));
    tester.view.physicalSize = const Size(440, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pumpPage(tester);
    Future<void> probe() async {
      final button = find.text('测试连接');
      await Scrollable.ensureVisible(tester.element(button), alignment: 0.5);
      await tester.pumpAndSettle();
      await tester.tap(button);
      await tester.pump();
    }
    Future<void> edit(String endpoint) async {
      final field = find.descendant(
        of: find.byWidgetPredicate((w) => w is OxTextField && w.label == '桥接地址'),
        matching: find.byType(EditableText),
      );
      await tester.ensureVisible(field);
      await tester.enterText(field, endpoint);
      await tester.pump();
    }
    await probe();
    expect(find.text('测试中'), findsOneWidget);
    expect(find.text('正在连接远端主机…'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    await tester.tap(find.text('测试连接'));
    await tester.pump();
    expect(transport.requests, hasLength(1));
    await edit(second);
    expect(find.text('未测试'), findsOneWidget);
    await probe();
    expect(transport.requests.map((r) => r.endpoint), [first, second]);
    transport.finish(1, ready: true, authentication: 'signed_in');
    await tester.pump();
    expect(find.text('就绪'), findsOneWidget);
    expect(find.text('主机 CLI 账号已登录'), findsOneWidget);
    await edit(first);
    expect(find.text('主机 CLI 账号已登录'), findsNothing);
    expect(find.text('测试中'), findsOneWidget);
    await edit(second);
    transport.finish(0, ready: false);
    await tester.pump();
    expect(find.text('就绪'), findsOneWidget);
    await edit(first);
    expect(find.text('后端未安装'), findsOneWidget);
    expect(find.text('主机 CLI 登录状态未知'), findsNothing);
    await probe();
    transport.finish(2, ready: true, authentication: 'signed_out');
    await tester.pump();
    expect(find.text('待登录'), findsOneWidget);
    expect(find.text('在主机终端运行 codex login'), findsOneWidget);
    expect(find.text('主机 CLI 账号未登录'), findsOneWidget);
    await probe();
    transport.finish(3, ready: true);
    await tester.pump();
    expect(find.text('主机 CLI 登录状态未知'), findsOneWidget);
    expect(find.text('在主机终端运行 codex login'), findsNothing);
  });

  test('同一配置清除后再次探测，旧响应不能覆盖新结果', () async {
    final transport = _PendingHealthTransport();
    final service = OxHarnessService(transport: transport);
    const config = OxHarnessConnectionConfig(
      harness: 'codex', endpoint: 'https://host.example.com',
    );
    final old = service.health(config);
    service.forgetCapability(config);
    final latest = service.health(config);
    transport.finish(1, ready: true);
    await latest;
    transport.finish(0, ready: false);
    await old;
    expect(service.capabilityOf(config).state, OxHarnessCapabilityState.ready);
  });

  group('保存路径', () {
    test('保存后写回 Agent 配置并可解析', () {
      final agent = providers.resolveAgent('h');
      providers.upsertAgent(
        agent.copyWith(
          harness: 'claude',
          harnessEndpoint: 'http://127.0.0.1:8787',
          harnessToken: 'secret',
          harnessCwd: '/work',
        ),
      );

      final updated = providers.resolveAgent('h');
      expect(updated.harness, 'claude');
      expect(updated.harnessEndpoint, 'http://127.0.0.1:8787');
      expect(providers.agentUsesHarness(updated), isTrue);

      final config = providers.resolveHarnessConfig(updated);
      expect(config.isConfigured, isTrue);
      expect(config.normalizedEndpoint, 'http://127.0.0.1:8787');
    });

    test('取消不改变已保存配置', () {
      providers.upsertAgent(
        const OxAgentSummary(
          id: 'h',
          name: 'Harness 助手',
          harness: 'claude',
          harnessEndpoint: 'http://127.0.0.1:8787',
        ),
      );
      // 模拟页面里编辑但未保存：只改本地草稿，不回写。
      final agent = providers.resolveAgent('h');
      final draft = agent.copyWith(harnessEndpoint: 'http://127.0.0.1:1');
      expect(draft.harnessEndpoint, 'http://127.0.0.1:1');

      // 已保存值不变。
      expect(providers.resolveAgent('h').harnessEndpoint,
          'http://127.0.0.1:8787');
    });

    test('切到 api 后不再走桥接', () {
      providers.upsertAgent(
        const OxAgentSummary(
          id: 'h',
          name: 'Harness 助手',
          harness: 'claude',
          harnessEndpoint: 'http://127.0.0.1:8787',
        ),
      );
      expect(providers.agentUsesHarness(providers.resolveAgent('h')), isTrue);

      providers.upsertAgent(
        providers.resolveAgent('h').copyWith(harness: 'api'),
      );
      expect(providers.agentUsesHarness(providers.resolveAgent('h')), isFalse);
    });
  });
}
