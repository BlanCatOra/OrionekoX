import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/services/attachments/ox_workspace_store.dart';
import 'package:orionekox/core/services/tools/ox_schedule_follow_up_tool.dart';
import 'package:orionekox/core/services/tools/ox_schedule_reminder_tool.dart';
import 'package:orionekox/core/services/workflows/ox_workflow_store.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/agent/agent_today_page.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/widgets/ox_tool_call_card.dart';
import 'package:orionekox/features/integrations/automation_rules_page.dart';
import 'package:orionekox/features/integrations/workflow_runtime.dart';

const _path = 'catalog/updates.md';
const _title = '馆藏更新';
const _keyword = 'New:';
const _filterLabel = '检查含「$_keyword」的行（区分大小写）';

void _narrowScreen(WidgetTester tester) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(320, 760);
  addTearDown(tester.view.reset);
}

Widget _app(Widget child, {bool dark = false}) => MaterialApp(
  themeMode: dark ? ThemeMode.dark : ThemeMode.light,
  darkTheme: ThemeData.dark(),
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context).copyWith(
      textScaler: const TextScaler.linear(2),
      highContrast: true,
      alwaysUse24HourFormat: true,
      disableAnimations: true,
    ),
    child: OxThemeScope(
      tokens: dark ? OxThemes.obsidianGlass : OxThemes.paperInk,
      child: child!,
    ),
  ),
  home: child,
);

Finder _text(String label) => find.text(label, findRichText: true);

Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.pump();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

OxWorkflowRuntime _runtime() {
  final providers = OxAppProviders();
  providers.workspaceStore.upsert(
    const OxWorkspaceFile(
      path: _path,
      kind: OxWorkspaceFileKind.code,
      content: 'New: Reading room directory\nClosed on holidays.',
    ),
  );
  final chat = OxChatRuntimeController(
    appProviders: providers,
    seedInitialDemo: false,
  )..createSession('图书馆公告');
  final store = OxWorkflowStore.open(null)
    ..savePolicy(
      const OxWorkflowPolicy(enabled: true, quietStart: 0, quietEnd: 0),
    );
  final runtime = OxWorkflowRuntime(store, chat);
  addTearDown(() {
    runtime.dispose();
    chat.dispose();
    providers.dispose();
  });
  return runtime;
}

OxWorkflowRule _schedule(OxWorkflowRuntime runtime) => runtime.scheduleFollowUp(
  OxScheduleFollowUpTool.parse({
    'title': _title,
    'workspace_path': _path,
    'contains': _keyword,
    'interval_minutes': 120,
  }),
  agent: runtime.chat.activeSession.agentId,
  session: runtime.chat.activeSessionId,
  sourceKey: 'approved-catalog-check',
);

