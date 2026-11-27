import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/app/ox_router.dart';
import 'package:orionekox/app/ox_shell.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';
import 'package:orionekox/features/tools/tool_execution_chain_page.dart';

OxToolCallTrace trace(String id, String output, {int duration = 0}) =>
    OxToolCallTrace.fromJson({
      'id': id,
      'toolName': 'mcp_weekday_aaaaaaaaaaaaaaaaaaaaaaaa',
      'mcpLabel': '日历 · weekday',
      'argsSummary': '{"day":"2026-03-02"}',
      'outputSummary': output,
      'success': true,
      if (duration > 0) 'durationMs': duration,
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
        toolChain: [trace('shared', '另一会话的数据')],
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
          trace('first', '第一步完成'),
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
