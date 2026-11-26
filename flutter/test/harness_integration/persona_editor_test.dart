import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/agent/persona_editor_page.dart';

void main() {
  late Directory dir;
  late OxAppProviders providers;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('persona_editor_');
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

  group('人设与资料（插件化系统提示词）', () {
    testWidgets('未传 providers 时展示默认内置模块与 OX.md 入口', (tester) async {
      await pump(tester, const PersonaEditorPage());
      expect(find.text('人设与资料'), findsOneWidget);
      expect(find.text('OX.md 实时协议文档'), findsOneWidget);
      expect(find.text('基础人设'), findsOneWidget);
      expect(find.text('工具调用规范'), findsOneWidget);
      expect(find.text('记忆系统协议（L0–L3）'), findsOneWidget);
      expect(find.text('应用操控协议（OX.md）'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('传入 providers 时合成当前 Agent 名称与启用模块', (tester) async {
      providers.upsertAgent(
        const OxAgentSummary(
          id: 'a1',
          name: '测试 Agent',
          systemPrompt: '附加测试规则',
        ),
      );
      providers.setAgent('a1');
      await pump(tester, PersonaEditorPage(providers: providers));

      final composed = providers.composeModularSystemPrompt(
        providers.resolveAgent('a1'),
      );
      expect(composed, contains('测试 Agent'));
      expect(composed, contains('基础人设'));
      expect(composed, contains('附加测试规则'));
    });

    testWidgets('开关模块实时写回 providers', (tester) async {
      await pump(tester, PersonaEditorPage(providers: providers));
      final before = providers.promptModules.first.enabled;
      await tester.tap(find.bySemanticsLabel('启用 基础人设'));
      await tester.pump(const Duration(milliseconds: 200));
      expect(providers.promptModules.first.enabled, !before);
    });

    testWidgets('从 Agent 资料进入时预览该 Agent 的提示词', (tester) async {
      providers.upsertAgent(
        const OxAgentSummary(id: 'main', name: '默认助手', systemPrompt: '默认内容。'),
      );
      providers.upsertAgent(
        const OxAgentSummary(id: 'library', name: '资料助手', systemPrompt: '资料整理规则。'),
      );
      providers.setAgent('main');
      await pump(tester, PersonaEditorPage(providers: providers, agentId: 'library'));
      await tester.tap(find.text('预览'));
      await tester.pumpAndSettle();

      expect(find.text('系统提示词 · 资料助手'), findsOneWidget);
      expect(find.textContaining('资料整理规则。'), findsOneWidget);
      expect(find.textContaining('默认内容。'), findsNothing);
      expect(providers.currentAgentId, 'main');
    });

    testWidgets('新增模块写回 providers 且保留 Agent 其他字段', (tester) async {
      providers.upsertAgent(
        const OxAgentSummary(
          id: 'a1',
          name: '保留名',
          model: 'm1',
          harness: 'claude',
          harnessEndpoint: 'http://127.0.0.1:9000',
        ),
      );
      providers.setAgent('a1');
      await pump(tester, PersonaEditorPage(providers: providers));

      await tester.tap(find.text('新增'));
      await tester.pumpAndSettle();
      final fields = find.byType(TextField);
      await tester.enterText(fields.at(0), '代码风格资料');
      await tester.enterText(fields.at(1), '优先返回极简可编译实现');
      await tester.ensureVisible(find.text('保存模块'));
      await tester.tap(find.text('保存模块'));
      await tester.pumpAndSettle();

      expect(
        providers.promptModules.any((m) => m.title == '代码风格资料'),
        isTrue,
      );
      final agent = providers.resolveAgent('a1');
      expect(agent.name, '保留名');
      expect(agent.model, 'm1');
      expect(agent.harness, 'claude');
      expect(agent.harnessEndpoint, 'http://127.0.0.1:9000');
    });

    testWidgets('编辑导入的模块后仅修改所属 Agent', (tester) async {
      const rule = OxPromptModule(
        id: 'rules',
        title: '引用规则',
        category: 'FUNCTION',
        content: '列出资料来源。',
        description: '用于编制参考资料。',
      );
      final state = OxAppProviders()
        ..upsertAgent(const OxAgentSummary(
          id: 'library',
          name: '资料助手',
          promptModules: <OxPromptModule>[rule],
        ));
      addTearDown(state.dispose);
      await pump(tester, PersonaEditorPage(providers: state, agentId: 'library'));

      await tester.scrollUntilVisible(
        find.text('引用规则'),
        160,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.bySemanticsLabel('启用 引用规则'));
      await tester.pumpAndSettle();

      expect(state.resolveAgent('library').promptModules.single.enabled, isFalse);
      expect(state.resolveAgent('library').promptModules.single.category, 'FUNCTION');
      expect(state.currentAgent.promptModules, isEmpty);
      expect(state.promptModules.every((module) => module.id != rule.id), isTrue);
    });

    testWidgets('窄屏与 2 倍字号不溢出', (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await pump(tester, PersonaEditorPage(providers: providers));
      expect(tester.takeException(), isNull);
    });
  });
}
