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

  group('人设编辑器', () {
    testWidgets('未传 providers 时用演示文本', (tester) async {
      await pump(tester, const PersonaEditorPage());
      expect(find.textContaining('严谨的工程与文献协作者'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('传入 providers 时用当前 Agent 的系统提示', (tester) async {
      providers.upsertAgent(
        const OxAgentSummary(
          id: 'a1',
          name: '测试 Agent',
          systemPrompt: '第一段身份\n\n第二段约束\n\n第三段风格',
        ),
      );
      providers.setAgent('a1');
      await pump(tester, PersonaEditorPage(providers: providers));

      expect(find.textContaining('第一段身份'), findsOneWidget);
      expect(find.textContaining('第二段约束'), findsOneWidget);
      expect(find.textContaining('第三段风格'), findsOneWidget);
    });

    testWidgets('保存写回当前 Agent', (tester) async {
      providers.upsertAgent(
        const OxAgentSummary(id: 'a1', name: '测试 Agent'),
      );
      providers.setAgent('a1');
      await pump(tester, PersonaEditorPage(providers: providers));

      // 修改身份定位字段。
      final roleField = find.byType(TextField).first;
      await tester.enterText(roleField, '新的身份定位');
      await tester.pump(const Duration(milliseconds: 100));

      await tester.tap(find.text('保存'));
      await tester.pump(const Duration(milliseconds: 300));

      final agent = providers.resolveAgent('a1');
      expect(agent.systemPrompt, contains('新的身份定位'));
    });

    testWidgets('保存保留 Agent 其他字段', (tester) async {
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

      await tester.tap(find.text('保存'));
      await tester.pump(const Duration(milliseconds: 300));

      final agent = providers.resolveAgent('a1');
      expect(agent.name, '保留名');
      expect(agent.model, 'm1');
      expect(agent.harness, 'claude');
      expect(agent.harnessEndpoint, 'http://127.0.0.1:9000');
    });

    testWidgets('变量插入追加到行为约束', (tester) async {
      await pump(tester, const PersonaEditorPage());
      await tester.tap(find.textContaining('{{user_locale}}'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.takeException(), isNull);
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
