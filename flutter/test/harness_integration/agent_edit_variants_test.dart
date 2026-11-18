import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/agent/agent_detail_page.dart';
import 'package:orionekox/features/agent/agent_edit_variants_page.dart';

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
    expect(find.text('暖纸朱砂'), findsOneWidget);
    expect(find.text('深空冰蓝'), findsOneWidget);
    expect(find.text('荧光终端'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('详情页有编辑 Agent 入口', (tester) async {
    providers.upsertAgent(const OxAgentSummary(id: 'a1', name: '审阅者'));
    providers.setAgent('a1');
    await pump(tester, AgentDetailPage(providers: providers));
    expect(find.text('编辑 Agent'), findsOneWidget);
  });

  testWidgets('暖纸朱砂变体可进入并带真实初值', (tester) async {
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
    await tester.tap(find.text('暖纸朱砂'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('审阅者'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('深空冰蓝变体可进入', (tester) async {
    providers.upsertAgent(const OxAgentSummary(id: 'a1', name: '审阅者'));
    providers.setAgent('a1');
    await pump(
      tester,
      AgentEditVariantsPage(providers: providers, agentId: 'a1'),
    );
    await tester.tap(find.text('深空冰蓝'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.takeException(), isNull);
  });

  testWidgets('荧光终端变体可进入', (tester) async {
    providers.upsertAgent(const OxAgentSummary(id: 'a1', name: '审阅者'));
    providers.setAgent('a1');
    await pump(
      tester,
      AgentEditVariantsPage(providers: providers, agentId: 'a1'),
    );
    await tester.tap(find.text('荧光终端'));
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
    await tester.tap(find.text('暖纸朱砂'));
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

  testWidgets('未传 providers 时不崩溃', (tester) async {
    await pump(tester, const AgentEditVariantsPage());
    expect(find.text('三种视觉变体'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
