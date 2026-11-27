import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/workflows/ox_workflow_store.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/integrations/automation_rules_page.dart';
import 'package:orionekox/features/integrations/workflow_runtime.dart';

void main() {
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
