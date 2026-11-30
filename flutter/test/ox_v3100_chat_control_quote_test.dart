import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';
import 'package:orionekox/features/chat/message_branches_page.dart';
import 'package:ox_chat/ox_chat.dart';

void main() {
  group('v3.10.0 对话快捷控制中心、浮动引用条、长按菜单与分支对比回归契约', () {
    testWidgets('快捷切换面板支持一键采样风格、实时思考强度与引用浮条', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final providers = OxAppProviders();
      addTearDown(providers.dispose);
      providers.upsertProvider(
        const OxProviderConfig(
          id: 'deepseek',
          name: 'DeepSeek',
          endpoint: 'https://api.deepseek.com/v1',
          models: <String>['deepseek-chat', 'deepseek-reasoner'],
          selectedModel: 'deepseek-reasoner',
          apiKey: 'sk-test-v3100',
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
        OxChatMessage(id: 'u1', isUser: true, text: '帮我分析渲染架构'),
        OxChatMessage(
          id: 'a1',
          isUser: false,
          text: '建议采用物理弹簧与分层隔离，确保 120Hz 零掉帧。',
          backend: 'deepseek-reasoner',
          timestampLabel: '20:45',
        ),
      ]);

      await tester.pumpWidget(
        OxMotionScope(
          config: const OxMotionConfig(reduceMotion: true),
          child: OxThemeScope(
            tokens: OxThemes.obsidianGlass,
            child: MaterialApp(
              home: Scaffold(
                body: ChatWorkbenchPage(
                  providers: providers,
                  runtime: runtime,
                  showTopBar: false,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 1. 点击消息操作栏「引用」浮出 OxQuoteBanner
      await tester.tap(find.bySemanticsLabel('引用'));
      await tester.pumpAndSettle();
      expect(find.byType(OxQuoteBanner), findsOneWidget);
      expect(find.textContaining('引用 '), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('清除引用'));
      await tester.pumpAndSettle();
      expect(runtime.currentQuote, isNull);
      final question = find.text('帮我分析渲染架构');
      await tester.ensureVisible(question);
      await tester.longPress(question);
      await tester.pumpAndSettle();
      await tester.tap(find.text('引用回复'));
      await tester.pumpAndSettle();
      expect(tester.widget<OxQuoteBanner>(find.byType(OxQuoteBanner)).excerpt, '帮我分析渲染架构');
      final session = runtime.activeSessionId;
      runtime.createSession('接下来的讨论', agentId: runtime.activeSession.agentId);
      await tester.pumpAndSettle();
      expect(find.byType(OxQuoteBanner), findsNothing);
      runtime.switchSession(session);
      await tester.pumpAndSettle();
      expect(tester.widget<OxQuoteBanner>(find.byType(OxQuoteBanner)).excerpt, '帮我分析渲染架构');


      // 2. v4.5.0 对话页移除输入栏快捷模型胶囊，保持输入区简洁聚焦
      expect(find.text('快速切换模型与推理参数'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('MessageBranchesPage 展示字数计量与复制按钮且 360dp 大字零溢出', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        OxMotionScope(
          config: const OxMotionConfig(reduceMotion: true),
          child: OxThemeScope(
            tokens: OxThemes.paperInk,
            child: MaterialApp(
              home: MediaQuery(
                data: const MediaQueryData(
                  size: Size(360, 780),
                  textScaler: TextScaler.linear(1.35),
                ),
                child: const MessageBranchesPage(),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('消息分支对比'), findsOneWidget);
      expect(find.text('复制此版本'), findsWidgets);
      expect(find.textContaining('字'), findsWidgets);
      expect(tester.takeException(), isNull);
    });
  });
}
