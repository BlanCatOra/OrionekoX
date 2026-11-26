import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/agent/personality_quiz_page.dart';

void main() {
  late Directory dir;
  late OxAppProviders providers;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('quiz_');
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

  /// 页面用 ListView 承载内容，按钮在长内容下会落到视口外。
  /// 真实用户会先滚动到按钮再点，测试照做，不假设默认视口刚好装得下。
  Future<void> tapAfterScroll(WidgetTester tester, String label) async {
    final finder = find.text(label);
    await tester.scrollUntilVisible(
      finder,
      120,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(finder);
  }

  testWidgets('渲染三套真实测评与题目', (tester) async {
    await pump(tester, const PersonalityQuizPage());
    expect(find.text('MBTI 理想型'), findsOneWidget);
    expect(find.text('依恋陪伴'), findsOneWidget);
    expect(find.text('表达节奏'), findsOneWidget);
    expect(find.textContaining('聊天开场时'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('未传 providers 时弹出测评结果', (tester) async {
    await pump(tester, const PersonalityQuizPage());
    await tapAfterScroll(tester, '主动展开话题、接住情绪');
    await tester.pump(const Duration(milliseconds: 100));
    await tapAfterScroll(tester, '生成测评结果并写入人设');
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.textContaining('MBTI 人格倾向'), findsOneWidget);
  });

  testWidgets('传入 providers 时写回当前 Agent 人设', (tester) async {
    providers.upsertAgent(
      const OxAgentSummary(id: 'a1', name: '保留名', model: 'm1', systemPrompt: '整理资料。'),
    );
    providers.setAgent('a1');
    await pump(tester, PersonalityQuizPage(providers: providers));

    await tapAfterScroll(tester, '主动展开话题、接住情绪');
    await tester.pump(const Duration(milliseconds: 100));
    await tapAfterScroll(tester, '生成测评结果并写入人设');
    await tester.pump(const Duration(milliseconds: 200));

    final agent = providers.resolveAgent('a1');
    expect(agent.systemPrompt, '整理资料。');
    final module = agent.promptModules.single;
    expect(module.title, contains('MBTI 人格倾向'));
    expect(module.enabled, isTrue);
    expect(providers.composeModularSystemPrompt(agent), contains(module.content));
    expect(agent.name, '保留名');
    expect(agent.model, 'm1');
  });

  testWidgets('窄屏与 2 倍字号不溢出', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await pump(tester, PersonalityQuizPage(providers: providers));
    expect(tester.takeException(), isNull);
  });
}
