import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/widgets/ox_thinking_card.dart';
import 'package:orionekox/features/chat/widgets/ox_tool_call_card.dart';
import 'package:orionekox/features/cross_platform/ox_v4_devices_page.dart';

void main() {
  group('v3.11.0 多步工具时间轴与展开、长思考全屏阅读及设备页大字零溢出回归', () {
    testWidgets('OxToolCallCard 多步调用展示垂直时间轴并支持超长载荷展开/收起', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final longOutput = List<String>.generate(
        10,
        (i) => 'line_${i + 1}: 校验渲染耗时 ${(i + 1) * 3}ms',
      ).join('\n');

      final msg = OxChatMessage(
        id: 'm_multi_tool',
        isUser: false,
        text: '多步执行完成',
        toolChain: <OxToolCallTrace>[
          const OxToolCallTrace(
            id: 't1',
            toolName: 'memory_search',
            argsSummary: '{"query":"layout"}',
            outputSummary: '命中 2 条记忆',
            durationMs: 18,
            success: true,
            callId: 'c1',
          ),
          OxToolCallTrace(
            id: 't2',
            toolName: 'shell_exec',
            argsSummary: '{"cmd":"flutter test"}',
            outputSummary: longOutput,
            durationMs: 420,
            success: true,
            callId: 'c2',
          ),
        ],
      );

      await tester.pumpWidget(
        OxMotionScope(
          config: const OxMotionConfig(reduceMotion: true),
          child: OxThemeScope(
            tokens: OxThemes.obsidianGlass,
            child: MaterialApp(
              home: Scaffold(
                body: SingleChildScrollView(
                  padding: const EdgeInsets.all(14),
                  child: OxToolCallCard(
                    message: msg,
                    expanded: true,
                    highlighted: false,
                    onToggle: () {},
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('1. 检索记忆'), findsOneWidget);
      expect(find.text('2. 执行终端命令'), findsOneWidget);
      expect(find.text('展开全部（共 10 行）'), findsOneWidget);

      await tester.tap(find.text('展开全部（共 10 行）'));
      await tester.pumpAndSettle();
      expect(find.text('收起内容'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('OxThinkingCard 长思考展开支持「全屏阅读」弹窗', (tester) async {
      final longThinking = '逐步排查每个子页面的字号、边距、热区与动效阻尼参数。' * 12;

      await tester.pumpWidget(
        OxMotionScope(
          config: const OxMotionConfig(reduceMotion: true),
          child: OxThemeScope(
            tokens: OxThemes.paperInk,
            child: MaterialApp(
              home: Scaffold(
                body: SingleChildScrollView(
                  padding: const EdgeInsets.all(14),
                  child: OxThinkingCard(
                    thinkingText: longThinking,
                    expanded: true,
                    onToggle: () {},
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('全屏阅读'), findsOneWidget);
      await tester.tap(find.text('全屏阅读'));
      await tester.pumpAndSettle();
      expect(find.textContaining('完整思考过程（'), findsOneWidget);
      expect(find.text('复制完整思考过程'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('OxV4DevicesPage 在 360dp × 1.5x 大字号下总览与配对页零溢出', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final providers = OxAppProviders();
      addTearDown(providers.dispose);

      await tester.pumpWidget(
        OxMotionScope(
          config: const OxMotionConfig(reduceMotion: true),
          child: OxThemeScope(
            tokens: OxThemes.obsidianGlass,
            child: MaterialApp(
              home: MediaQuery(
                data: const MediaQueryData(
                  size: Size(360, 780),
                  textScaler: TextScaler.linear(1.5),
                ),
                child: Scaffold(
                  body: OxV4DevicesPage(providers: providers),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('设备'), findsOneWidget);
      expect(find.text('扫描局域网'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.tap(find.text('配对设备'));
      await tester.pumpAndSettle();
      expect(find.text('设备配对'), findsOneWidget);
      expect(find.text('验证'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
