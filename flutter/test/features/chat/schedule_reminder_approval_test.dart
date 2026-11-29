import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/services/tools/ox_schedule_reminder_tool.dart';
import 'package:orionekox/core/widgets/ox_button.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/widgets/ox_tool_call_card.dart';

void main() {
  testWidgets('窄屏审批卡显示一次提醒的时间和内容', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    const args = '{"title":"归还图书","reminder":"把书交到服务台","delay_minutes":15}';
    const pending = OxToolCallTrace(
      id: 'pending-reminder',
      toolName: OxScheduleReminderTool.name,
      argsSummary: args,
      outputSummary: '',
      durationMs: 0,
      success: false,
    );
    final message = OxChatMessage(
      id: 'reminder-message',
      isUser: false,
      text: '',
      toolChain: const [pending],
      approvalStatus: OxApprovalStatus.pending,
    );
    final decisions = <OxApprovalStatus>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MediaQuery(
            data: const MediaQueryData(
              textScaler: TextScaler.linear(1.8),
              highContrast: true,
            ),
            child: OxThemeScope(
              tokens: OxThemes.paperInk,
              child: SingleChildScrollView(
                child: OxToolCallCard(
                  message: message,
                  approval: (tool: pending, decide: decisions.add),
                  expanded: false,
                  highlighted: false,
                  onToggle: () {},
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('预约提醒').hitTestable(), findsOneWidget);
    expect(find.text('归还图书').hitTestable(), findsOneWidget);
    expect(find.text('把书交到服务台').hitTestable(), findsOneWidget);
    expect(find.text('确认后 15 分钟').hitTestable(), findsOneWidget);
    expect(find.text(args), findsNothing);
    expect(find.text('批准执行'), findsNothing);
    expect(tester.takeException(), isNull);

    await tester.tap(find.widgetWithText(OxButton, '拒绝'));
    await tester.tap(find.widgetWithText(OxButton, '确认提醒'));
    expect(decisions, [OxApprovalStatus.rejected, OxApprovalStatus.approved]);
  });
}
