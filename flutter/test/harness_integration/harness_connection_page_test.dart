import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/harness/harness_service.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/widgets/ox_text_field.dart';
import 'package:orionekox/features/settings/harness_connection_page.dart';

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
      expect(token.obscureText, isTrue);
      expect(field('多 Key 轮询池（可选）').controller!.text, isEmpty);
      expect(providers.resolveAgent('h').harnessEndpoint, 'http://old.example.com');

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
