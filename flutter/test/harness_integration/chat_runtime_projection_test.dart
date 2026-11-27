import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/variants/paper_ink/chat_page.dart';
import 'package:orionekox/features/chat/variants/paper_ink/runtime_projection.dart';

/// 消息、工具卡与思考块由实际数据驱动。
///
/// 验证 paper_ink 变体在传入 [OxChatRuntimeController] 后：
/// - 消息列表来自真实会话，不是写死的演示文本
/// - 思考文本投影为 thinking 块
/// - 工具链投影为工具卡，失败态正确
/// - 审批状态投影为审批块
/// - 发送走数据层，不触发本地演示流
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
  group('投影：消息类型', () {
    test('用户消息投影为 user', () {
      final out = projectRuntimeMessages([
        msg(id: 'm1', isUser: true, text: '你好'),
      ]);
      expect(out.length, 1);
      expect(out.single.kind, PaperMessageKind.user);
      expect(out.single.text, '你好');
    });

    test('助手正文投影为 agentMarkdown', () {
      final out = projectRuntimeMessages([
        msg(id: 'm1', text: '这是回答'),
      ]);
      expect(out.single.kind, PaperMessageKind.agentMarkdown);
    });

    test('只有思考文本时投影为 thinking', () {
      final out = projectRuntimeMessages([
        msg(id: 'm1', thinking: '正在检索上下文'),
      ]);
      expect(out.single.kind, PaperMessageKind.thinking);
      expect(out.single.text, '正在检索上下文');
    });

    test('思考 + 正文投影为两条，顺序为思考在前', () {
      final out = projectRuntimeMessages([
        msg(id: 'm1', thinking: '思考中', text: '答案'),
      ]);
      expect(out.length, 2);
      expect(out[0].kind, PaperMessageKind.thinking);
      expect(out[1].kind, PaperMessageKind.agentMarkdown);
    });
  });

  group('投影：工具卡', () {
    test('流式、等审批和冷启动使用工具各自的状态与名称', () {
      final completed = tool(name: 'ready', output: 'saved');
      final held = OxToolCallTrace(
        id: 'call', callId: 'wire', toolName: 'mcp_weekday_0123456789abcdef01234567',
        mcpLabel: '公历 · weekday', argsSummary: '{"day":"2024-02-29"}',
        outputSummary: '', durationMs: 0, success: false, outcome: OxToolCallOutcome.pending,
      );
      final queued = tool(name: 'next', success: false);
      final live = msg(id: 'm', approval: OxApprovalStatus.pending, tools: [completed, held, queued]);
      final active = projectRuntimeMessages([live]);
      expect(active[1].toolStatus, PaperToolStatus.pendingApproval);
      expect(active[1].toolName, '公历 · weekday');
      expect(active[2].toolStatus, PaperToolStatus.queued);
      expect(active.last.approvalCommand, held.argsSummary);
      final restored = OxChatMessage.fromJson(live.toJson());
      expect(restored.toolChain.map((t) => t.resolvedOutcome), [
        OxToolCallOutcome.success, OxToolCallOutcome.timeout, OxToolCallOutcome.unconfirmed,
      ]);
      expect(restored.toolChain[0].outputSummary, 'saved');
      expect(restored.toolChain[1].callId, 'wire');
      expect(restored.toolChain[1].argsSummary, held.argsSummary);
      final after = projectRuntimeMessages([restored]);
      expect(after[1].toolStatus, PaperToolStatus.timeout);
      expect(after[2].toolStatus, PaperToolStatus.unconfirmed);
      expect(after.last.approvalState, PaperApprovalState.timeout);
      final old = OxToolCallTrace.fromJson({...held.toJson(), 'mcpLabel': 42});
      expect(projectRuntimeMessages([msg(id: 'old', tools: [old])]).single.toolName, 'weekday');
      expect(OxChatMessage.fromJson({...live.toJson(), 'approvalStatus': 'unknown'}).approvalStatus, isNull);
    });

    test('成功的工具调用投影为 toolCall', () {
      final out = projectRuntimeMessages([
        msg(id: 'm1', tools: [tool(name: 'read_file', args: 'a.txt', output: '内容')]),
      ]);
      expect(out.single.kind, PaperMessageKind.toolCall);
      expect(out.single.toolName, 'read_file');
      expect(out.single.toolStatus, PaperToolStatus.success);
      expect(out.single.fullOutput, '内容');
    });

    test('失败的工具调用投影为 toolResult 且状态 failed', () {
      final out = projectRuntimeMessages([
        msg(id: 'm1', tools: [tool(name: 'run', success: false, isError: true)]),
      ]);
      expect(out.single.kind, PaperMessageKind.toolResult);
      expect(out.single.toolStatus, PaperToolStatus.failed);
    });

    test('isError 同样标记失败', () {
      final out = projectRuntimeMessages([
        msg(id: 'm1', tools: [tool(name: 'run', isError: true)]),
      ]);
      expect(out.single.toolStatus, PaperToolStatus.failed);
    });

    test('多个工具按顺序展开', () {
      final out = projectRuntimeMessages([
        msg(id: 'm1', tools: [
          tool(name: 'a'),
          tool(name: 'b'),
          tool(name: 'c'),
        ]),
      ]);
      expect(out.length, 3);
      expect(out.map((e) => e.toolName), ['a', 'b', 'c']);
    });

    test('无输出时用参数摘要兜底', () {
      final out = projectRuntimeMessages([
        msg(id: 'm1', tools: [tool(name: 'x', args: '参数')]),
      ]);
      expect(out.single.text, '参数');
    });
  });

  group('投影：审批块', () {
    test('pending 审批投影为 approval + pending', () {
      final out = projectRuntimeMessages([
        msg(id: 'm1', text: 'rm -rf build', approval: OxApprovalStatus.pending),
      ]);
      final ap = out.firstWhere((e) => e.kind == PaperMessageKind.approval);
      expect(ap.approvalState, PaperApprovalState.pending);
      expect(ap.approvalCommand, 'rm -rf build');
    });

    test('approved / rejected 各自映射', () {
      final a = projectRuntimeMessages([
        msg(id: 'm1', text: 'x', approval: OxApprovalStatus.approved),
      ]).firstWhere((e) => e.kind == PaperMessageKind.approval);
      expect(a.approvalState, PaperApprovalState.approved);

      final r = projectRuntimeMessages([
        msg(id: 'm1', text: 'x', approval: OxApprovalStatus.rejected),
      ]).firstWhere((e) => e.kind == PaperMessageKind.approval);
      expect(r.approvalState, PaperApprovalState.rejected);
    });

    test('已过期的审批显示超时终态', () {
      final out = projectRuntimeMessages([
        msg(id: 'm1', text: 'x', approval: OxApprovalStatus.timeout),
      ]).firstWhere((e) => e.kind == PaperMessageKind.approval);
      expect(out.approvalState, PaperApprovalState.timeout);
    });
  });

  group('投影：流式占位', () {
    test('流式中空正文保留占位，列表不闪空', () {
      final out = projectRuntimeMessages([
        msg(id: 'm1', deliveryState: 'streaming'),
      ]);
      expect(out.length, 1);
      expect(out.single.kind, PaperMessageKind.agentMarkdown);
      expect(out.single.text, '');
    });

    test('已发送的空正文不产生占位', () {
      final out = projectRuntimeMessages([
        msg(id: 'm1', deliveryState: 'sent'),
      ]);
      expect(out, isEmpty);
    });
  });

  group('页面接线：真实数据驱动', () {
    testWidgets('传入 runtime 后显示真实会话消息', (tester) async {
      final rt = buildRuntime();
      addTearDown(rt.dispose);
      rt.createSession('测试会话');
      rt.sendStreaming('真实提问');
      // 让流式推进一点
      await tester.pump(const Duration(milliseconds: 100));

      await tester.pumpWidget(MaterialApp(home: PaperInkChatPage(runtime: rt)));
      await tester.pump();

      // 真实提问出现在页面上（不是演示文本）
      expect(find.textContaining('真实提问'), findsWidgets);
    });

    testWidgets('不传 runtime 时保留演示行为', (tester) async {
      await tester.pumpWidget(const MaterialApp(home: PaperInkChatPage()));
      await tester.pump();
      expect(find.byType(PaperInkChatPage), findsOneWidget);
      expect(tester.takeException(), isNull, reason: '演示态渲染不应抛异常');
      // 演示态必须渲染出实际对话内容，不是空白页
      expect(find.byType(Text), findsWidgets, reason: '演示态应有文字内容');
    });

    testWidgets('发送走数据层，消息进入 runtime', (tester) async {
      final rt = buildRuntime();
      addTearDown(rt.dispose);
      rt.createSession('会话');

      await tester.pumpWidget(MaterialApp(home: PaperInkChatPage(runtime: rt)));
      await tester.pump();

      final before = rt.messagesOf(rt.activeSessionId).length;
      rt.sendStreaming('通过数据层发送');
      await tester.pump();

      final after = rt.messagesOf(rt.activeSessionId);
      expect(after.length, greaterThan(before));
      expect(after.any((m) => m.text.contains('通过数据层发送')), isTrue);
    });
  });
}
