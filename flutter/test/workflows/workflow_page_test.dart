import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/tools/ox_schedule_reminder_tool.dart';
import 'package:orionekox/core/services/tools/ox_tool_registry.dart';
import 'package:orionekox/core/services/workflows/ox_workflow_store.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/integrations/automation_rules_page.dart';
import 'package:orionekox/features/integrations/workflow_runtime.dart';

OxAppProviders _readingProviders() => OxAppProviders()
  ..ensureBuiltinTools()
  ..upsertProvider(
    const OxProviderConfig(
      id: 'catalog',
      name: '书目模型',
      endpoint: 'https://models.example.test/v1',
      authType: 'none',
      models: ['reader-model', 'text-only'],
      selectedModel: 'reader-model',
      modelCapabilities: {
        'reader-model': OxModelCapabilities(),
        'text-only': OxModelCapabilities(supportsTools: false),
      },
    ),
  );

void main() {
  testWidgets('主动联系可配置收件会话、等待时长和语气，保存前不启动', (tester) async {
    tester.view.physicalSize = const Size(360, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final app = _readingProviders()..upsertAgent(const OxAgentSummary(
      id: 'friend', name: '小森', providerId: 'catalog', model: 'reader-model',
    ));
    final chat = OxChatRuntimeController(appProviders: app, seedInitialDemo: false)
      ..createSession('散步', agentId: 'friend');
    final session = chat.activeSessionId;
    final store = OxWorkflowStore.open(null);
    final runtime = OxWorkflowRuntime(store, chat);
    addTearDown(() {
      runtime.dispose();
      chat.dispose();
      app.dispose();
    });
    await tester.pumpWidget(MaterialApp(
      home: OxThemeHost(controller: app.themeController, child: Scaffold(
        body: OxContactTile(runtime: runtime, agentId: 'friend'),
      )),
    ));
    Future<void> tap(String label) async {
      final button = find.text(label, findRichText: true).last;
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();
    }
    await tap('主动联系');
    expect(find.textContaining('小森 · 散步'), findsOneWidget);
    expect(find.text('空闲时也判断'), findsOneWidget);
    Finder option(String label) => find.byWidgetPredicate(
      (w) => w is OxSwitch && w.semanticLabel == label,
    );
    expect(tester.widget<OxSwitch>(option('空闲时也判断')).value, isTrue);
    expect(find.text('空闲检查间隔'), findsOneWidget);
    expect(find.textContaining('跟随全局'), findsOneWidget);
    final save = find.text('仅开启此联系', findRichText: true).last;
    expect(save.hitTestable(), findsOneWidget);
    final bottom = tester.getBottomLeft(save);
    await tester.ensureVisible(find.text('话题和语气'));
    await tester.pumpAndSettle();
    expect(tester.getBottomLeft(save), bottom);
    expect(store.rules(), isEmpty);
    await tap('联系时机');
    await tap('按间隔');
    expect(find.byType(OxSwitch), findsNothing);
    await tester.enterText(find.byType(EditableText).first, '12');
    await tester.pumpAndSettle();
    await tap('没有回复时');
    await tap('再发 2 次');
    expect(find.textContaining('24 小时、48 小时'), findsOneWidget);
    expect(store.rules(), isEmpty);
    await tap('仅开启此联系');
    final rule = store.rules().single;
    expect(rule.session, session);
    expect(rule.minutes, 720);
    expect(rule.trigger, OxWorkflowTrigger.idle);
    expect(store.policy.enabled, isFalse);
    expect(store.contactEnabled(rule.id), isTrue);
    expect(store.contactLimit(rule.id), 3);
    expect(store.openRuns(), isEmpty);
    await tap('主动联系');
    expect(find.text('已开启主动联系'), findsOneWidget);
    await tester.tap(find.byType(OxSwitch).first);
    await tester.pumpAndSettle();
    await tap('暂停主动联系');
    expect(store.rule(rule.id)!.enabled, isFalse);
    expect(store.nextDue(), isNull);
    store.savePolicy(const OxWorkflowPolicy(allowChat: false));
    await tap('主动联系');
    expect(find.byType(OxSwitch), findsNothing);
    expect(find.text('自动写入会话已关闭'), findsOneWidget);
    await tap('前往授权设置');
    final write = find.byWidgetPredicate((w) =>
      w is OxSwitch && w.semanticLabel == '允许自动写入会话');
    await tester.ensureVisible(write);
    await tester.tap(write);
    await tester.pumpAndSettle();
    expect(find.text('连续未回复上限（0 为不限）'), findsOneWidget);
    await tester.enterText(find.byType(EditableText).last, '0');
    await tester.pumpAndSettle();
    await tap('保存设置');
    expect(store.policy.unansweredLimit, 0);
    expect(store.contactEnabled(rule.id), isFalse);
    await tap('仅开启此联系');
    expect(store.contactEnabled(rule.id), isTrue);
    expect(store.policy.enabled, isFalse);
    expect(chat.setSessionApiModel(chat.activeSession,
        providerId: 'catalog', model: 'reader-model'), isNull);
    app.upsertAgent(app.activeAgentById('friend')!.copyWith(providerId: 'removed'));
    await tap('主动联系');
    await tap('联系时机');
    await tap('按情绪与互动');
    expect(find.text('空闲时也判断'), findsOneWidget);
    expect(find.textContaining('Agent 可按感受安排每次联系'), findsOneWidget);
    final owner = app.activeAgentById('friend')!;
    app.setSessionToolMode(session, owner.id, OxToolPermissionMode.readOnly);
    expect(app.canOfferContactTool(owner, session), isFalse);
    app.setSessionToolMode(session, owner.id, null);
    expect(app.canOfferContactTool(owner, session), isTrue);
    expect(option('允许提前联系'), findsNothing);
    await tap('保存设置');
    expect(store.contactLimitChoice(rule.id), 3);
    expect(store.contactMode(rule.id),OxContactMode.mood);
    expect(store.nextDue(),isNull);
    final granted=store.ownedContact('friend',session)!;
    store.changeContact('friend',session,store.contactVersion(granted),'plan',
      at:DateTime.now().add(const Duration(days:1)).millisecondsSinceEpoch,
      feeling:'期待',topic:'出游');
    await tap('主动联系');
    expect(find.textContaining('期待 · 出游'), findsOneWidget);
    await tap('跳过本轮联系');
    expect(store.nextDue(),isNull);
    await tap('主动联系');
    await tap('近期意愿与互动');
    await tap('清除近期记录');
    await tap('保留');
    expect(store.contactHistory(rule.id),hasLength(1));
    await tap('清除近期记录');
    await tap('清除并跳过');
    expect(store.contactHistory(rule.id),isEmpty);
    expect(store.nextDue(),isNull);

  });

  testWidgets('窄屏大字号可启用调度、选择提醒时间并确认取消', (tester) async {
    tester.view.physicalSize = const Size(320, 680);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetViewInsets);
    final app = OxAppProviders();
    app.themeController.setBrightnessMode(OxBrightnessMode.dark);
    final chat = OxChatRuntimeController(
      appProviders: app,
      seedInitialDemo: false,
    );
    final store = OxWorkflowStore.open(null);
    final runtime = OxWorkflowRuntime(store, chat);
    addTearDown(() {
      runtime.dispose();
      chat.dispose();
      app.dispose();
    });
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: const TextScaler.linear(2),
            disableAnimations: true,
          ),
          child: child!,
        ),
        home: OxThemeHost(
          controller: app.themeController,
          child: AutomationRulesPage(runtime: runtime),
        ),
      ),
    );

    Future<void> tapText(String label) async {
      final button = find.text(label, findRichText: true);
      await tester.ensureVisible(button);
      await tester.pumpAndSettle();
      await tester.tap(button);
      await tester.pumpAndSettle();
    }

    Future<void> chooseTime(String hour, String minute) async {
      await tapText('提醒时间');
      await tester.tap(find.byTooltip('Switch to text input mode'));
      await tester.pumpAndSettle();
      final fields = find.descendant(
        of: find.byType(TimePickerDialog),
        matching: find.byType(EditableText),
      );
      await tester.enterText(fields.first, hour);
      await tester.enterText(fields.last, minute);
      tester.view.viewInsets = const FakeViewPadding(bottom: 280);
      await tester.pumpAndSettle();
      await tapText('确定');
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
    }

    await tapText('新建');
    await tapText('自定义规则');
    await tapText('一次性提醒');
    await tester.enterText(find.byType(EditableText).first, '归还图书');
    await tester.enterText(find.byType(EditableText).last, '带上借阅卡。');
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    final policyRow = find.widgetWithText(OxListTile, '自动运行设置').last;
    final policyTitle = find.descendant(
      of: policyRow,
      matching: find.text('自动运行设置'),
    );
    await tester.ensureVisible(policyTitle);
    await tester.pumpAndSettle();
    await tester.tap(policyTitle);
    await tester.pumpAndSettle();
    final enabling = find.bySemanticsLabel('启用自动运行').last;
    await tester.ensureVisible(enabling);
    await tester.tap(enabling);
    await tester.pumpAndSettle();
    await tapText('保存设置');
    expect(store.policy.enabled, isTrue);
    expect(find.text('归还图书'), findsOneWidget);
    expect(find.text('带上借阅卡。'), findsOneWidget);
    tester.view.viewInsets = const FakeViewPadding(bottom: 280);
    await tester.pumpAndSettle();
    await tapText('安排提醒');
    expect(find.text('请选择提醒日期和时间。'), findsOneWidget);
    expect(store.rules(), isEmpty);
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();

    await tapText('提醒日期');
    final picker = find.byType(DatePickerDialog);
    final today = tester.widget<DatePickerDialog>(picker).currentDate;
    await tapText('确定');
    await chooseTime('00', '00');
    await tapText('安排提醒');
    expect(find.text('提醒时间需要晚于当前时间。'), findsOneWidget);
    expect(store.rules(), isEmpty);

    await tapText('提醒日期');
    await tester.tap(find.byTooltip('Next month'));
    await tester.pumpAndSettle();
    await tapText('2');
    await tapText('确定');
    await chooseTime('09', '07');
    await tapText('安排提醒');

    final rule = store.rules().single;
    final at = DateTime(today.year, today.month + 1, 2, 9, 7);
    expect(rule.trigger, OxWorkflowTrigger.once);
    expect(rule.onceAtMs, at.millisecondsSinceEpoch);
    expect(rule.session, chat.activeSessionId);
    expect(rule.prompt, '带上借阅卡。');
    expect(find.text('原定时间 ${oxReminderTimeLabel(at)}'), findsOneWidget);
    expect(find.text('提醒内容'), findsOneWidget);
    expect(find.text('立即运行'), findsNothing);
    expect(tester.takeException(), isNull);

    await tapText('取消提醒');
    await tapText('保留提醒');
    expect(store.rule(rule.id), isNotNull);
    await tapText('取消提醒');
    await tester.tap(
      find.descendant(
        of: find.byType(Dialog),
        matching: find.widgetWithText(OxButton, '取消提醒'),
      ),
    );
    await tester.pumpAndSettle();
    expect(store.rule(rule.id), isNull);
    expect(store.history(rule.id).single.status, OxWorkflowStatus.cancelled);
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    await tapText('全部运行记录');
    expect(find.text('归还图书 · 已取消'), findsOneWidget);
    expect(find.text('带上借阅卡。'), findsOneWidget);
    expect(find.text('原定时间 ${oxReminderTimeLabel(at)}'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('闲暇阅读使用明确选择的会话和时间，并遵循已有自动运行授权', (tester) async {
    final app = _readingProviders();
    const agent = OxAgentSummary(
      id: 'reader',
      name: '读者',
      providerId: 'catalog',
    );
    const bridge = OxAgentSummary(id: 'bridge', name: '助理', harness: 'codex');
    app.upsertAgent(agent);
    app.upsertAgent(bridge);
    final chat = OxChatRuntimeController(
      appProviders: app,
      seedInitialDemo: false,
    )..createSession('图书笔记', agentId: agent.id);
    final readingSession = chat.activeSessionId;
    chat.createSession('纯文本记录', agentId: agent.id, modelOverride: 'text-only');
    chat.createSession('桥接会话', agentId: bridge.id);
    chat.createSession('借阅事务', agentId: 'ox');
    final currentSession = chat.activeSessionId;
    final store = OxWorkflowStore.open(null);
    final runtime = OxWorkflowRuntime(store, chat);
    addTearDown(() {
      runtime.dispose();
      chat.dispose();
      app.dispose();
    });
    await tester.pumpWidget(
      MaterialApp(
        home: OxThemeHost(
          controller: app.themeController,
          child: AutomationRulesPage(runtime: runtime),
        ),
      ),
    );

    Future<void> tapText(String text) async {
      final label = find.text(text, findRichText: true).last;
      await tester.pumpAndSettle();
      await tester.ensureVisible(label);
      await tester.pumpAndSettle();
      await tester.tap(label);
      await tester.pumpAndSettle();
    }

    await tapText('新建');
    await tapText('闲暇阅读');
    final name = find.byType(EditableText).first;
    final timeField = find.descendant(
      of: find.byKey(const ValueKey('daily-time')),
      matching: find.byType(EditableText),
    );
    expect(tester.widget<EditableText>(name).controller.text, '闲暇阅读');
    expect(tester.widget<EditableText>(timeField).controller.text, '20:00');
    expect(find.text('选择所属会话'), findsOneWidget);
    expect(find.text('请开启自动运行并允许自动写入会话。'), findsOneWidget);
    expect(find.text('启动时'), findsNothing);
    expect(find.text('作品发布'), findsNothing);
    expect(store.rules(), isEmpty);

    await tapText('保存规则');
    expect(find.text('请选择执行会话并填写指令。'), findsOneWidget);
    expect(store.rules(), isEmpty);
    await tapText('执行会话');
    expect(find.text('选择执行会话'), findsOneWidget);
    expect(find.text('读者 · 图书笔记'), findsOneWidget);
    expect(find.textContaining('纯文本记录'), findsNothing);
    expect(find.textContaining('桥接会话'), findsNothing);
    await tapText('读者 · 图书笔记');

    await tester.ensureVisible(name);
    await tester.enterText(name, '日常阅读');
    await tester.ensureVisible(timeField);
    await tester.enterText(timeField, '20:05');
    FocusManager.instance.primaryFocus?.unfocus();
    app.toolRegistry.setPolicy('agent_reading', OxToolPolicy.deny);
    await tapText('保存规则');
    expect(find.text('会话配置已变化，请检查 API 模型和阅读工具权限。'), findsOneWidget);
    expect(store.rules(), isEmpty);
    app.toolRegistry.setPolicy('agent_reading', OxToolPolicy.ask);
    await tapText('保存规则');

    final rule = store.rules().single;
    expect(rule.name, '日常阅读');
    expect(rule.agent, agent.id);
    expect(rule.session, readingSession);
    expect(rule.trigger, OxWorkflowTrigger.daily);
    expect(rule.minutes, 20 * 60 + 5);
    expect(rule.prompt, allOf(contains('agent_reading'), contains('感想')));
    expect(chat.activeSessionId, currentSession);
    expect(store.openRuns(), isEmpty);
    final due = DateTime.fromMillisecondsSinceEpoch(rule.nextMs!);
    expect(store.collectDue(due), isEmpty);
    expect(store.history(rule.id), isEmpty);

    await runtime.automation.updatePolicy(
      const OxWorkflowPolicy(enabled: true, allowChat: true),
    );
    final run = store.run(store.collectDue(due).single)!;
    expect(run.trigger, OxWorkflowTrigger.daily.name);
    expect(run.agent, agent.id);
    expect(run.session, readingSession);
  });

  testWidgets('从阅读入口安排手动规则时只可绑定该 Agent 的会话', (tester) async {
    final app = _readingProviders();
    const agent = OxAgentSummary(
      id: 'reader',
      name: '读者',
      providerId: 'catalog',
    );
    app.upsertAgent(agent.copyWith(toolPolicy: 'never'));
    final chat = OxChatRuntimeController(
      appProviders: app,
      seedInitialDemo: false,
    )..createSession('阅读会话', agentId: agent.id);
    final readingSession = chat.activeSessionId;
    chat.createSession('其他会话', agentId: 'ox');
    final store = OxWorkflowStore.open(null)
      ..savePolicy(const OxWorkflowPolicy(enabled: true));
    final runtime = OxWorkflowRuntime(store, chat);
    addTearDown(() {
      runtime.dispose();
      chat.dispose();
      app.dispose();
    });

    await tester.pumpWidget(
      MaterialApp(
        home: OxThemeHost(
          controller: app.themeController,
          child: Scaffold(
            body: Builder(
              builder: (context) => OxButton(
                label: '安排阅读',
                onPressed: () => AutomationRulesPage.showLeisureReadingPreset(
                  context,
                  runtime: runtime,
                  agentId: agent.id,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('安排阅读'));
    await tester.pumpAndSettle();
    expect(find.text('请先为 Agent 配置支持工具调用的 API 会话，并启用阅读工具。'), findsOneWidget);
    expect(find.text('保存规则'), findsNothing);
    await tester.tap(find.bySemanticsLabel('关闭面板'));
    await tester.pumpAndSettle();
    app.upsertAgent(agent);
    await tester.tap(find.text('安排阅读'));
    await tester.pumpAndSettle();
    expect(find.text('选择所属会话'), findsOneWidget);
    final sessions = find.widgetWithText(OxListTile, '执行会话');
    await tester.tap(sessions);
    await tester.pumpAndSettle();
    expect(find.textContaining('其他会话'), findsNothing);
    await tester.tap(find.text('读者 · 阅读会话').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('手动'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('daily-time')), findsNothing);
    await tester.ensureVisible(find.text('保存规则'));
    await tester.tap(find.text('保存规则'));
    await tester.pumpAndSettle();

    final rule = store.rules().single;
    expect(rule.trigger, OxWorkflowTrigger.manual);
    expect(rule.agent, agent.id);
    expect(rule.session, readingSession);
    expect(rule.nextMs, isNull);
    expect(store.openRuns(), isEmpty);
  });

  testWidgets('今日的提醒详情显示实际顺延日期，历史保留完成和过期回执', (tester) async {
    final app = OxAppProviders();
    final chat = OxChatRuntimeController(
      appProviders: app,
      seedInitialDemo: false,
    );
    final store = OxWorkflowStore.open(null)
      ..savePolicy(
        const OxWorkflowPolicy(enabled: true, quietStart: 23, quietEnd: 8),
      );
    final runtime = OxWorkflowRuntime(store, chat);
    addTearDown(() {
      runtime.dispose();
      chat.dispose();
      app.dispose();
    });
    final agent = chat.activeSession.agentId;
    final day = DateTime.now();
    final planned = DateTime(day.year, day.month, day.day + 2, 23, 45);
    final deferred = DateTime(day.year, day.month, day.day + 3, 8);
    const content = '把展览资料带到阅览室。';
    final rule = runtime.scheduleOnce(
      name: '展览资料',
      agent: agent,
      session: chat.activeSessionId,
      prompt: content,
      at: planned,
    );
    expect(store.collectDue(planned), isEmpty);
    final next = runtime.todayOverview(agent, now: planned).next!;
    expect(next.id, rule.id);
    expect(next.scheduledAt, deferred);

    await tester.pumpWidget(
      MaterialApp(
        home: OxThemeHost(
          controller: app.themeController,
          child: Scaffold(
            body: Builder(
              builder: (context) => OxButton(
                label: '查看今日安排',
                onPressed: () => AutomationRulesPage.showRuleDetails(
                  context,
                  runtime: runtime,
                  agentId: agent,
                  ruleId: next.id,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('查看今日安排'));
    await tester.pumpAndSettle();
    expect(find.text('提醒详情'), findsOneWidget);
    expect(find.text(content), findsOneWidget);
    expect(find.text('原定时间 ${oxReminderTimeLabel(planned)}'), findsOneWidget);
    expect(find.text('顺延至 ${oxReminderTimeLabel(deferred)}'), findsOneWidget);
    expect(find.text('立即运行'), findsNothing);

    final started = deferred.add(const Duration(minutes: 5));
    final run = store.collectDue(started).single;
    expect(store.claim(run, time: started), isTrue);
    expect(store.finish(run, OxWorkflowStatus.succeeded, text: '已提醒。'), isTrue);
    final late = runtime.scheduleOnce(
      name: '借阅回执',
      agent: agent,
      session: chat.activeSessionId,
      prompt: '检查借阅回执。',
      at: deferred.add(const Duration(days: 2)),
    );
    final expires = DateTime.fromMillisecondsSinceEpoch(late.onceExpiresMs!);
    expect(store.collectDue(expires), isEmpty);
    expect(store.history(late.id).single.status, OxWorkflowStatus.skipped);

    await tester.pumpAndSettle();
    expect(find.text('取消提醒'), findsNothing);
    await tester.tap(find.text('运行记录'));
    await tester.pumpAndSettle();
    expect(find.text('已提醒。'), findsOneWidget);
    expect(find.text('实际开始时间 ${oxReminderTimeLabel(started)}'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('关闭面板').last);
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('关闭面板'));
    await tester.pumpAndSettle();

    await tester.pumpWidget(
      MaterialApp(
        home: OxThemeHost(
          controller: app.themeController,
          child: AutomationRulesPage(runtime: runtime),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('全部运行记录', findRichText: true));
    await tester.pumpAndSettle();
    expect(find.text('借阅回执 · 已跳过'), findsOneWidget);
    expect(find.text('一次性提醒已过期。'), findsOneWidget);
    expect(find.text('展览资料 · 已完成'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('详情面板按 Agent 和标识打开指定运行与规则', (tester) async {
    final app = OxAppProviders();
    const agent = OxAgentSummary(id: 'reader', name: '读者');
    app.upsertAgent(agent);
    final chat = OxChatRuntimeController(
      appProviders: app,
      seedInitialDemo: false,
    )..createSession('书目', agentId: agent.id);
    final store = OxWorkflowStore.open(null);
    final runtime = OxWorkflowRuntime(store, chat);
    addTearDown(() {
      runtime.dispose();
      chat.dispose();
      app.dispose();
    });
    final rule = runtime.save(
      name: '图书归还',
      agent: agent.id,
      session: chat.activeSessionId,
      prompt: '核对图书归还记录。',
      trigger: OxWorkflowTrigger.interval,
      minutes: 15,
    );
    final run = store.enqueue(rule.id);
    store.finish(run.id, OxWorkflowStatus.succeeded, text: '归还记录已核对。');
    final newer = store.enqueue(rule.id);
    store.finish(newer.id, OxWorkflowStatus.failed, text: '最新运行回执。');
    runtime.save(
      name: '借阅统计',
      agent: agent.id,
      session: chat.activeSessionId,
      prompt: '整理图书借阅统计。',
      trigger: OxWorkflowTrigger.manual,
    );

    final innerNavigator = GlobalKey<NavigatorState>();
    final outerNavigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: outerNavigator,
        home: OxThemeHost(
          controller: app.themeController,
          child: Navigator(
            key: innerNavigator,
            onGenerateRoute: (_) => MaterialPageRoute<void>(
              builder: (context) => Material(
                child: Column(
                  children: [
                    OxButton(
                      label: '查看指定运行',
                      onPressed: () => AutomationRulesPage.showRunDetails(
                        context,
                        runtime: runtime,
                        agentId: agent.id,
                        runId: run.id,
                      ),
                    ),
                    OxButton(
                      label: '查看指定规则',
                      onPressed: () => AutomationRulesPage.showRuleDetails(
                        context,
                        runtime: runtime,
                        agentId: agent.id,
                        ruleId: rule.id,
                      ),
                    ),
                    OxButton(
                      label: '查看其他 Agent 的运行',
                      onPressed: () => AutomationRulesPage.showRunDetails(
                        context,
                        runtime: runtime,
                        agentId: 'ox',
                        runId: run.id,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('查看指定运行'));
    await tester.pumpAndSettle();
    expect(innerNavigator.currentState!.canPop(), isTrue);
    expect(outerNavigator.currentState!.canPop(), isFalse);
    expect(find.text('图书归还 · 已完成'), findsOneWidget);
    expect(find.text('归还记录已核对。'), findsOneWidget);
    expect(find.text('最新运行回执。'), findsNothing);
    await tester.tap(find.bySemanticsLabel('关闭面板'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('查看指定规则'));
    await tester.pumpAndSettle();
    expect(find.text('图书归还'), findsOneWidget);
    expect(find.text('每 15 分钟'), findsOneWidget);
    expect(find.text('借阅统计'), findsNothing);
    await tester.tap(find.bySemanticsLabel('关闭面板'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('查看其他 Agent 的运行'));
    await tester.pumpAndSettle();
    expect(find.text('运行记录不可用。'), findsOneWidget);
    expect(find.text('归还记录已核对。'), findsNothing);
  });

  testWidgets('原会话删除后可以选择另一会话，归档期间禁止运行', (tester) async {
    final app = OxAppProviders();
    final owner = OxAgentSummary(id: 'reader', name: '读者');
    app.upsertAgent(owner);
    final chat = OxChatRuntimeController(
      appProviders: app,
      seedInitialDemo: false,
    )..createSession('旧书目', agentId: owner.id);
    final old = chat.activeSessionId;
    final runtime = OxWorkflowRuntime(OxWorkflowStore.open(null), chat);
    await runtime.initialize();
    addTearDown(() {
      runtime.dispose();
      chat.dispose();
      app.dispose();
    });
    final rule = runtime.save(
      name: '阅读排期',
      agent: owner.id,
      session: old,
      prompt: '列出今天要读的书',
      trigger: OxWorkflowTrigger.interval,
      minutes: 30,
    );
    chat.createSession('新书目', agentId: owner.id);
    final target = chat.activeSessionId;
    chat.createSession('另一位 Agent 的书目', agentId: 'ox');
    chat.deleteSession(old);
    await tester.pumpWidget(
      MaterialApp(
        home: OxThemeHost(
          controller: app.themeController,
          child: Material(child: AutomationRulesPage(runtime: runtime)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('读者 · 待绑定会话'), findsOneWidget);
    await tester.tap(find.text('绑定会话'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(OxListTile, '执行会话'));
    await tester.pumpAndSettle();
    expect(find.textContaining('另一位 Agent 的书目'), findsNothing);
    await tester.tap(find.text('读者 · 新书目').last);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('保存规则'));
    await tester.tap(find.text('保存规则'));
    await tester.pumpAndSettle();
    expect(runtime.store.rule(rule.id)!.session, target);
    expect(runtime.store.rule(rule.id)!.enabled, isFalse);
    expect(find.text('读者 · 新书目'), findsOneWidget);
    app.upsertAgent(owner.copyWith(archived: true));
    await tester.pumpAndSettle();
    expect(find.text('Agent 不可用 · 新书目'), findsOneWidget);
    OxButton runButton() =>
        tester.widget<OxButton>(find.widgetWithText(OxButton, '立即运行'));
    expect(runButton().onPressed, isNull);
    app.upsertAgent(owner);
    await tester.pumpAndSettle();
    expect(runButton().onPressed, isNotNull);
    expect(runtime.store.rule(rule.id)!.enabled, isFalse);
    expect(runtime.store.history(rule.id), isEmpty);
  });

  testWidgets('窄屏大字号可编辑长名称的规则，删除仍需确认', (tester) async {
    tester.view.physicalSize = const Size(360, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final app = OxAppProviders();
    final chat = OxChatRuntimeController(
      appProviders: app,
      seedInitialDemo: false,
    );
    final runtime = OxWorkflowRuntime(OxWorkflowStore.open(null), chat);
    await runtime.initialize();
    addTearDown(() {
      runtime.dispose();
      chat.dispose();
      app.dispose();
    });
    final name = '每周读书会的图书馆借阅与归还提醒';
    runtime.save(
      name: name,
      agent: chat.activeSession.agentId,
      session: chat.activeSessionId,
      prompt: '核对借阅情况',
      trigger: OxWorkflowTrigger.interval,
      minutes: 75,
    );
    await tester.pumpWidget(
      MaterialApp(
        builder: (ctx, child) => MediaQuery(
          data: MediaQuery.of(ctx).copyWith(
            textScaler: const TextScaler.linear(1.8),
            disableAnimations: true,
          ),
          child: child!,
        ),
        home: OxThemeHost(
          controller: app.themeController,
          child: Material(child: AutomationRulesPage(runtime: runtime)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final menu = find.byTooltip('规则操作');
    await tester.ensureVisible(menu);
    await tester.tap(menu);
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除规则'));
    await tester.pumpAndSettle();
    expect(find.text('删除「$name」？'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(runtime.store.rules().single.name, name);
    expect(tester.takeException(), isNull);
  });

  testWidgets('普通规则页校验输入、保存、关闭重开，未配置模型的运行显示真实失败', (tester) async {
    final app = OxAppProviders();
    final chat = OxChatRuntimeController(
      appProviders: app,
      seedInitialDemo: false,
    );
    final runtime = OxWorkflowRuntime(OxWorkflowStore.open(null), chat);
    await runtime.initialize();
    addTearDown(() {
      runtime.dispose();
      chat.dispose();
      app.dispose();
    });
    Future<void> show(Widget page) async {
      await tester.pumpWidget(
        MaterialApp(
          home: OxThemeHost(
            controller: app.themeController,
            child: Material(child: page),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    final page = AutomationRulesPage(runtime: runtime);
    await show(page);
    expect(find.text('暂无自动化规则'), findsOneWidget);
    await tester.tap(find.text('新建'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('自定义规则', findRichText: true));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('保存规则'));
    await tester.tap(find.text('保存规则'));
    await tester.pumpAndSettle();
    expect(find.text('请选择执行会话并填写指令。'), findsOneWidget);
    await tester.enterText(find.byType(EditableText).first, '周末书目');
    await tester.enterText(find.byType(EditableText).last, '核对书架上的初版本。');
    await tester.ensureVisible(find.text('保存规则'));
    await tester.tap(find.text('保存规则'));
    await tester.pumpAndSettle();
    expect(find.text('周末书目'), findsOneWidget);
    await show(const SizedBox());
    await show(page);
    await tester.tap(find.text('立即运行'));
    await tester.pumpAndSettle();
    expect(find.text('上次运行 · 失败'), findsOneWidget);
    await tester.tap(find.text('运行记录'));
    await tester.pumpAndSettle();
    expect(find.text('失败'), findsOneWidget);
    expect(find.textContaining('尚未配置可用的服务商或模型'), findsOneWidget);
    expect(chat.messages, isEmpty);
    await tester.tap(find.bySemanticsLabel('关闭面板'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('规则操作'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('编辑规则'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('每天'));
    await tester.pumpAndSettle();
    final clock = find.descendant(
      of: find.byKey(const ValueKey('daily-time')),
      matching: find.byType(EditableText),
    );
    await tester.enterText(clock, '24:00');
    await tester.ensureVisible(find.text('保存规则'));
    await tester.tap(find.text('保存规则'));
    await tester.pumpAndSettle();
    expect(find.text('请输入 00:00 至 23:59 的时间。'), findsOneWidget);
    await tester.ensureVisible(clock);
    await tester.enterText(clock, '7：45');
    await tester.ensureVisible(find.text('保存规则'));
    await tester.tap(find.text('保存规则'));
    await tester.pumpAndSettle();
    expect(find.text('每日 07:45'), findsOneWidget);
    expect(runtime.store.rules().single.minutes, 465);
    await tester.tap(find.byTooltip('规则操作'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('编辑规则'));
    await tester.pumpAndSettle();
    expect(tester.widget<EditableText>(clock).controller.text, '07:45');
    await tester.tap(find.text('间隔'));
    await tester.pumpAndSettle();
    final interval = find.descendant(
      of: find.byKey(const ValueKey('interval-minutes')),
      matching: find.byType(EditableText),
    );
    await tester.enterText(interval, '0');
    await tester.ensureVisible(find.text('保存规则'));
    await tester.tap(find.text('保存规则'));
    await tester.pumpAndSettle();
    expect(find.text('请输入至少 1 分钟的整数。'), findsOneWidget);
    await tester.ensureVisible(interval);
    await tester.enterText(interval, '75');
    await tester.ensureVisible(find.text('保存规则'));
    await tester.tap(find.text('保存规则'));
    await tester.pumpAndSettle();
    expect(find.text('每 75 分钟'), findsOneWidget);
    await tester.tap(find.byTooltip('规则操作'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('编辑规则'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('作品发布'));
    await tester.pumpAndSettle();
    final toggle = find.byType(OxSwitch);
    expect(tester.widget<OxSwitch>(toggle).value, isFalse);
    await tester.ensureVisible(toggle);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('保存规则'));
    await tester.tap(find.text('保存规则'));
    await tester.pumpAndSettle();
    expect(find.text('作品发布时'), findsOneWidget);
    expect(
      runtime.store.rules().single.trigger,
      OxWorkflowTrigger.artifactPublished,
    );
    expect(runtime.store.rules().single.enabled, isTrue);
    expect(runtime.automation.policy.enabled, isFalse);
    await tester.tap(find.byTooltip('规则操作'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除规则'));
    await tester.pumpAndSettle();
    expect(find.text('删除「周末书目」？'), findsOneWidget);
    await tester.tap(find.text('删除'));

    await tester.pumpAndSettle();
    expect(find.text('暂无自动化规则'), findsOneWidget);
    await tester.tap(find.text('全部运行记录'));
    await tester.pumpAndSettle();
    expect(find.text('周末书目 · 失败'), findsOneWidget);
    expect(find.textContaining('尚未配置可用的服务商或模型'), findsOneWidget);
  });
}
