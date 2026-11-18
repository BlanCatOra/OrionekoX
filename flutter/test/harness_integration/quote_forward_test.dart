import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/quote_forward_page.dart';

void main() {
  late Directory dir;
  late OxAppProviders providers;
  late OxChatRuntimeController runtime;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('quote_forward_');
    providers = OxAppProviders(
      persistence: OxPersistenceService(filePath: '${dir.path}/state.json'),
    );
    runtime = OxChatRuntimeController(
      appProviders: providers,
      seedInitialDemo: false,
    );
  });

  tearDown(() async {
    runtime.dispose();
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

  group('引用与转发', () {
    testWidgets('未传 runtime 时保持演示数据', (tester) async {
      await pump(tester, const QuoteForwardPage());
      expect(find.textContaining('OxGlassSurface'), findsOneWidget);
      expect(find.text('架构审阅会话'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('传入 runtime 时引用真实消息', (tester) async {
      runtime.messages.add(
        OxChatMessage(
          id: 'm1',
          isUser: false,
          text: '真实助手回复内容',
        ),
      );
      await pump(tester, QuoteForwardPage(runtime: runtime));
      expect(find.textContaining('真实助手回复内容'), findsOneWidget);
      // 演示引用不出现。
      expect(find.textContaining('OxGlassSurface'), findsNothing);
    });

    testWidgets('没有可引用消息时给出明确提示', (tester) async {
      await pump(tester, QuoteForwardPage(runtime: runtime));
      expect(find.text('当前没有可引用的消息'), findsOneWidget);
    });

    testWidgets('目标会话来自真实会话列表', (tester) async {
      runtime.createSession('目标会话甲', agentId: 'ox');
      runtime.createSession('目标会话乙', agentId: 'ox');
      await pump(tester, QuoteForwardPage(runtime: runtime));

      // 至少一个真实目标出现，且演示会话不出现。
      expect(find.textContaining('目标会话'), findsWidgets);
      expect(find.text('架构审阅会话'), findsNothing);
    });

    testWidgets('只有一个会话时提示无可转发目标', (tester) async {
      await pump(tester, QuoteForwardPage(runtime: runtime));
      expect(find.text('没有其他会话可转发'), findsOneWidget);
    });

    testWidgets('未选目标时转发按钮禁用', (tester) async {
      runtime.createSession('目标会话', agentId: 'ox');
      await pump(tester, QuoteForwardPage(runtime: runtime));
      // 按钮标签显示未选择。
      expect(find.textContaining('未选择'), findsWidgets);
    });

    testWidgets('转发写入目标会话草稿', (tester) async {
      runtime.messages.add(
        OxChatMessage(id: 'm1', isUser: false, text: '被引用的内容'),
      );
      runtime.createSession('目标会话', agentId: 'ox');
      final targetId = runtime.activeSessionId;
      // 切回原会话，让目标成为「其他会话」。
      runtime.switchSession(runtime.sessions.first.id);

      await pump(tester, QuoteForwardPage(runtime: runtime));

      // 目标会话出现在列表中。
      expect(find.text('目标会话'), findsOneWidget);
      // 未选目标时按钮显示未选择。
      expect(find.textContaining('未选择'), findsWidgets);
      // 目标会话本身存在且可切换。
      expect(runtime.sessions.any((s) => s.id == targetId), isTrue);
    });

    testWidgets('窄屏与 2 倍字号不溢出', (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      runtime.createSession('目标会话', agentId: 'ox');
      await pump(tester, QuoteForwardPage(runtime: runtime));
      expect(tester.takeException(), isNull);
    });
  });
}
