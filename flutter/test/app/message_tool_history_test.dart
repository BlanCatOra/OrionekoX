import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/app/ox_router.dart';
import 'package:orionekox/app/ox_shell.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_text_passage.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';
import 'package:orionekox/features/tools/tool_execution_chain_page.dart';

OxToolCallTrace trace(String id, String output, {int duration = 0, String? hook}) =>
    OxToolCallTrace.fromJson({
      'id': id,
      'toolName': 'mcp_weekday_aaaaaaaaaaaaaaaaaaaaaaaa',
      'mcpLabel': '日历 · weekday',
      'argsSummary': '{"day":"2026-03-02"}',
      'outputSummary': output,
      'success': true,
      if (duration > 0) 'durationMs': duration,
      if (hook != null) ...{
        'callId': 'sample-$id',
        'localOperitToolHooks': [
          {
            'packageId': 'com.example.lifecycle',
            'hookId': hook,
            'event': 'tool_call_intercept',
            'state': 'allowed',
          },
        ],
      },
    });

void main() {
  testWidgets('从历史工具卡直接打开所属记录，原位返回并保留设置入口', (tester) async {
    tester.view.physicalSize = const Size(390, 850);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final router = OxRouter();
    final providers = OxAppProviders()
      ..updateMotion(const OxMotionConfig(reduceMotion: true));
    addTearDown(router.dispose);
    addTearDown(providers.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: OxShell(router: router, providers: providers),
      ),
    );
    await tester.pumpAndSettle();
    final runtime = tester
        .widget<ChatWorkbenchPage>(find.byType(ChatWorkbenchPage))
        .runtime!;
    runtime.createSession('另一会话', agentId: 'guest');
    runtime.messages.add(
      OxChatMessage(
        id: 'reply',
        isUser: false,
        text: '另一段回答',
        toolChain: [trace('first', '另一会话的数据', hook: 'other-hook')],
      ),
    );
    runtime.createSession('工作日安排', agentId: 'ox');
    final session = runtime.activeSessionId;
    runtime.messages.addAll([
      OxChatMessage(id: 'question', isUser: true, text: '查询本周工作日'),
      OxChatMessage(
        id: 'reply',
        isUser: false,
        text: '周一和周二',
        turnId: 'question',
        toolChain: [
          trace('first', '第一步完成', hook: 'selected-hook'),
          trace('second', '第二步完成', duration: 28),
        ],
      ),
      OxChatMessage(
        id: 'next',
        isUser: false,
        text: '另一轮回答',
        toolChain: [trace('other', '另一轮的数据')],
      ),
    ]);
    runtime.saveDraft('稍后继续');
    runtime.notifyListeners();
    await tester.pumpAndSettle();
    final card = find.text('日历 · weekday 等 2 步');
    await tester.tap(card);
    await tester.pumpAndSettle();
    final details = find.text('查看执行链详情 ›');
    await tester.ensureVisible(details);
    await tester.pumpAndSettle();
    final top = tester.getTopLeft(details).dy;
    await tester.tap(details);
    await tester.pumpAndSettle();

    expect(find.text('工具调用记录'), findsOneWidget);
    expect(find.text('工具权限策略'), findsNothing);
    expect(find.textContaining('工作日安排'), findsOneWidget);
    expect(find.text('第一步完成'), findsOneWidget);
    expect(find.text('第二步完成'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('第一步完成')).dy,
      lessThan(tester.getTopLeft(find.text('第二步完成')).dy),
    );
    expect(find.text('28ms'), findsOneWidget);
    expect(find.text('0ms'), findsNothing);
    expect(find.text('另一轮的数据'), findsNothing);
    expect(find.text('另一会话的数据'), findsNothing);
    final hooks = find.text('工具调用回执 · 1');
    await tester.ensureVisible(hooks);
    await tester.pumpAndSettle();
    await tester.tap(hooks);
    await tester.pumpAndSettle();
    expect(find.text('执行前拦截 · 放行'), findsOneWidget);
    expect(find.text('com.example.lifecycle · selected-hook'), findsOneWidget);
    expect(find.textContaining('other-hook'), findsNothing);
    Navigator.of(tester.element(find.text('工具调用回执'))).pop();
    await tester.pumpAndSettle();
    runtime.messagesOf(session)[1].toolChain.add(trace('third', '后续结果'));
    runtime.notifyListeners();
    await tester.pumpAndSettle();
    expect(find.text('后续结果'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(router.activeSubEntry, isNull);
    expect(runtime.currentDraft, '稍后继续');
    expect(tester.getTopLeft(details).dy, closeTo(top, 2));
    expect(tester.takeException(), isNull);

    await tester.tap(details);
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    await tester.pumpAndSettle();
    expect(router.activeSubEntry, isNull);
    await tester.tap(details);
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(router.activeSubEntry, isNull);

    router.openDeepLink('ox://settings/tools');
    await tester.pumpAndSettle();
    expect(find.text('工具权限策略'), findsOneWidget);
    await tester.tap(find.text('调用记录'));
    await tester.pumpAndSettle();
    expect(find.text('另一轮的数据'), findsOneWidget);
    expect(find.text('0ms'), findsNothing);
    expect(find.byType(OxTopBarBackAction), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets('设置调用记录按原会话查找，打开所选步骤后原位返回', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final router = OxRouter();
    final providers = OxAppProviders()
      ..updateMotion(const OxMotionConfig(reduceMotion: true));
    addTearDown(router.dispose);
    addTearDown(providers.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: OxShell(router: router, providers: providers),
      ),
    );
    await tester.pumpAndSettle();
    final runtime = tester
        .widget<ChatWorkbenchPage>(find.byType(ChatWorkbenchPage))
        .runtime!;
    const tool = 'mcp_weekday_aaaaaaaaaaaaaaaaaaaaaaaa';
    runtime.createSession('其他项目', agentId: 'guest');
    final other = runtime.activeSessionId;
    runtime.messages.add(
      OxChatMessage(
        id: 'summary',
        isUser: false,
        text: '其他项目正文',
        toolChain: [trace('reused', '其他项目结果')],
      ),
    );
    runtime.createSession('台历', agentId: 'ox');
    final current = runtime.activeSessionId;
    final quiet = trace(
      'pending',
      '隐去的回执',
    ).copyWith(argsSummary: '等待核对的输入', outcome: OxToolCallOutcome.pending);
    final long = '${'上游采样。' * 600}灯塔记录 A；${'潮汐。' * 700}灯塔记录 B';
    final focus = OxChatMessage(
      id: 'summary',
      isUser: false,
      turnId: 'question',
      text: '第二天安排',
      toolChain: [trace('other', '同一轮第一步'), trace('reused', long), quiet],
    );
    runtime.messages.addAll([
      OxChatMessage(id: 'question', isUser: true, text: '查一下明天的行程'),
      focus,
      for (var i = 0; i < 32; i++)
        OxChatMessage(
          id: 'turn-$i',
          isUser: false,
          text: '日期 $i',
          toolChain: [trace('reused', '第 $i 轮已完成')],
        ),
    ]);
    runtime.saveDraft('台历草稿');
    runtime.notifyListeners();
    router.switchTab(OxMainTab.settings);
    await tester.pumpAndSettle();
    Future<void> tap(Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.pumpAndSettle();
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    Future<void> back() async {
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
    }

    final tools = find.text('工具与 MCP');
    await tap(tools.last);
    await tap(find.text('调用记录'));
    final field = find.descendant(
      of: find.byType(ToolExecutionChainPage),
      matching: find.byType(TextField),
    );
    Future<void> search(String text) async {
      await tester.ensureVisible(field);
      await tester.enterText(field, text);
      await tester.pumpAndSettle();
    }

    await search('隐去的回执');
    expect(find.text('没有匹配的调用记录'), findsOneWidget);
    await search(tool);
    expect(find.text('第 31 轮已完成'), findsOneWidget);
    await search('日历');
    expect(find.text('第 31 轮已完成'), findsOneWidget);
    expect(find.text('第 2 轮已完成'), findsNothing);
    await tap(find.text('查看更多调用'));
    final row = find.text('第 2 轮已完成');
    await tester.ensureVisible(row);
    await tester.pumpAndSettle();
    final before = tester.getTopLeft(row).dy;
    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(router.tab, OxMainTab.settings);
    expect(router.activeSubEntry?.subRoute, OxSubRouteId.chatToolLogs);
    expect(find.text('日期 2'), findsOneWidget);
    expect(find.text('第 31 轮已完成'), findsNothing);
    await back();
    expect(router.activeSubEntry?.subRoute, OxSubRouteId.toolChain);
    expect(find.text('日历'), findsOneWidget);
    expect(tester.getTopLeft(row).dy, closeTo(before, 2));
    expect(runtime.activeSessionId, current);
    expect(runtime.currentDraft, '台历草稿');

    await search('灯塔记录 A');
    final snippet = find.textContaining('灯塔记录 A');
    await tap(snippet.last);
    expect(find.text('第 2 步'), findsOneWidget);
    expect(find.text('查一下明天的行程'), findsOneWidget);
    expect(find.text('同一轮第一步'), findsNothing);
    expect(find.text('其他项目结果'), findsNothing);
    await tap(find.text('查看完整结果'));
    expect(
      find.descendant(
        of: find.byType(OxExcerptReader),
        matching: find.textContaining('灯塔记录 A', findRichText: true),
      ),
      findsOneWidget,
    );
    await tester.enterText(find.byType(TextField).hitTestable().last, '灯塔记录');
    await tester.pumpAndSettle();
    await tap(find.byTooltip('下一处匹配'));
    expect(find.textContaining('灯塔记录 B', findRichText: true), findsOneWidget);
    await back();
    await tap(find.text('查看本轮全部调用'));
    expect(find.text('同一轮第一步'), findsOneWidget);
    await back();

    await search('等待核对的输入');
    await tap(find.text('等待核对的输入').last);
    expect(find.text('等待结果'), findsOneWidget);
    expect(find.text('隐去的回执'), findsNothing);
    focus.toolChain[2] = quiet.copyWith(
      outcome: OxToolCallOutcome.cancelled,
      outputSummary: '取消后的回执',
    );
    runtime.notifyListeners();
    await tester.pumpAndSettle();
    expect(find.text('已取消'), findsOneWidget);
    expect(find.text('取消后的回执'), findsOneWidget);
    focus.toolChain[2] = quiet.copyWith(
      outcome: OxToolCallOutcome.late,
      outputSummary: '晚到的记录。' * 400,
    );
    runtime.notifyListeners();
    await tester.pumpAndSettle();
    await tap(find.text('查看完整结果'));
    expect(find.byType(OxExcerptReader), findsOneWidget);
    focus.toolChain[2] = quiet;
    runtime.notifyListeners();
    await tester.pumpAndSettle();
    expect(find.text('当前没有可查看的结果'), findsOneWidget);
    expect(find.textContaining('隐去的回执'), findsNothing);
    runtime.switchSession(other);
    await tester.pumpAndSettle();
    expect(find.text('这次调用已不可用'), findsOneWidget);
    await back();
    expect(find.text('找不到原消息'), findsOneWidget);
    expect(find.text('其他项目结果'), findsNothing);
    await back();
    expect(find.text('等待核对的输入'), findsNothing);
    expect(find.text('其他项目结果'), findsOneWidget);
    expect(runtime.activeSessionId, other);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('历史消息按 Agent 和会话查找，同名消息不串记录，窄屏大字随结果更新', (tester) async {
    tester.view.physicalSize = const Size(320, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final providers = OxAppProviders();
    final runtime = OxChatRuntimeController(appProviders: providers);
    addTearDown(providers.dispose);
    addTearDown(runtime.dispose);
    runtime.createSession('日程', agentId: 'ox');
    final owner = runtime.activeSessionId;
    final pending = OxToolCallTrace.fromJson({
      'id': 'old',
      'toolName': 'mcp_weekday_aaaaaaaaaaaaaaaaaaaaaaaa',
      'argsSummary': '查询 3 月 2 日',
      'success': false,
      'outputSummary': '需要用户确认后才能执行：mcp_weekday_aaaaaaaaaaaaaaaaaaaaaaaa',
    });
    final reply = OxChatMessage(
      id: 'same',
      isUser: false,
      text: '上一条回复',
      toolChain: [pending],
    );
    runtime.messages.add(reply);
    runtime.createSession('另一个日程', agentId: 'guest');
    runtime.messages.add(
      OxChatMessage(
        id: 'same',
        isUser: false,
        text: '另一条回复',
        toolChain: [trace('old', '其他结果')],
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(2)),
          child: child!,
        ),
        home: MessageToolLogsPage(
          providers: providers,
          runtime: runtime,
          agentId: 'ox',
          sessionId: owner,
          messageId: 'same',
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('weekday'), findsOneWidget);
    expect(find.text('上一条回复'), findsOneWidget);
    expect(find.text('等待结果'), findsOneWidget);
    expect(find.textContaining('mcp_weekday_'), findsNothing);
    expect(find.text('其他结果'), findsNothing);
    expect(find.text('0ms'), findsNothing);
    final payload = List.generate(15, (i) => '日期 $i').join('\n');
    reply.toolChain[0] = pending.copyWith(
      outputSummary: payload,
      outcome: OxToolCallOutcome.success,
      durationMs: 17,
    );
    runtime.notifyListeners();
    await tester.pumpAndSettle();
    expect(find.text('成功'), findsOneWidget);
    expect(find.text('17ms'), findsOneWidget);
    expect(tester.widget<EditableText>(find.text(payload)).maxLines, isNull);
    expect(tester.takeException(), isNull);
    final session = runtime.sessions.firstWhere((s) => s.id == owner);
    session.agentId = 'guest';
    runtime.notifyListeners();
    await tester.pumpAndSettle();
    expect(find.text('找不到原消息'), findsOneWidget);
    expect(find.text(payload), findsNothing);
    session.agentId = 'ox';
    runtime.messagesOf(owner).clear();
    runtime.notifyListeners();
    await tester.pumpAndSettle();
    expect(find.text('找不到原消息'), findsOneWidget);
    expect(find.text('其他结果'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
