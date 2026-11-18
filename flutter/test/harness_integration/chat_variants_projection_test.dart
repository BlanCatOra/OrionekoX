import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/variants/instrument_terminal/chat_page.dart';
import 'package:orionekox/features/chat/variants/instrument_terminal/runtime_projection.dart';
import 'package:orionekox/features/chat/variants/liquid_glass/chat_page.dart';
import 'package:orionekox/features/chat/variants/liquid_glass/runtime_projection.dart';

/// 三个聊天变体都从真实数据层投影消息。
///
/// 本文件覆盖 liquid_glass 与 instrument_terminal 两个变体的投影规则
/// 与页面接线，确保三套变体行为一致。
OxChatRuntimeController buildRuntime() => OxChatRuntimeController(
      persistence: null,
      seedInitialDemo: false,
    );

OxChatMessage msg({
  required String id,
  bool isUser = false,
  String text = '',
  String thinking = '',
  List<OxToolCallTrace> tools = const [],
  OxApprovalStatus? approval,
  String deliveryState = 'sent',
}) =>
    OxChatMessage(
      id: id,
      isUser: isUser,
      text: text,
      thinkingText: thinking,
      toolChain: tools,
      approvalStatus: approval,
      deliveryState: deliveryState,
      timestampLabel: '12:00',
    );

OxToolCallTrace tool({
  required String name,
  String args = '',
  String output = '',
  bool success = true,
  bool isError = false,
}) =>
    OxToolCallTrace(
      id: 't_$name',
      toolName: name,
      argsSummary: args,
      outputSummary: output,
      durationMs: 12,
      success: success,
      isError: isError,
      callId: 'c_$name',
    );

