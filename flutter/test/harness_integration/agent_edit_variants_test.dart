import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_switch.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/agent/agent_detail_page.dart';
import 'package:orionekox/features/agent/agent_edit_variants_page.dart';
import 'package:orionekox/features/agent_edit/variants/paper_ink/agent_edit_page.dart';

void main() {
  late Directory dir;
  late OxAppProviders providers;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('variants_');
    providers = OxAppProviders(
      persistence: OxPersistenceService(filePath: '${dir.path}/state.json'),
    );
  });

  tearDown(() async {
    providers.dispose();
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  Future<void> pump(WidgetTester tester, Widget page) async {
    await tester.pumpWidget(
      MaterialApp(
        home: OxThemeHost(
          controller: providers.themeController,
          child: Builder(builder: (context) => page),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 200));
  }

  testWidgets('三个变体入口全部可见', (tester) async {
    providers.upsertAgent(const OxAgentSummary(id: 'a1', name: '审阅者'));
    providers.setAgent('a1');
    await pump(
      tester,
      AgentEditVariantsPage(providers: providers, agentId: 'a1'),
    );
    expect(find.text('浅色纸墨'), findsOneWidget);
    expect(find.text('深色玻璃'), findsOneWidget);
    expect(find.text('深色终端'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('详情页顶栏打开 Agent 编辑', (tester) async {
    providers.upsertAgent(const OxAgentSummary(id: 'a1', name: '审阅者'));
    providers.setAgent('a1');
    await pump(tester, AgentDetailPage(providers: providers));
    await tester.tap(find.bySemanticsLabel('编辑 Agent'));
    await tester.pumpAndSettle();
    expect(find.byType(PaperInkAgentEditPage), findsOneWidget);
  });

  testWidgets('浅色纸墨变体可进入并带真实初值', (tester) async {
    providers.upsertAgent(
      const OxAgentSummary(
        id: 'a1',
        name: '审阅者',
        systemPrompt: '只审代码，不提建议。',
        model: 'm1',
      ),
    );
    providers.setAgent('a1');
    await pump(
      tester,
      AgentEditVariantsPage(providers: providers, agentId: 'a1'),
    );
    await tester.tap(find.text('浅色纸墨'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('审阅者'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('深色玻璃变体可进入', (tester) async {
    providers.upsertAgent(const OxAgentSummary(id: 'a1', name: '审阅者'));
    providers.setAgent('a1');
    await pump(
      tester,
      AgentEditVariantsPage(providers: providers, agentId: 'a1'),
    );
    await tester.tap(find.text('深色玻璃'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.takeException(), isNull);
  });

  testWidgets('深色终端变体可进入', (tester) async {
    providers.upsertAgent(const OxAgentSummary(id: 'a1', name: '审阅者'));
    providers.setAgent('a1');
    await pump(
      tester,
      AgentEditVariantsPage(providers: providers, agentId: 'a1'),
    );
    await tester.tap(find.text('深色终端'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.takeException(), isNull);
  });

  testWidgets('变体保存写回真实 Agent', (tester) async {
    providers.upsertAgent(
      const OxAgentSummary(
        id: 'a1',
        name: '旧名',
        systemPrompt: '旧提示',
        model: 'm1',
        maxTokens: 8192,
      ),
    );
    providers.setAgent('a1');
    await pump(
      tester,
      AgentEditVariantsPage(providers: providers, agentId: 'a1'),
    );
    await tester.tap(find.text('浅色纸墨'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));

    // 变体页把保存按钮放在滚动区底部，先滚到可见再点击。
    final save = find.text('保存');
    expect(save, findsOneWidget, reason: '变体页必须有保存按钮');
    await tester.ensureVisible(save);
    await tester.pump(const Duration(milliseconds: 100));

    final nameField = find.byType(TextField).first;
    await tester.enterText(nameField, '新名');
    await tester.pump(const Duration(milliseconds: 100));

    await tester.tap(save);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));

    final agent = providers.resolveAgent('a1');
    expect(agent.name, '新名');
    expect(agent.maxTokens, 8192, reason: '未编辑字段保持不变');
    expect(tester.takeException(), isNull);
  });

  for (final entry in {'深色玻璃': '保存', '深色终端': 'COMMIT'}.entries) {
    testWidgets('${entry.key}采样草稿保留继承，显式选择与撤销按字段保存', (tester) async {
      providers.upsertProvider(
        const OxProviderConfig(
          id: 'paper',
          name: '校对服务',
          endpoint: 'http://127.0.0.1/v1',
          models: ['claude-sonnet-4-6'],
          selectedModel: 'claude-sonnet-4-6',
          protocol: 'anthropic',
          temperature: .9,
          topK: 23,
        ),
      );
      providers.upsertAgent(
        const OxAgentSummary(
          id: 'editor',
          name: '校对',
          providerId: 'paper',
          maxTokens: 8192,
        ),
      );
      providers.setAgent('editor');
      await pump(
        tester,
        AgentEditVariantsPage(providers: providers, agentId: 'editor'),
      );
      Future<void> tap(String label) async {
        final item = find.text(label);
        await Scrollable.ensureVisible(tester.element(item), alignment: 0.5);
        await tester.pumpAndSettle();
        await tester.tap(item);
        await tester.pumpAndSettle();
      }

      await tap(entry.key);
      expect(find.text('采样温度 · 继承服务商 0.90'), findsOneWidget);
      await tap(entry.value);
      expect(providers.currentAgent.temperatureOverride, isNull);
      await tap(entry.key);
      final k = find.byWidgetPredicate(
        (w) => w is OxSwitch && w.semanticLabel == '覆盖 Top K',
      );
      await Scrollable.ensureVisible(tester.element(k), alignment: .5);
      await tester.pumpAndSettle();
      await tester.tap(k);
      await tester.pumpAndSettle();
      expect(providers.currentAgent.topKOverride, isNull);
      providers.upsertAgent(providers.currentAgent.copyWith(topPOverride: .97));
      await tap('均衡');
      expect(providers.currentAgent.temperatureOverride, isNull);
      await tap(entry.value);
      expect(providers.currentAgent.temperatureOverride, 0.7);
      expect(providers.currentAgent.topKOverride, 23);
      expect(providers.currentAgent.topPOverride, .97);
      await tap(entry.key);
      await tap('继承');
      expect(providers.currentAgent.temperatureOverride, 0.7);
      await tap(entry.value);
      expect(providers.currentAgent.temperatureOverride, isNull);
      expect(providers.currentAgent.maxTokensOverride, 8192);
    });
  }

  testWidgets('未传 providers 时不崩溃', (tester) async {
    await pump(tester, const AgentEditVariantsPage());
    expect(find.text('三种视觉变体'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
