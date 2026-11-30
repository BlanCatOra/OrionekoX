import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/memory/ox_memory_store.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/widgets/ox_text_passage.dart';
import 'package:orionekox/features/agent/agent_detail_page.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

void main() {
  late Directory dir;
  late OxAppProviders providers;
  late OxChatRuntimeController runtime;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('agentbadge_');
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

  testWidgets('从详情进入纸墨编辑的草稿预览按当前会话核对常驻记忆', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(900, 1600);
    addTearDown(tester.view.reset);
    providers.ensureBuiltinTools();
    providers.upsertAgent(const OxAgentSummary(id: 'a', name: '编目员'));
    runtime.createSession('装订', agentId: 'a');
    for (final source in [(runtime.activeSessionId, '线装本使用护套'), ('s_removed', '已移除的资料')]) {
      providers.memoryStore.upsert(OxMemoryRecord(
        id: source.$1, layer: OxMemoryLayer.l3, content: source.$2,
        agentId: 'a', sourceSession: source.$1,
      ));
    }
    final sent = providers.composeModularSystemPrompt(providers.resolveAgent('a'), sourceAvailable: runtime.memorySourceAvailable);
    expect(sent, contains('线装本使用护套'));
    expect(sent, isNot(contains('已移除的资料')));
    await pump(tester, AgentDetailPage(providers: providers, agentId: 'a', runtime: runtime));
    for (final target in [
      find.bySemanticsLabel('编辑 Agent'),
      find.text('浅色纸墨'),
      find.text('预览'),
    ]) {
      await tester.ensureVisible(target);
      await tester.tap(target);
      await tester.pumpAndSettle();
    }
    expect(tester.widget<OxExcerptReader>(find.byType(OxExcerptReader)).text, sent);
  });

  testWidgets('未传依赖时徽章显示未知而非假数字', (tester) async {
    await pump(tester, const AgentDetailPage());
    expect(find.textContaining('会话数未知'), findsOneWidget);
    expect(find.textContaining('记忆数未知'), findsOneWidget);
    // 旧的假数字不能出现。
    expect(find.textContaining('42 次对话'), findsNothing);
    expect(find.textContaining('记忆 18 条'), findsNothing);
  });

  testWidgets('显示真实模型名', (tester) async {
    providers.upsertAgent(
      const OxAgentSummary(id: 'a1', name: '审阅者', model: 'my-real-model'),
    );
    providers.setAgent('a1');
    await pump(
      tester,
      AgentDetailPage(providers: providers, agentId: 'a1', runtime: runtime),
    );
    expect(find.text('my-real-model'), findsOneWidget);
    // 旧的假模型名不能出现。
    expect(find.textContaining('gemini-2.5-pro'), findsNothing);
  });

  testWidgets('未指定模型时如实说明', (tester) async {
    providers.upsertAgent(const OxAgentSummary(id: 'a1', name: '审阅者'));
    providers.setAgent('a1');
    await pump(
      tester,
      AgentDetailPage(providers: providers, agentId: 'a1', runtime: runtime),
    );
    expect(find.text('未指定模型'), findsOneWidget);
  });

  testWidgets('会话数与记忆数取真实值', (tester) async {
    providers.upsertAgent(const OxAgentSummary(id: 'a1', name: '审阅者'));
    providers.setAgent('a1');
    runtime.createSession('A');
    providers.memoryStore.upsert(
      OxMemoryRecord(
        id: 'm1',
        layer: OxMemoryLayer.l2,
        content: 'x',
        agentId: 'a1',
        updatedAt: '2026-11-16T10:00:00',
      ),
    );
    final sessions = runtime.sessions.where((s) => s.agentId == 'a1').length;
    final memories = providers.memoryStore.recordsOf('a1').length;

    await pump(
      tester,
      AgentDetailPage(providers: providers, agentId: 'a1', runtime: runtime),
    );
    expect(find.text('$sessions 个会话'), findsOneWidget);
    expect(find.text('记忆 $memories 条'), findsOneWidget);
  });

  testWidgets('系统提示词在 Agent 资料预览中查看', (tester) async {
    providers.upsertAgent(
      const OxAgentSummary(
        id: 'a1',
        name: '审阅者',
        systemPrompt: '核对档案中的日期。\n记录引用的页码。',
      ),
    );
    providers.setAgent('a1');
    await pump(
      tester,
      AgentDetailPage(providers: providers, agentId: 'a1', runtime: runtime),
    );
    const prompt = '核对档案中的日期。\n记录引用的页码。';
    expect(find.textContaining(prompt), findsNothing);
    final profile = find.text('人设与资料');
    await tester.scrollUntilVisible(
      profile,
      240,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(profile);
    await tester.pumpAndSettle();
    await tester.tap(find.text('预览'));
    await tester.pumpAndSettle();
    final reader = tester.widget<OxExcerptReader>(find.byType(OxExcerptReader));
    expect(reader.text, contains(prompt));
  });
}
