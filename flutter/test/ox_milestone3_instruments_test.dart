import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/features/appearance/theme_presets_page.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';
import 'package:orionekox/features/chat/session_list_page.dart';
import 'package:orionekox/features/memory/memory_workbench_page.dart';

Widget _host(
  Widget child, {
  OxThemeVariant variant = OxThemeVariant.orreryAstral,
  double textScale = 1.0,
}) {
  return MaterialApp(
    home: OxThemeHost(
      controller: OxThemeController(variant),
      child: MediaQuery(
        data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
        child: child,
      ),
    ),
  );
}

void main() {
  group('记忆工作台结构与多栏切换', () {
    testWidgets('MemoryWorkbenchPage 可在记忆库、召回测试与向量模型之间自由切换', (tester) async {
      await tester.pumpWidget(_host(const MemoryWorkbenchPage()));
      await tester.pump(const Duration(milliseconds: 150));

      expect(find.text('记忆库'), findsOneWidget);
      await tester.tap(find.text('召回测试'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('检索'), findsOneWidget);

      await tester.tap(find.text('向量模型'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('重建索引'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('会话历史与主题滚动聚焦画廊', () {
    testWidgets('SessionListPage 渲染纯净会话历史且支持多选管理', (tester) async {
      final providers = OxAppProviders();
      final runtime = OxChatRuntimeController(
        appProviders: providers,
        seedInitialDemo: false,
      );
      runtime.createSession('测试会话 A');
      await tester.pumpWidget(
        _host(SessionListPage(runtime: runtime)),
      );
      await tester.pump(const Duration(milliseconds: 120));

      expect(find.text('会话历史'), findsOneWidget);
      await tester.tap(find.text('多选'));
      await tester.pump(const Duration(milliseconds: 150));
      expect(find.text('完成'), findsOneWidget);
      expect(tester.takeException(), isNull);
      runtime.dispose();
      providers.dispose();
    });

    testWidgets('ThemePresetsPage 滚动聚焦标本画廊在 360dp 1.3x 下正常切换主题', (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final ctrl = OxThemeController(OxThemeVariant.paperInk);
      await tester.pumpWidget(
        MaterialApp(
          home: OxThemeHost(
            controller: ctrl,
            child: MediaQuery(
              data: const MediaQueryData(textScaler: TextScaler.linear(1.3)),
              child: ThemePresetsPage(controller: ctrl),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 150));

      expect(find.byType(OxScrollFocusStrip), findsOneWidget);
      await tester.scrollUntilVisible(find.text('主题参数'), 120, scrollable: find.byType(Scrollable).first);
      await tester.tap(find.text('主题参数'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('orreryAstral'),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('orreryAstral'), findsOneWidget);
      await tester.tap(find.text('orreryAstral'));
      await tester.pump(const Duration(milliseconds: 150));
      expect(ctrl.value, OxThemeVariant.orreryAstral);
      expect(tester.takeException(), isNull);
    });
  });

  group('对话编辑级思考胶囊与回答复制按钮', () {
    testWidgets('渲染已填充多轮对话、可折叠思考过程胶囊与复制反馈', (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final providers = OxAppProviders();
      final runtime = OxChatRuntimeController(
        appProviders: providers,
        seedInitialDemo: false,
      );
      runtime.messages.addAll(<OxChatMessage>[
        OxChatMessage(
          id: 'u1',
          isUser: true,
          text: '帮我确认今晚的界面精修重点。',
          timestampLabel: '21:14',
        ),
        OxChatMessage(
          id: 'a1',
          isUser: false,
          thinkingText: '核对主题对比度、会话历史与交互契约。',
          text: '已整理三项核心精修：\n\n1. 记忆工作台三栏切换\n2. 会话历史多选管理\n3. 主题滚动聚焦画廊',
          timestampLabel: '21:15',
        ),
      ]);

      await tester.pumpWidget(
        _host(
          ChatWorkbenchPage(providers: providers, runtime: runtime),
        ),
      );
      await tester.pump(const Duration(milliseconds: 180));

      expect(find.text('思考过程 · 展开'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('选择文本'));
      await tester.pumpAndSettle();
      expect(find.text('复制原文'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('关闭面板'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('思考过程 · 展开'));
      await tester.pump(const Duration(milliseconds: 220));
      expect(find.text('思考过程 · 收起'), findsOneWidget);
      expect(find.textContaining('核对主题对比度'), findsOneWidget);
      expect(tester.takeException(), isNull);

      runtime.dispose();
      providers.dispose();
    });
  });
}
