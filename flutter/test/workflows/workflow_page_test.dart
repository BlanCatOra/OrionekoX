import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/workflows/ox_workflow_store.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/integrations/automation_rules_page.dart';
import 'package:orionekox/features/integrations/workflow_runtime.dart';

void main() {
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
    await tester.tap(find.text('运行记录'));
    await tester.pumpAndSettle();
    expect(find.text('失败'), findsOneWidget);
    expect(find.textContaining('尚未配置可用的服务商或模型'), findsOneWidget);
    expect(chat.messages, isEmpty);
    await tester.tap(find.bySemanticsLabel('关闭面板'));
    await tester.pumpAndSettle();
    runtime.remove(runtime.store.rules().single);
    await tester.pumpAndSettle();
    expect(find.text('暂无自动化规则'), findsOneWidget);
    await tester.tap(find.text('全部运行记录'));
    await tester.pumpAndSettle();
    expect(find.text('周末书目 · 失败'), findsOneWidget);
    expect(find.textContaining('尚未配置可用的服务商或模型'), findsOneWidget);
  });
}
