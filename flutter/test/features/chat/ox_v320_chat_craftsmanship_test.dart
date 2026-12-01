import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';
import 'package:orionekox/features/chat/widgets/ox_thinking_card.dart';
import 'package:orionekox/features/chat/widgets/ox_tool_call_card.dart';

Widget _host(Widget child, {bool dark = false}) {
  final tokens = dark ? OxThemes.obsidianGlass : OxThemes.paperInk;
  return OxMotionScope(
    config: const OxMotionConfig(reduceMotion: true),
    child: MaterialApp(
      theme: OxThemes.toMaterialTheme(tokens),
      home: OxThemeScope(
        tokens: tokens,
        child: Scaffold(body: child),
      ),
    ),
  );
}

void main() {
  group('v3.2.0 对话核心体验（头像/昵称/思考卡/工具卡/自动标题/持久化）', () {
    test('OxChatRuntimeController.suggestSessionTitle 清洗标记并优雅截断', () {
      expect(
        OxChatRuntimeController.suggestSessionTitle('# 如何优化 Flutter 滚动帧率？\n第二行'),
        '如何优化 Flutter 滚动帧率？',
      );
      expect(
        OxChatRuntimeController.suggestSessionTitle(
          '这是一段超过十八个字的长标题请求用来验证截断逻辑是否正常',
        ),
        '这是一段超过十八个字的长标题请求用来…',
      );
      expect(OxChatRuntimeController.suggestSessionTitle('   \n  '), '');
      expect(
        OxChatRuntimeController.suggestSessionTitle('Please open ORI-090.'),
        'Please open ORI-090.',
      );
    });

    test('OxToolPresentation 与审批状态文案完全本地化且语义清晰', () {
      expect(OxToolPresentation.resolve('memory_search').title, '检索记忆');
      expect(OxToolPresentation.resolve('desk_pet_set_svg').title, '更新陪伴形象');
      expect(OxToolPresentation.resolve('shell_exec').title, '执行终端命令');
      expect(
        OxToolPresentation.resolve('mcp__github__list_issues').title,
        'github · list_issues',
      );
      expect(oxApprovalStatusLabel(OxApprovalStatus.approved), '已批准执行');
      expect(oxApprovalStatusLabel(OxApprovalStatus.rejected), '已拒绝执行');
      expect(oxApprovalStatusLabel(OxApprovalStatus.timeout), '审批已超时');
    });

    test('用户资料、对话外观设置与智能体头像完整持久化往返', () async {
      final dir = await Directory.systemTemp.createTemp('ox_v320_persist_');
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });
      final path = '${dir.path}${Platform.pathSeparator}state.json';
      final p1 = OxAppProviders(persistence: OxPersistenceService(filePath: path));
      p1.updateUserNickname('星云旅者');
      p1.updateUserAvatar('emoji:🦊');
      p1.updateShowChatAvatars(false);
      p1.updateShowChatTimestamps(false);
      p1.updateShowChatTokenStats(false);
      p1.updateChatBubbleStyle('bubble');
      p1.updateChatDensity('relaxed');
      p1.upsertAgent(
        const OxAgentSummary(
          id: 'ox',
          name: 'Ox 助手',
          avatar: 'color:#2F6F6D',
          pinned: true,
          builtIn: true,
        ),
      );
      p1.dispose();

      final p2 = OxAppProviders(persistence: OxPersistenceService(filePath: path))
        ..restoreFromDisk();
      addTearDown(p2.dispose);
      expect(p2.userNickname, '星云旅者');
      expect(p2.userAvatar, 'emoji:🦊');
      expect(p2.showChatAvatars, isFalse);
      expect(p2.showChatTimestamps, isFalse);
      expect(p2.showChatTokenStats, isFalse);
      expect(p2.chatBubbleStyle, 'bubble');
      expect(p2.chatDensity, 'relaxed');
      expect(p2.resolveAgent('ox').avatar, 'color:#2F6F6D');
    });

    testWidgets('OxAvatar 支持首字、Emoji、自定义色值与缺失图片降级', (tester) async {
      await tester.pumpWidget(
        _host(
          const Row(
            children: [
              OxAvatar(name: '星云', size: 36),
              OxAvatar(name: '星云', avatarSpec: 'emoji:🐱', size: 36),
              OxAvatar(name: 'Ox', avatarSpec: 'color:#2F6F6D', size: 36),
              OxAvatar(
                name: '回退',
                avatarSpec: 'image:/nonexistent/avatar_404.png',
                size: 36,
              ),
            ],
          ),
        ),
      );

      expect(find.text('星'), findsOneWidget);
      expect(find.text('🐱'), findsOneWidget);
      expect(find.text('O'), findsOneWidget);
      expect(find.text('回'), findsOneWidget);
    });

    testWidgets('姓名头像使用完整的首个字形并保留空名和大小写规则', (tester) async {
      await tester.pumpWidget(
        _host(
          const Row(
            children: [
              OxAvatar(name: '  👩🏽‍💻小林'),
              OxAvatar(name: '🇫🇷书店', avatarSpec: 'color:#2F6F6D'),
              OxAvatar(name: 'e\u0301lodie', avatarSpec: 'image:missing-avatar.png'),
              OxAvatar(name: 'almond'),
              OxAvatar(name: ' '),
              OxAvatar(name: '', isAssistant: true),
            ],
          ),
        ),
      );
      for (final initial in ['👩🏽‍💻', '🇫🇷', 'E\u0301', 'A', '我', 'O']) {
        expect(find.text(initial), findsOneWidget, reason: initial);
      }
    });

    testWidgets('OxThinkingCard 展示流式预览、完成折叠、字数计量与一键复制', (tester) async {
      var expanded = false;
      await tester.pumpWidget(
        _host(
          StatefulBuilder(
            builder: (context, setState) => OxThinkingCard(
              thinkingText: '第一步先分析依赖图，第二步确认核心组件的字号与圆角令牌一致。',
              expanded: expanded,
              onToggle: () => setState(() => expanded = !expanded),
            ),
          ),
        ),
      );

      expect(find.text('思考过程 · 展开'), findsOneWidget);
      expect(find.textContaining('字'), findsOneWidget);

      await tester.tap(find.text('思考过程 · 展开'));
      await tester.pumpAndSettle();
      expect(find.text('思考过程 · 收起'), findsOneWidget);
      expect(find.text('复制思考'), findsOneWidget);
    });

    testWidgets('OxToolCallCard 展示记忆的中文标题与 JSON 参数输出', (tester) async {
      var expanded = false;
      final msg = OxChatMessage(
        id: 'm_tool',
        isUser: false,
        text: '已查到相关记录。',
        toolChain: <OxToolCallTrace>[
          const OxToolCallTrace(
            id: 'tc_1',
            toolName: 'memory_search',
            argsSummary: '{"query":"主题配色","limit":5}',
            outputSummary: '{"hits":2,"top":"纸墨阅读"}',
            durationMs: 28,
            success: true,
          ),
        ],
      );

      await tester.pumpWidget(
        _host(
          StatefulBuilder(
            builder: (context, setState) => OxToolCallCard(
              message: msg,
              expanded: expanded,
              highlighted: false,
              onToggle: () => setState(() => expanded = !expanded),
              onOpenTerminal: () {},
            ),
          ),
          dark: true,
        ),
      );

      expect(find.text('检索记忆'), findsOneWidget);
      expect(find.text('memory_search'), findsNothing);
      expect(find.text('已完成'), findsOneWidget);
      expect(find.text('28ms'), findsOneWidget);
      expect(find.byTooltip('打开终端'), findsNothing);

      await tester.tap(find.text('检索记忆'));
      await tester.pumpAndSettle();
      expect(find.text('memory_search'), findsOneWidget);
      expect(find.text('输入参数'), findsOneWidget);
      expect(find.text('执行结果'), findsOneWidget);

    });

    testWidgets('ChatWorkbenchPage 完整呈现用户/助手头像昵称、思考卡、工具卡、审批卡片与快捷操作栏',
        (tester) async {
      final providers = OxAppProviders();
      addTearDown(providers.dispose);
      providers.updateUserNickname('林晚');
      providers.updateUserAvatar('emoji:🌙');
      providers.upsertProvider(
        const OxProviderConfig(
          id: 'deepseek',
          name: 'DeepSeek',
          endpoint: 'https://api.deepseek.com/v1',
          models: <String>['deepseek-chat', 'deepseek-reasoner'],
          selectedModel: 'deepseek-reasoner',
          apiKey: 'sk-demo-key',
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
          id: 'u_1',
          isUser: true,
          text: '帮我检索记忆并检查服务状态',
          timestampLabel: '18:30',
        ),
        OxChatMessage(
          id: 'a_1',
          isUser: false,
          thinkingText: '需要先调用记忆检索工具，确认历史配置后再给出清晰步骤。',
          toolChain: <OxToolCallTrace>[
            const OxToolCallTrace(
              id: 'tc_1',
              toolName: 'memory_search',
              argsSummary: '{"query":"服务状态"}',
              outputSummary: '命中 1 条记录',
              durationMs: 19,
              success: true,
            ),
          ],
          approvalStatus: OxApprovalStatus.approved,
          text: '已完成检查，一切正常。',
          outputTokens: 128,
          latencyMs: 920,
          timestampLabel: '18:31',
        ),
      ]);

      await tester.pumpWidget(
        _host(
          ChatWorkbenchPage(
            providers: providers,
            runtime: runtime,
            showTopBar: false,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('林晚'), findsOneWidget);
      expect(find.text('🌙'), findsOneWidget);
      expect(find.text('Ox 助手'), findsOneWidget);
      expect(find.text('思考过程 · 展开'), findsOneWidget);
      expect(find.text('检索记忆'), findsOneWidget);
      final approval = find.text('已批准执行');
      expect(approval, findsNothing);
      expect(
        tester.getTopLeft(find.text('思考过程 · 展开')).dx,
        closeTo(tester.getTopLeft(find.text('检索记忆')).dx, 0.01),
      );
      await tester.tap(find.text('检索记忆'));
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: find.byType(OxToolCallCard), matching: approval),
        findsOneWidget,
      );
      expect(
        tester.getTopLeft(approval).dy,
        greaterThan(tester.getBottomLeft(find.text('执行结果')).dy),
      );
      expect(
        tester.getTopLeft(approval).dx,
        closeTo(tester.getTopLeft(find.text('memory_search')).dx, 0.01),
      );
      await tester.tap(find.text('检索记忆').first);
      await tester.pumpAndSettle();
      expect(approval, findsNothing);
      expect(find.bySemanticsLabel('重生成'), findsOneWidget);
      expect(find.bySemanticsLabel('引用'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('更多'));
      await tester.pumpAndSettle();
      expect(find.text('查看消息详情'), findsOneWidget);
    });

    for (final (status, label) in [
      (OxApprovalStatus.approved, '已批准执行'),
      (OxApprovalStatus.rejected, '已拒绝执行'),
      (OxApprovalStatus.timeout, '审批已超时'),
    ]) {
      testWidgets('仅存审批状态的旧消息可在工具卡中查看：${status.name}', (tester) async {
        final providers = OxAppProviders();
        final runtime = OxChatRuntimeController(
          appProviders: providers,
          seedInitialDemo: false,
        );
        addTearDown(providers.dispose);
        addTearDown(runtime.dispose);
        runtime.messages.add(
          OxChatMessage.fromJson({
            'id': 'saved-approval',
            'text': '文件操作已处理。',
            'approvalStatus': status.name,
          }),
        );

        await tester.pumpWidget(
          _host(
            ChatWorkbenchPage(
              providers: providers,
              runtime: runtime,
              showTopBar: false,
            ),
          ),
        );
        await tester.pumpAndSettle();

        final title = find.text('工具审批');
        final receipt = find.text(label);
        final card = find.byType(OxToolCallCard);
        expect(title, findsOneWidget);
        expect(receipt, findsNothing);
        expect(find.text('文件操作已处理。'), findsOneWidget);
        expect(find.text('已完成'), findsNothing);

        await tester.tap(title);
        await tester.pumpAndSettle();
        expect(find.descendant(of: card, matching: receipt), findsOneWidget);
        await tester.tap(title);
        await tester.pumpAndSettle();
        expect(receipt, findsNothing);
      });
    }
  });
}
