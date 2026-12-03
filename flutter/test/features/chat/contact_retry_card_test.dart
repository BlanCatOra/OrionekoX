import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/widgets/ox_tool_call_card.dart';

const _stale = '计划或授权已变更，请重新查看。';

OxToolCallTrace _step(
  String action, {
  OxToolCallOutcome outcome = OxToolCallOutcome.success,
  String? output,
  String mcp = '',
}) => OxToolCallTrace(
  id: '$action-$outcome',
  toolName: 'agent_contact',
  argsSummary: '{"action":"$action"}',
  outputSummary: output ?? (outcome.isFailure ? _stale : '已完成'),
  durationMs: 1,
  mcpLabel: mcp,
  success: outcome == OxToolCallOutcome.success,
  isError: outcome.isFailure,
  outcome: outcome,
);

Future<void> _show(
  WidgetTester tester,
  List<OxToolCallTrace> steps, {
  OxApprovalStatus? approval,
  String backend = '',
}) async {
  final message = OxChatMessage.fromJson(
    OxChatMessage(
      id: 'turn',
      backend: backend,
      text: '',
      isUser: false,
      toolChain: steps,
    ).toJson(),
  )..approvalStatus = approval;
  bool open = false;
  await tester.pumpWidget(
    MaterialApp(
      home: OxThemeScope(
        tokens: OxThemes.paperInkDark,
        child: Scaffold(
          body: SingleChildScrollView(
            child: SizedBox(
              width: 312,
              child: StatefulBuilder(
                builder: (context, setState) => OxToolCallCard(
                  message: message,
                  expanded: open,
                  highlighted: false,
                  onToggle: () => setState(() => open = !open),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  final stale = _step('plan', outcome: OxToolCallOutcome.failed);
  final planned = _step('plan', output: '计划在 2030-04-30 18:00 判断是否联系');
  testWidgets('重新查看并安排后显示恢复状态，展开仍保留原失败', (tester) async {
    await _show(tester, [stale, _step('view'), planned]);
    expect(find.text('已重试成功'), findsOneWidget);
    expect(find.text('1 步未完成'), findsNothing);
    await tester.tap(find.text('已重试成功'));
    await tester.pumpAndSettle();
    expect(find.text('失败'), findsOneWidget);
    expect(find.textContaining(_stale, findRichText: true), findsOneWidget);
    expect(find.text('成功'), findsNWidgets(2));
    expect(
      find.textContaining(planned.outputSummary, findRichText: true),
      findsOneWidget,
    );
  });

  testWidgets('查看、跳过、不同意愿、远端调用、拒绝和其他错误均保留失败', (tester) async {
    for (final steps in [
      [stale, _step('view')],
      [stale, planned.copyWith(argsSummary: '{')],
      [stale, _step('skip')],
      [stale, _step('feel')],
      [stale, _step('plan', mcp: '其他服务')],
      [_step('plan', outcome: OxToolCallOutcome.denied), planned],
      [_step('plan', outcome: OxToolCallOutcome.rejected), planned],
      [
        _step('plan', outcome: OxToolCallOutcome.failed, output: '计划未保存'),
        planned,
      ],
      [planned, stale],
      [stale, planned, stale],
    ]) {
      await _show(tester, steps);
      expect(find.text('已重试成功'), findsNothing);
      expect(find.text('1 步未完成'), findsOneWidget);
    }
    await _show(tester, [stale, planned], backend: 'codex');
    expect(find.text('1 步未完成'), findsOneWidget);
    await _show(tester, [stale, planned], approval: OxApprovalStatus.pending);
    expect(find.text('已重试成功'), findsNothing);
    expect(find.text('等待审批'), findsWidgets);
  });
}
