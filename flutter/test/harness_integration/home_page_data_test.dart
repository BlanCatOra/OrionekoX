import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/home_shell/variants/paper_ink/home_page.dart';

void main() {
  late Directory dir;
  late OxAppProviders providers;
  late OxChatRuntimeController runtime;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('homepage_');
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

  testWidgets('未传依赖时用演示数据', (tester) async {
    await pump(tester, const PaperInkHomePage());
    expect(find.textContaining('文献与综述助手'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Agent 列表读真实数据', (tester) async {
    providers.upsertAgent(
      const OxAgentSummary(
        id: 'a1',
        name: '我的审阅者',
        model: 'm1',
        systemPrompt: '只审代码',
      ),
    );
    await pump(
      tester,
      PaperInkHomePage(providers: providers, runtime: runtime),
    );
    expect(find.text('我的审阅者'), findsWidgets);
    // 演示 Agent 不能出现。
    expect(find.textContaining('文献与综述助手'), findsNothing);
  });

  testWidgets('无 Agent 时不显示演示条目', (tester) async {
    await pump(
      tester,
      PaperInkHomePage(providers: providers, runtime: runtime),
    );
    expect(find.textContaining('文献与综述助手'), findsNothing);
    expect(find.textContaining('系统架构审阅者'), findsNothing);
  });

  testWidgets('会话列表读真实数据', (tester) async {
    runtime.createSession('真实会话标题');
    await pump(
      tester,
      PaperInkHomePage(providers: providers, runtime: runtime),
    );
    expect(find.textContaining('真实会话标题'), findsWidgets);
    // 演示会话不能出现。
    expect(find.textContaining('设计令牌迁移与窄屏适配检查'), findsNothing);
  });

  testWidgets('空会话标注空会话', (tester) async {
    runtime.createSession('空会话测试');
    await pump(
      tester,
      PaperInkHomePage(providers: providers, runtime: runtime),
    );
    expect(find.textContaining('空会话'), findsWidgets);
  });

  testWidgets('Agent 无系统提示时如实说明', (tester) async {
    providers.upsertAgent(const OxAgentSummary(id: 'a1', name: '空提示'));
    await pump(
      tester,
      PaperInkHomePage(providers: providers, runtime: runtime),
    );
    expect(find.textContaining('未设置系统提示'), findsWidgets);
  });
}
