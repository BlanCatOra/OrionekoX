import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/message_detail_page.dart';
import 'package:orionekox/features/chat/session_list_page.dart';
import 'package:orionekox/features/chat/session_settings_page.dart';
import 'package:orionekox/features/search/search_page.dart';

void main() {
  Widget wrap(
    Widget child, {
    OxThemeTokens? tokens,
    double textScale = 1.0,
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

  group('v3.6.0 全局搜索、消息详情检查器与会话中心回归契约', () {
    testWidgets('SearchPage 透传 sessionId/messageId/agentId 并支持最近会话快速直达', (
      tester,
    ) async {
      final providers = OxAppProviders();
      addTearDown(providers.dispose);
      final runtime = OxChatRuntimeController();
      addTearDown(runtime.dispose);

      runtime.createSession('架构优化讨论', agentId: 'ox');
      final sId = runtime.activeSessionId;
      runtime.messages.add(
        OxChatMessage(
          id: 'msg_hit_1',
          isUser: false,
          text: '建议在列表项外层包裹 RepaintBoundary 保持 120Hz 流畅。',
        ),
      );

      SearchResultHit? navigated;
      await tester.pumpWidget(
        wrap(
          SearchPage(
            providers: providers,
            runtime: runtime,
            onNavigateHit: (hit) => navigated = hit,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 空查询下保持极简搜索态，不堆叠冗余「最近会话」
      expect(find.text('最近会话'), findsNothing);

      // 输入关键词检索消息，验证命中计数与精确跳转元数据
      await tester.enterText(find.byType(TextField).first, 'RepaintBoundary');
      await tester.pumpAndSettle();

      expect(find.textContaining('共 1 条'), findsOneWidget);
      await tester.tap(find.text('架构优化讨论').first);
      await tester.pumpAndSettle();

      expect(navigated, isNotNull);
      expect(navigated!.sessionId, sId);
      expect(navigated!.messageId, 'msg_hit_1');
      expect(tester.takeException(), isNull);
    });

    testWidgets('MessageDetailPage 展示真实耗时/思考过程/友好工具名且无假数据泄露', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final runtime = OxChatRuntimeController();
      addTearDown(runtime.dispose);

      runtime.messages.add(
        OxChatMessage(
          id: 'msg_inspect',
          isUser: false,
          text: '优化完成。',
          rawMarkdown: '**优化完成。**',
          thinkingText: '先检索记忆，再核对渲染树。',
          backend: 'deepseek-reasoner',
          deliveryState: 'sent',
          inputTokens: 0,
          outputTokens: 0,
          latencyMs: 1420,
          toolChain: const <OxToolCallTrace>[
            OxToolCallTrace(
              id: 't1',
              toolName: 'memory_search',
              argsSummary: '{"query":"fps"}',
              outputSummary: '命中 2 条记录',
              durationMs: 28,
              success: true,
              callId: 'c1',
            ),
          ],
        ),
      );

      await tester.pumpWidget(
        wrap(
          MessageDetailPage(runtime: runtime, messageId: 'msg_inspect'),
          textScale: 1.35,
        ),
      );
      await tester.pumpAndSettle();

      // 绝不泄露旧假数据
      expect(find.textContaining('1,420 tok'), findsNothing);
      expect(find.textContaining('workspace_reader'), findsNothing);
      // 本地化状态与真实思考/工具信息
      expect(find.text('已完成'), findsOneWidget);
      expect(find.textContaining('1.42s'), findsWidgets);
      expect(find.textContaining('思考过程'), findsOneWidget);
      expect(find.textContaining('检索记忆（memory_search）'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('SessionSettingsPage 与 SessionListPage 展示助手头像、导出入口且 360dp 大字零溢出', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final providers = OxAppProviders();
      addTearDown(providers.dispose);
      final runtime = OxChatRuntimeController(
        appProviders: providers,
        seedInitialDemo: false,
      );
      addTearDown(runtime.dispose);

      runtime.messages.add(
        OxChatMessage(
          id: 'm1',
          isUser: true,
          text: '你好，帮我总结今天进度',
        ),
      );

      await tester.pumpWidget(
        wrap(
          SessionSettingsPage(providers: providers, runtime: runtime),
          tokens: OxThemes.paperInk,
          textScale: 1.35,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('会话设置'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('此会话的工具权限'),
        240,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('此会话的工具权限'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('导出会话'),
        240,
        scrollable: find.byType(Scrollable).first,
      );
      await Scrollable.ensureVisible(tester.element(find.text('导出会话')), alignment: 0.5);
      await tester.pumpAndSettle();
      await tester.tap(find.text('导出会话'));
      await tester.pumpAndSettle();
      expect(find.text('Markdown'), findsOneWidget);
      expect(find.text('JSON'), findsOneWidget);
      expect(find.text('保存文件'), findsOneWidget);
      Navigator.of(tester.element(find.text('保存文件'))).pop();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(
        wrap(
          SessionListPage(providers: providers, runtime: runtime),
          tokens: OxThemes.obsidianGlass,
          textScale: 1.35,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(OxAvatar), findsWidgets);
      expect(find.text('当前'), findsOneWidget);
      expect(find.textContaining('帮我总结今天进度'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
