import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/features/settings/variants/liquid_glass/widgets/agent_row.dart';

/// Agent 行的首字母头像。
///
/// `agent.name.characters.first` 在空字符串上会抛
/// `StateError: No element`。名字可能因为用户清空输入、
/// 外部导入或旧数据而为空，行不应因此崩。
void main() {
  GlassAgentData agent(String name) => GlassAgentData(
        id: 'a1',
        name: name,
        model: 'm',
        status: '在线',
        isOnline: true,
        isOverridden: false,
        persona: 'p',
        memoryScope: 's',
      );

  Future<void> pump(WidgetTester tester, String name) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(useMaterial3: true, brightness: Brightness.dark),
        home: Scaffold(
          body: GlassAgentRow(agent: agent(name), onTap: () {}),
        ),
      ),
    );
    await tester.pump();
  }

  group('首字母头像', () {
    testWidgets('正常名字显示首字母', (tester) async {
      await pump(tester, '写作助手');
      expect(tester.takeException(), isNull);
      expect(find.text('写'), findsOneWidget);
    });

    testWidgets('英文名字显示首字母', (tester) async {
      await pump(tester, 'Writer');
      expect(tester.takeException(), isNull);
      expect(find.text('W'), findsOneWidget);
    });

    testWidgets('空名字不崩，显示占位符', (tester) async {
      await pump(tester, '');
      expect(tester.takeException(), isNull, reason: '空名字不应抛 StateError');
      expect(find.text('?'), findsOneWidget);
    });

    testWidgets('只有空格的名字不崩', (tester) async {
      await pump(tester, '   ');
      expect(tester.takeException(), isNull);
      expect(find.byType(GlassAgentRow), findsOneWidget);
    });

    testWidgets('emoji 名字取第一个字符不崩', (tester) async {
      await pump(tester, '🎨画师');
      expect(tester.takeException(), isNull);
      expect(find.byType(GlassAgentRow), findsOneWidget);
    });

    testWidgets('单字符名字正常', (tester) async {
      await pump(tester, 'A');
      expect(tester.takeException(), isNull);
      // 名字同时出现在头像与标题，因此是多个
      expect(find.text('A'), findsWidgets);
    });
  });

  group('整行渲染', () {
    testWidgets('空名字时整行仍可渲染与点击', (tester) async {
      var tapped = false;
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(useMaterial3: true, brightness: Brightness.dark),
          home: Scaffold(
            body: GlassAgentRow(
              agent: agent(''),
              onTap: () => tapped = true,
            ),
          ),
        ),
      );
      await tester.pump();

      expect(tester.takeException(), isNull);
      await tester.tap(find.byType(GlassAgentRow));
      await tester.pump();
      expect(tapped, isTrue, reason: '空名字不应影响点击');
    });
  });
}
