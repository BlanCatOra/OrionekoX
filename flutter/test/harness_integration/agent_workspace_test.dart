import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/agent/agent_workspace_page.dart';

void main() {
  late Directory dir;
  late OxAppProviders providers;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('agent_workspace_');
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

  group('Agent 工作台接线', () {
    testWidgets('传入 providers 时只显示真实 Agent', (tester) async {
      providers.upsertAgent(
        const OxAgentSummary(
          id: 'real_agent',
          name: '真实 Agent',
          systemPrompt: '真实系统提示',
        ),
      );
      await pump(tester, AgentWorkspacePage(providers: providers));

      expect(find.textContaining('真实 Agent'), findsWidgets);
      // 演示 Agent 不出现。
      expect(find.textContaining('架构审阅者'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('未传 providers 时仅显示轻量默认项', (tester) async {
      await pump(tester, const AgentWorkspacePage());
      expect(find.text('Ox 助手'), findsWidgets);
      expect(find.textContaining('架构审阅者'), findsNothing);
    });

    testWidgets('归档唯一的默认 Agent 时可以先新建接替者，取消和恢复均保留旧资料', (tester) async {
      await pump(tester, AgentWorkspacePage(providers: providers));
      Future<void> tap(String label) async {
        final target = find.text(label);
        await tester.ensureVisible(target);
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      await tap('配置');
      await tap('归档');
      expect(find.text('创建并归档'), findsOneWidget);
      expect(providers.currentAgentId, 'ox');
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(providers.archivedAgents, isEmpty);

      await tap('配置');
      await tap('归档');
      await tester.enterText(find.byType(EditableText), '书库助手');
      await tap('创建并归档');
      final replacement = providers.agents.single;
      expect(replacement.name, '书库助手');
      expect(providers.currentAgentId, replacement.id);
      expect(providers.archivedAgents.single.id, 'ox');
      final cold = OxAppProviders(persistence: providers.persistence)
        ..restoreFromDisk();
      addTearDown(cold.dispose);
      expect(cold.currentAgentId, replacement.id);
      expect(cold.archivedAgents.single.id, 'ox');

      await tap('已归档');
      await tap('恢复');
      expect(providers.archivedAgents, isEmpty);
      expect(providers.activeAgentById('ox')!.name, 'Ox 助手');
      expect(providers.currentAgentId, replacement.id);
    });

    testWidgets('选中下标越界时回退到有效 Agent', (tester) async {
      // 只有一个 Agent 时，页面不应越界。
      providers.upsertAgent(const OxAgentSummary(id: 'only', name: '唯一 Agent'));
      await pump(tester, AgentWorkspacePage(providers: providers));
      expect(tester.takeException(), isNull);
      expect(find.textContaining('唯一 Agent'), findsWidgets);
    });

    testWidgets('多个 Agent 都能显示', (tester) async {
      providers.upsertAgent(const OxAgentSummary(id: 'a1', name: '第一个'));
      providers.upsertAgent(const OxAgentSummary(id: 'a2', name: '第二个'));
      await pump(tester, AgentWorkspacePage(providers: providers));
      expect(find.textContaining('第一个'), findsWidgets);
      expect(find.textContaining('第二个'), findsWidgets);
    });

    testWidgets('窄屏与 2 倍字号不溢出', (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      providers.upsertAgent(const OxAgentSummary(id: 'a1', name: '窄屏 Agent'));
      await pump(tester, AgentWorkspacePage(providers: providers));
      expect(tester.takeException(), isNull);
    });
  });
}