void main() {
  testWidgets('窄屏审批显示确切来源、频率和过滤，确认后从回执打开计划', (tester) async {
    _narrowScreen(tester);
    const args =
        '{"title":"$_title","workspace_path":"$_path",'
        '"contains":"$_keyword","daily_at":"09:05"}';
    const pending = OxToolCallTrace(
      id: 'follow-up-call',
      toolName: OxScheduleFollowUpTool.name,
      argsSummary: args,
      outputSummary: '',
      durationMs: 0,
      success: false,
    );
    final decisions = <OxApprovalStatus>[];
    final opened = <String>[];
    Future<void> display(
      OxToolCallTrace trace, {
      required bool awaiting,
    }) async {
      await tester.pumpWidget(
        _app(
          Scaffold(
            body: SingleChildScrollView(
              child: OxToolCallCard(
                message: OxChatMessage(
                  id: 'follow-up-reply',
                  isUser: false,
                  text: '',
                  toolChain: [trace],
                  approvalStatus: awaiting
                      ? OxApprovalStatus.pending
                      : OxApprovalStatus.approved,
                ),
                approval: awaiting
                    ? (tool: trace, decide: decisions.add)
                    : null,
                expanded: false,
                highlighted: false,
                onToggle: () {},
                followUpDetailsAction: (id) =>
                    () => opened.add(id),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    await display(pending, awaiting: true);
    expect(_text('安排定时跟进'), findsOneWidget);
    expect(_text(_title), findsOneWidget);
    expect(_text('每日 09:05（本机时间）'), findsOneWidget);
    expect(_text('共享工作区 $_path'), findsOneWidget);
    expect(_text(_filterLabel), findsOneWidget);
    expect(_text(args), findsNothing);
    await _tap(tester, find.bySemanticsLabel('确认跟进'));
    expect(decisions, [OxApprovalStatus.approved]);

    await display(pending.copyWith(argsSummary: '{}'), awaiting: true);
    expect(_text('无法读取跟进计划参数。'), findsOneWidget);
    expect(
      tester.widget<OxButton>(find.widgetWithText(OxButton, '确认跟进')).onPressed,
      isNull,
    );

    const ruleId = 'saved-follow-up-id';
    await display(
      pending.copyWith(success: true, followUpRuleId: ruleId),
      awaiting: false,
    );
    expect(_text('共享工作区 $_path'), findsNothing);
    expect(_text(_filterLabel), findsNothing);
    expect(_text(ruleId), findsNothing);
    await _tap(tester, find.bySemanticsLabel('查看跟进计划'));
    expect(opened, [ruleId]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('跟进详情检查来源、暂停恢复、修改频率并保留删除记录', (tester) async {
    _narrowScreen(tester);
    final runtime = _runtime();
    final rule = _schedule(runtime);
    await tester.pumpWidget(
      _app(AutomationRulesPage(runtime: runtime), dark: true),
    );
    await tester.pumpAndSettle();

    await _tap(tester, _text(_title));
    expect(_text('跟进计划'), findsOneWidget);
    expect(_text(_path), findsOneWidget);
    expect(_text(_filterLabel), findsOneWidget);
    final next = DateTime.fromMillisecondsSinceEpoch(rule.nextMs!);
    expect(_text('下次检查 ${oxReminderTimeLabel(next)}'), findsWidgets);
    await _tap(tester, _text('立即检查'));
    expect(
      runtime.store.history(rule.id).single.status,
      OxWorkflowStatus.succeeded,
    );

    await _tap(tester, _text('检查记录'));
    expect(_text('已建立跟进基线。'), findsOneWidget);
    await _tap(tester, find.bySemanticsLabel('关闭面板').last);

    await _tap(tester, _text('暂停跟进'));
    expect(runtime.store.rule(rule.id)!.enabled, isFalse);
    expect(runtime.store.rule(rule.id)!.nextMs, isNull);
    expect(_text('立即检查'), findsNothing);
    await _tap(tester, _text('恢复跟进'));
    expect(runtime.store.rule(rule.id)!.enabled, isTrue);
    expect(runtime.store.rule(rule.id)!.nextMs, isNotNull);

    await _tap(tester, find.byTooltip('跟进计划操作'));
    await _tap(tester, _text('编辑跟进'));
    expect(find.byType(DropdownButton<String>), findsNothing);
    expect(_text('执行指令'), findsNothing);
    expect(_text('手动'), findsNothing);
    expect(_text('启动时'), findsNothing);
    expect(_text('作品发布'), findsNothing);
    final fields = find.descendant(
      of: find.byType(OxTextField),
      matching: find.byType(EditableText),
    );
    expect(fields, findsNWidgets(2));
    await tester.enterText(fields.first, '复查馆藏公告');
    await tester.ensureVisible(fields.last);
    await tester.enterText(fields.last, '45');
    tester.view.viewInsets = const FakeViewPadding(bottom: 280);
    await tester.pumpAndSettle();
    await _tap(tester, _text('保存跟进'));
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    final edited = runtime.store.rule(rule.id)!;
    expect(edited.name, '复查馆藏公告');
    expect(edited.minutes, 45);
    expect(edited.session, rule.session);
    expect(edited.agent, rule.agent);
    expect(edited.followUp!.toJson(), rule.followUp!.toJson());

    await _tap(tester, find.byTooltip('跟进计划操作'));
    await _tap(tester, _text('删除跟进'));
    await _tap(
      tester,
      find.descendant(
        of: find.byType(Dialog),
        matching: find.widgetWithText(OxButton, '删除跟进'),
      ),
    );
    expect(runtime.store.rule(rule.id), isNull);
    expect(_text('已删除'), findsOneWidget);
    expect(_text('立即检查'), findsNothing);
    expect(find.byTooltip('跟进计划操作'), findsNothing);
    await _tap(tester, _text('检查记录'));
    expect(_text('已建立跟进基线。'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Today 展示真实进行中的检查和下次时间，点击打开对应记录', (tester) async {
    _narrowScreen(tester);
    final runtime = _runtime();
    final rule = _schedule(runtime);
    final run = runtime.store.enqueue(rule.id);
    expect(runtime.store.claim(run.id), isTrue);
    final now = DateTime.now();
    await tester.pumpWidget(
      _app(
        AgentTodayPage(
          providers: runtime.chat.appProviders!,
          agentId: rule.agent,
          workflows: runtime,
          clock: () => now,
        ),
      ),
    );
    await tester.pumpAndSettle();

    Finder row(String status) => find.byWidgetPredicate(
      (widget) =>
          widget is OxListTile &&
          widget.title == _title &&
          widget.subtitle!.startsWith(status),
    );
    final active = row('正在检查');
    expect(active, findsOneWidget);
    expect(tester.widget<OxListTile>(active).subtitle, isNot(contains('\n')));
    final scheduled = row('下次检查');
    await tester.ensureVisible(scheduled);
    final at = DateTime.fromMillisecondsSinceEpoch(rule.nextMs!);
    String padded(int value) => value.toString().padLeft(2, '0');
    final year = at.year == now.year ? '' : '${at.year}年';
    expect(
      tester.widget<OxListTile>(scheduled).subtitle,
      '下次检查 $year${at.month}月${at.day}日 ${padded(at.hour)}:${padded(at.minute)}',
    );

    await _tap(tester, active);
    expect(_text('检查记录'), findsWidgets);
    expect(_text('手动检查'), findsOneWidget);
    await _tap(tester, find.bySemanticsLabel('关闭面板'));
    await _tap(tester, scheduled);
    expect(_text('跟进计划'), findsOneWidget);
    expect(_text(_path), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('原会话校验拦住同一 Agent 的另一个会话', (tester) async {
    final runtime = _runtime();
    final rule = _schedule(runtime);
    runtime.chat.createSession('另一个会话', agentId: rule.agent);
    await tester.pumpWidget(
      _app(
        Scaffold(
          body: Builder(
            builder: (context) => OxButton(
              label: '查看详情',
              onPressed: () => AutomationRulesPage.showRuleDetails(
                context,
                runtime: runtime,
                agentId: rule.agent,
                ruleId: rule.id,
                originSessionId: runtime.chat.activeSessionId,
              ),
            ),
          ),
        ),
      ),
    );
    await _tap(tester, _text('查看详情'));
    expect(_text('跟进计划不可用。'), findsOneWidget);
    expect(_text(_path), findsNothing);
    expect(_text('立即检查'), findsNothing);

    await _tap(tester, find.bySemanticsLabel('关闭面板'));
    runtime.chat.switchSession(rule.session!);
    await _tap(tester, _text('查看详情'));
    expect(_text('跟进计划'), findsOneWidget);
    expect(_text(_path), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
