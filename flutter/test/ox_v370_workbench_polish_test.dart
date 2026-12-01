import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/agent/agent_detail_page.dart';
import 'package:orionekox/features/agent/persona_editor_page.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/context_governance/context_governance_page.dart';
import 'package:orionekox/features/tools/tool_execution_chain_page.dart';
import 'package:ox_motion/ox_motion.dart';

void main() {
  Widget wrap(
    Widget child, {
    OxThemeTokens? tokens,
    double textScale = 1.35,
  }) {
    return OxMotionScope(
      config: const OxMotionConfig(reduceMotion: true),
      child: OxThemeScope(
        tokens: tokens ?? OxThemes.obsidianGlass,
        child: MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(
              size: const Size(360, 780),
              textScaler: TextScaler.linear(textScale),
            ),
            child: child,
          ),
        ),
      ),
    );
  }

  group('v3.7.0 助手详情、人设编辑器、工具中心与上下文可视化回归契约', () {
    testWidgets('AgentDetailPage 展示助手头像和指标，保留独立的采样配置', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final providers = OxAppProviders();
      addTearDown(providers.dispose);
      providers.upsertAgent(providers.currentAgent.copyWith(model: 'studio-text', temperature: 0.25));
      final runtime = OxChatRuntimeController();
      addTearDown(runtime.dispose);

      await tester.pumpWidget(
        wrap(
          AgentDetailPage(
            providers: providers,
            agentId: providers.currentAgentId,
            runtime: runtime,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(OxAvatar), findsOneWidget);
      expect(find.text('会话'), findsOneWidget);
      expect(find.text('长期记忆'), findsOneWidget);
      expect(find.text('SESSIONS'), findsNothing);
      expect(find.text('MEMORIES'), findsNothing);

      expect(find.text('精准严谨'), findsNothing);
      expect(
        providers.resolveAgent(providers.currentAgentId).temperature,
        closeTo(0.25, 0.001),
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('PersonaEditorPage 支持模块化编辑、变量插入、OX.md 与合成预览复制', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final providers = OxAppProviders();
      addTearDown(providers.dispose);

      await tester.pumpWidget(
        wrap(
          PersonaEditorPage(providers: providers),
          tokens: OxThemes.paperInk,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('OX.md'), findsWidgets);

      await tester.tap(find.text('共享资料'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(providers.promptModules.first.title));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('模块选项'));
      await tester.tap(find.text('模块选项'));
      await tester.pumpAndSettle();
      expect(find.text('选择变量'), findsOneWidget);
      await tester.ensureVisible(find.text('保存模块'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('保存模块'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('预览'));
      await tester.pumpAndSettle();
      final prompt = providers.composeModularSystemPrompt(providers.currentAgent);
      expect(find.text('共 ${prompt.characters.length} 字'), findsOneWidget);
      expect(find.text('复制合成提示词'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('ToolExecutionChainPage 展示权限策略、自定义友好中文工具名与等宽标识，调用记录带耗时', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final providers = OxAppProviders();
      addTearDown(providers.dispose);
      final runtime = OxChatRuntimeController();
      addTearDown(runtime.dispose);
      runtime.messages.add(
        OxChatMessage(
          id: 'm_tool',
          isUser: false,
          text: '已查询记忆',
          toolChain: const <OxToolCallTrace>[
            OxToolCallTrace(
              id: 'tc1',
              toolName: 'memory_search',
              argsSummary: '{"query":"design"}',
              outputSummary: '命中 3 条',
              durationMs: 31,
              success: true,
              callId: 'call_1',
            ),
          ],
        ),
      );

      await tester.pumpWidget(
        wrap(
          ToolExecutionChainPage(providers: providers, runtime: runtime),
        ),
      );
      await tester.pumpAndSettle();

      // 切换至「自定义」模式展开完整工具清单
      await tester.tap(find.text('自定义'));
      await tester.pumpAndSettle();
      expect(find.text('memory_search'), findsWidgets);

      await tester.tap(find.text('调用记录'));
      await tester.pumpAndSettle();
      expect(find.text('检索记忆'), findsOneWidget);
      expect(find.text('31ms'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('ContextGovernancePage 展示物理进度条与保留/待压缩实时标注', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final runtime = OxChatRuntimeController();
      addTearDown(runtime.dispose);
      for (var i = 0; i < 6; i++) {
        runtime.messages.add(
          OxChatMessage(
            id: 'm_$i',
            isUser: i.isEven,
            text: '第 ${i + 1} 条测试对话内容，用来验证上下文压缩预览。',
          ),
        );
      }

      await tester.pumpWidget(
        wrap(
          ContextGovernancePage(runtime: runtime),
          tokens: OxThemes.paperInk,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(OxSpringProgressBar), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('待压缩').first,
        220,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('待压缩'), findsWidgets);
      expect(find.text('保留'), findsWidgets);
      expect(tester.takeException(), isNull);
    });
  });
}
