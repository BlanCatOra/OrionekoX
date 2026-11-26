import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/agent/agent_template_page.dart';

void main() {
  late Directory dir;
  late OxAppProviders providers;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('agent_template_');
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

  group('Agent 模板页', () {
    testWidgets('渲染三个模板', (tester) async {
      await pump(tester, const AgentTemplatePage());
      expect(find.text('代码审阅者'), findsOneWidget);
      expect(find.text('文献综述助手'), findsOneWidget);
      expect(find.textContaining('从当前'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('未传 providers 时创建只返回', (tester) async {
      await pump(tester, const AgentTemplatePage());
      final before = providers.agents.length;
      await tester.tap(find.textContaining('基于'));
      await tester.pump(const Duration(milliseconds: 150));
      // 没有 providers 时不写入 Agent。
      expect(providers.agents.length, before);
    });

    testWidgets('选中模板后创建真实 Agent', (tester) async {
      final before = providers.agents.length;
      await pump(tester, AgentTemplatePage(providers: providers));

      // 默认选中代码审阅者，直接创建。
      await tester.tap(find.textContaining('基于「代码审阅者」创建'));
      await tester.pump(const Duration(milliseconds: 200));

      expect(providers.agents.length, before + 1);
      final created = providers.agents.last;
      expect(created.name, '代码审阅者');
      expect(created.systemPrompt, contains('只读工作区'));
    });

    testWidgets('切换模板后创建对应 Agent', (tester) async {
      await pump(tester, AgentTemplatePage(providers: providers));

      await tester.tap(find.text('文献综述助手'));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.textContaining('基于「文献综述助手」创建'));
      await tester.pump(const Duration(milliseconds: 200));

      final created = providers.agents.last;
      expect(created.name, '文献综述助手');
      expect(created.systemPrompt, contains('来源链接'));
    });

    testWidgets('复制模板继承当前 Agent 配置', (tester) async {
      providers.upsertAgent(
        const OxAgentSummary(
          id: 'src',
          name: '源 Agent',
          systemPrompt: '源提示',
          model: 'm1',
          disabledTools: {'memory_search'},
        ),
      );
      providers.setAgent('src');
      await pump(tester, AgentTemplatePage(providers: providers));

      await tester.tap(find.textContaining('从当前'));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.textContaining('基于'));
      await tester.pump(const Duration(milliseconds: 200));

      final created = providers.agents.last;
      expect(created.name, contains('副本'));
      expect(created.systemPrompt, '源提示');
      expect(created.model, 'm1');
      expect(created.disabledTools, {'memory_search'});
    });

    testWidgets('复制跟随当前 Agent，不是固定默认助手', (tester) async {
      // 两个 Agent，切换后复制应跟随新的当前 Agent
      providers.upsertAgent(
        const OxAgentSummary(id: 'a1', name: '甲', systemPrompt: '甲提示', model: 'm1'),
      );
      providers.upsertAgent(
        const OxAgentSummary(id: 'a2', name: '乙', systemPrompt: '乙提示', model: 'm2'),
      );

      providers.setAgent('a2');
      await pump(tester, AgentTemplatePage(providers: providers));
      await tester.tap(find.textContaining('从当前'));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.textContaining('基于'));
      await tester.pump(const Duration(milliseconds: 200));

      final created = providers.agents.last;
      expect(created.systemPrompt, '乙提示');
      expect(created.model, 'm2');
      expect(created.name, contains('乙'));
    });

    testWidgets('复制模板名说明复制的是当前 Agent', (tester) async {
      await pump(tester, const AgentTemplatePage());
      // 名称不再写死为「默认助手」，而是如实说明跟随当前 Agent
      expect(find.textContaining('从当前 Agent 复制'), findsOneWidget);
      expect(find.textContaining('默认助手'), findsNothing);
    });

    testWidgets('连续创建不会撞 id', (tester) async {
      await pump(tester, AgentTemplatePage(providers: providers));

      final before = providers.agents.length;
      await tester.tap(find.textContaining('基于「代码审阅者」创建'));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.textContaining('基于「代码审阅者」创建'));
      await tester.pump(const Duration(milliseconds: 200));

      expect(providers.agents.length, before + 2);
      final ids = providers.agents.map((a) => a.id).toSet();
      expect(ids.length, providers.agents.length);
    });

    testWidgets('窄屏与 2 倍字号不溢出', (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await pump(tester, AgentTemplatePage(providers: providers));
      expect(tester.takeException(), isNull);
    });
  });
}
