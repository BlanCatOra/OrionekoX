import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/features/agent/agent_workspace_page.dart';
import 'package:orionekox/features/appearance/widgets/chat_style_panel.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';
import 'package:orionekox/features/life/ox_v4_apps_desk_page.dart';
import 'package:orionekox/features/providers/providers_page.dart';

void main() {
  group('v3.5.0 360dp 窄屏 × 1.5x 极限字号 × 四主题零溢出压力测试', () {
    final themes = <String, OxThemeTokens>{
      'paperInk': OxThemes.paperInk,
      'obsidianGlass': OxThemes.obsidianGlass,
      'terminalMono': OxThemes.terminalMono,
      'orreryAstral': OxThemes.orreryAstral,
    };

    for (final entry in themes.entries) {
      testWidgets('${entry.key} 四大核心升级页在 360dp × 1.5x 字号下零溢出零异常', (tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final providers = OxAppProviders();
        addTearDown(providers.dispose);
        providers.updateUserNickname('林晚 · 长昵称压力测试');
        providers.updateUserAvatar('emoji:🌙');
        providers.upsertProvider(
          const OxProviderConfig(
            id: 'deepseek',
            name: 'DeepSeek',
            endpoint: 'https://api.deepseek.com/v1',
            models: <String>[
              'deepseek-chat',
              'deepseek-reasoner',
              'deepseek-v3.2',
              'deepseek-r1-0528',
              'deepseek-coder-v2',
              'deepseek-prover-v2',
              'deepseek-vl2',
            ],
            selectedModel: 'deepseek-reasoner',
            apiKey: 'sk-stress-key',
            temperature: 0.65,
            topP: 0.92,
            presencePenalty: 0.2,
            frequencyPenalty: 0.1,
          ),
        );
        providers.setActiveProvider('deepseek');

        final runtime = OxChatRuntimeController(
          appProviders: providers,
          seedInitialDemo: false,
        );
        addTearDown(runtime.dispose);
        runtime.renameActiveSession('超长会话标题在窄屏与大字号下应当优雅换行而不发生溢出');
        runtime.messages.addAll(<OxChatMessage>[
          OxChatMessage(
            id: 'u_s1',
            isUser: true,
            text: '请检查思考卡、工具卡、审批卡片和 Markdown 表格在极限字号下的排版表现。',
            timestampLabel: '19:45',
          ),
          OxChatMessage(
            id: 'a_s1',
            isUser: false,
            thinkingText: '正在逐项验证 360dp 宽度与 1.5x 字号缩放下的文字换行与按钮触控热区。',
            toolChain: const <OxToolCallTrace>[
              OxToolCallTrace(
                id: 'tc_s1',
                toolName: 'memory_search',
                argsSummary: '{"query":"极限字号验证","limit":5}',
                outputSummary: '{"status":"ok","items":3}',
                durationMs: 18,
                success: true,
              ),
            ],
            approvalStatus: OxApprovalStatus.pending,
            text: '检查完成：\n\n| 项目 | 结果 |\n| --- | --- |\n| 布局 | 零溢出 |',
            outputTokens: 164,
            latencyMs: 880,
            timestampLabel: '19:46',
          ),
        ]);

        final scaledTokens = entry.value.withAccessibility(
          fontScale: 1.5,
          highContrast: true,
        );

        Future<void> pumpScene(Widget child) async {
          await tester.pumpWidget(
            MediaQuery(
              data: const MediaQueryData(
                size: Size(360, 800),
                textScaler: TextScaler.linear(1.25),
              ),
              child: OxMotionScope(
                config: const OxMotionConfig(reduceMotion: true),
                child: MaterialApp(
                  theme: OxThemes.toMaterialTheme(scaledTokens),
                  home: OxThemeScope(tokens: scaledTokens, child: child),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
        }

        // 1. 对话工作台（含思考卡、工具卡、审批卡、头像昵称、表格、操作栏）
        await pumpScene(
          ChatWorkbenchPage(
            providers: providers,
            runtime: runtime,
            onOpenTerminalFromToolCard: (_, _) {},
            onOpenToolChain: (_, _) {},
          ),
        );
        expect(find.text('检索记忆'), findsOneWidget);

        // 2. 对话样式与布局实时预览面板
        await pumpScene(
          Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: ChatStylePanel(providers: providers),
            ),
          ),
        );
        expect(find.text('对话样式与布局'), findsOneWidget);

        // 3. Provider 与高级参数页
        await pumpScene(ProvidersPage(providersState: providers));
        expect(find.text('Provider'), findsWidgets);

        // 4. Agent 工作台 & 应用桌面
        await pumpScene(AgentWorkspacePage(providers: providers, runtime: runtime));
        expect(find.text('Agent'), findsOneWidget);

        await pumpScene(
          Scaffold(
            body: OxV4AppsDeskPage(
              providers: providers,
              onOpenChat: () {},
              onOpenTerminal: () {},
              onOpenMemory: () {},
            ),
          ),
        );
        expect(find.text('尚未添加桌面应用'), findsOneWidget);

        await tester.pumpWidget(const SizedBox.shrink());
        expect(tester.takeException(), isNull);
      });
    }
  });
}
