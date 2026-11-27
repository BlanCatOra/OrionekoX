import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/memory/ox_harness_memory.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/session_settings_page.dart';
import 'package:orionekox/main.dart';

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
      expect(fullViewport - position.viewportDimension, greaterThan(200));
      expect(distanceToLatest(), lessThan(3));

      final historyBounds = tester.getRect(history);
      for (var i = 0; i < 2; i++) {
        await tester.dragFrom(
          historyBounds.topLeft + const Offset(120, 50),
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
