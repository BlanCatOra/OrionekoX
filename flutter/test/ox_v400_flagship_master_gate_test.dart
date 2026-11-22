import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/features/about/about_page.dart';
import 'package:orionekox/features/agent/agent_detail_page.dart';
import 'package:orionekox/features/agent/agent_stats_page.dart';
import 'package:orionekox/features/agent/persona_editor_page.dart';
import 'package:orionekox/features/appearance/appearance_center_page.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';
import 'package:orionekox/features/chat/message_branches_page.dart';
import 'package:orionekox/features/chat/message_detail_page.dart';
import 'package:orionekox/features/chat/session_list_page.dart';
import 'package:orionekox/features/chat/session_settings_page.dart';
import 'package:orionekox/features/context_governance/context_governance_page.dart';
import 'package:orionekox/features/cross_platform/ox_v4_devices_page.dart';
import 'package:orionekox/features/data_security/data_overview_page.dart';
import 'package:orionekox/features/life/ox_v4_apps_desk_page.dart';
import 'package:orionekox/features/providers/providers_page.dart';
import 'package:orionekox/features/search/search_page.dart';
import 'package:orionekox/features/tools/tool_execution_chain_page.dart';

void main() {
  group('v4.0.0 全站十四大核心页面 × 四套主题 × 360dp × 1.5x 大字旗舰零溢出总门禁', () {
    final themes = <String, OxThemeTokens>{
      'paperInk': OxThemes.paperInk,
      'obsidianGlass': OxThemes.obsidianGlass,
      'terminalMono': OxThemes.terminalMono,
      'orreryAstral': OxThemes.orreryAstral,
    };

    for (final entry in themes.entries) {
      testWidgets('${entry.key} 全站 14 页 360dp × 1.5x 零溢出零异常', (tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final providers = OxAppProviders();
        addTearDown(providers.dispose);
        providers.updateUserNickname('林晚');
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
            apiKey: 'sk-v400-master-gate',
            supportsThinking: true,
            supportsVision: true,
            supportsTools: true,
          ),
        );
        providers.setActiveProvider('deepseek');

        final runtime = OxChatRuntimeController(
          appProviders: providers,
          seedInitialDemo: false,
        );
        addTearDown(runtime.dispose);
        runtime.messages.addAll(<OxChatMessage>[
          OxChatMessage(
            id: 'u_v4',
            isUser: true,
            text: '校验全站 14 个升级页面的布局与排版稳定性。',
            timestampLabel: '21:00',
          ),
          OxChatMessage(
            id: 'a_v4',
            isUser: false,
            text: '已完成全站 14 页四主题压力校验：\n\n| 模块 | 状态 |\n|---|---|\n| 对话 | 通过 |\n| 外观 | 通过 |',
            rawMarkdown: '**已完成全站 14 页四主题压力校验**',
            thinkingText: '核对所有字号缩放、热区、边界与动效退化路径。',
            backend: 'deepseek-reasoner',
            timestampLabel: '21:01',
            latencyMs: 920,
            inputTokens: 412,
            outputTokens: 188,
            branches: const <String>['版本一内容', '版本二内容'],
            branchIndex: 1,
            toolChain: const <OxToolCallTrace>[
              OxToolCallTrace(
                id: 'tc_1',
                toolName: 'memory_search',
                argsSummary: '{"query":"design"}',
                outputSummary: '命中 3 条记录',
                durationMs: 22,
                success: true,
                callId: 'c1',
              ),
              OxToolCallTrace(
                id: 'tc_2',
                toolName: 'shell_exec',
                argsSummary: '{"cmd":"flutter test"}',
                outputSummary: 'All tests passed',
                durationMs: 310,
                success: true,
                callId: 'c2',
              ),
            ],
          ),
        ]);

        final pages = <({String name, Widget page})>[
          (
            name: 'ChatWorkbenchPage',
            page: Scaffold(
              body: ChatWorkbenchPage(
                providers: providers,
                runtime: runtime,
                showTopBar: false,
              ),
            ),
          ),
          (
            name: 'AppearanceCenterPage',
            page: AppearanceCenterPage(
              themeController: providers.themeController,
              providers: providers,
            ),
          ),
          (
            name: 'ProvidersPage',
            page: ProvidersPage(providersState: providers),
          ),
          (
            name: 'SearchPage',
            page: SearchPage(providers: providers, runtime: runtime),
          ),
          (
            name: 'MessageDetailPage',
            page: MessageDetailPage(runtime: runtime, messageId: 'a_v4'),
          ),
          (
            name: 'MessageBranchesPage',
            page: MessageBranchesPage(runtime: runtime, messageId: 'a_v4'),
          ),
          (
            name: 'SessionSettingsPage',
            page: SessionSettingsPage(providers: providers, runtime: runtime),
          ),
          (
            name: 'SessionListPage',
            page: SessionListPage(providers: providers, runtime: runtime),
          ),
          (
            name: 'AgentDetailPage',
            page: AgentDetailPage(
              providers: providers,
              agentId: providers.currentAgentId,
              runtime: runtime,
            ),
          ),
          (
            name: 'AgentStatsPage',
            page: AgentStatsPage(providers: providers, runtime: runtime),
          ),
          (
            name: 'PersonaEditorPage',
            page: PersonaEditorPage(providers: providers),
          ),
          (
            name: 'ContextGovernancePage',
            page: ContextGovernancePage(runtime: runtime),
          ),
          (
            name: 'ToolExecutionChainPage',
            page: ToolExecutionChainPage(
              providers: providers,
              runtime: runtime,
            ),
          ),
          (
            name: 'OxV4DevicesPage',
            page: Scaffold(body: OxV4DevicesPage(providers: providers)),
          ),
          (
            name: 'OxV4AppsDeskPage',
            page: Scaffold(body: OxV4AppsDeskPage(providers: providers)),
          ),
          (
            name: 'AboutPage',
            page: const AboutPage(),
          ),
          (
            name: 'DataOverviewPage',
            page: DataOverviewPage(providers: providers, runtime: runtime),
          ),
        ];

        for (final item in pages) {
          await tester.pumpWidget(
            OxMotionScope(
              config: const OxMotionConfig(reduceMotion: true),
              child: OxThemeScope(
                tokens: entry.value,
                child: MaterialApp(
                  home: MediaQuery(
                    data: const MediaQueryData(
                      size: Size(360, 800),
                      textScaler: TextScaler.linear(1.5),
                    ),
                    child: item.page,
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(
            tester.takeException(),
            isNull,
            reason: '${entry.key} / ${item.name} 在 360dp × 1.5x 下产生异常或溢出',
          );
        }
      });
    }
  });
}