void main() {
  group('liquid_glass 投影', () {
    test('用户消息 → user', () {
      final out = projectGlassRuntimeMessages([
        msg(id: 'm1', isUser: true, text: '你好'),
      ]);
      expect(out.single.kind, GlassMessageKind.user);
    });

    test('思考 + 正文 → 两条且思考在前', () {
      final out = projectGlassRuntimeMessages([
        msg(id: 'm1', thinking: '思考', text: '答案'),
      ]);
      expect(out.length, 2);
      expect(out[0].kind, GlassMessageKind.thinking);
      expect(out[1].kind, GlassMessageKind.agentMarkdown);
    });

    test('工具成功 → toolCall + success', () {
      final out = projectGlassRuntimeMessages([
        msg(id: 'm1', tools: [tool(name: 'read', output: '内容')]),
      ]);
      expect(out.single.kind, GlassMessageKind.toolCall);
      expect(out.single.toolStatus, GlassToolStatus.success);
    });

    test('工具失败 → toolResult + failed', () {
      final out = projectGlassRuntimeMessages([
        msg(id: 'm1', tools: [tool(name: 'run', success: false)]),
      ]);
      expect(out.single.kind, GlassMessageKind.toolResult);
      expect(out.single.toolStatus, GlassToolStatus.failed);
    });

    test('审批四态映射，timeout 归 rejected', () {
      for (final entry in {
        OxApprovalStatus.pending: GlassApprovalState.pending,
        OxApprovalStatus.approved: GlassApprovalState.approved,
        OxApprovalStatus.rejected: GlassApprovalState.rejected,
        OxApprovalStatus.timeout: GlassApprovalState.rejected,
      }.entries) {
        final out = projectGlassRuntimeMessages([
          msg(id: 'm1', text: 'x', approval: entry.key),
        ]).firstWhere((e) => e.kind == GlassMessageKind.approval);
        expect(out.approvalState, entry.value);
      }
    });

    test('流式中空正文保留占位', () {
      final out = projectGlassRuntimeMessages([
        msg(id: 'm1', deliveryState: 'streaming'),
      ]);
      expect(out.single.kind, GlassMessageKind.agentMarkdown);
      expect(out.single.text, '');
    });

    test('已发送空正文不产生占位', () {
      expect(projectGlassRuntimeMessages([msg(id: 'm1')]), isEmpty);
    });
  });

  group('instrument_terminal 投影', () {
    test('用户消息 → user', () {
      final out = projectTermRuntimeMessages([
        msg(id: 'm1', isUser: true, text: '你好'),
      ]);
      expect(out.single.kind, TermMessageKind.user);
    });

    test('思考 + 正文 → 两条且思考在前', () {
      final out = projectTermRuntimeMessages([
        msg(id: 'm1', thinking: '思考', text: '答案'),
      ]);
      expect(out.length, 2);
      expect(out[0].kind, TermMessageKind.thinking);
      expect(out[1].kind, TermMessageKind.agentMarkdown);
    });

    test('工具成功 → toolCall + success', () {
      final out = projectTermRuntimeMessages([
        msg(id: 'm1', tools: [tool(name: 'read', output: '内容')]),
      ]);
      expect(out.single.kind, TermMessageKind.toolCall);
      expect(out.single.toolStatus, TermToolStatus.success);
    });

    test('工具失败 → toolResult + failed', () {
      final out = projectTermRuntimeMessages([
        msg(id: 'm1', tools: [tool(name: 'run', isError: true)]),
      ]);
      expect(out.single.kind, TermMessageKind.toolResult);
      expect(out.single.toolStatus, TermToolStatus.failed);
    });

    test('多工具按序展开', () {
      final out = projectTermRuntimeMessages([
        msg(id: 'm1', tools: [
          tool(name: 'a'),
          tool(name: 'b'),
        ]),
      ]);
      expect(out.map((e) => e.toolName), ['a', 'b']);
    });

    test('审批四态映射，timeout 归 rejected', () {
      for (final entry in {
        OxApprovalStatus.pending: TermApprovalState.pending,
        OxApprovalStatus.approved: TermApprovalState.approved,
        OxApprovalStatus.rejected: TermApprovalState.rejected,
        OxApprovalStatus.timeout: TermApprovalState.rejected,
      }.entries) {
        final out = projectTermRuntimeMessages([
          msg(id: 'm1', text: 'x', approval: entry.key),
        ]).firstWhere((e) => e.kind == TermMessageKind.approval);
        expect(out.approvalState, entry.value);
      }
    });

    test('流式中空正文保留占位', () {
      final out = projectTermRuntimeMessages([
        msg(id: 'm1', deliveryState: 'streaming'),
      ]);
      expect(out.single.kind, TermMessageKind.agentMarkdown);
    });
  });

  group('页面接线：liquid_glass', () {
    testWidgets('传入 runtime 显示真实会话消息', (tester) async {
      final rt = buildRuntime();
      addTearDown(rt.dispose);
      rt.createSession('会话');
      rt.sendStreaming('玻璃变体提问');
      await tester.pump(const Duration(milliseconds: 100));

      await tester.pumpWidget(
        MaterialApp(home: LiquidGlassChatPage(runtime: rt)),
      );
      await tester.pump();
      expect(find.textContaining('玻璃变体提问'), findsWidgets);
    });

    testWidgets('不传 runtime 保留演示行为', (tester) async {
      await tester.pumpWidget(const MaterialApp(home: LiquidGlassChatPage()));
      await tester.pump();
      expect(find.byType(LiquidGlassChatPage), findsOneWidget);
      expect(tester.takeException(), isNull, reason: '演示态渲染不应抛异常');
      expect(find.byType(Text), findsWidgets, reason: '演示态应有文字内容');
    });
  });

  group('页面接线：instrument_terminal', () {
    testWidgets('传入 runtime 显示真实会话消息', (tester) async {
      final rt = buildRuntime();
      addTearDown(rt.dispose);
      rt.createSession('会话');
      rt.sendStreaming('终端变体提问');
      await tester.pump(const Duration(milliseconds: 100));

      await tester.pumpWidget(
        MaterialApp(home: InstrumentTerminalChatPage(runtime: rt)),
      );
      await tester.pump();
      expect(find.textContaining('终端变体提问'), findsWidgets);
    });

    testWidgets('不传 runtime 保留演示行为', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(home: InstrumentTerminalChatPage()),
      );
      await tester.pump();
      expect(find.byType(InstrumentTerminalChatPage), findsOneWidget);
      expect(tester.takeException(), isNull, reason: '演示态渲染不应抛异常');
      expect(find.byType(Text), findsWidgets, reason: '演示态应有文字内容');
    });
  });
}
