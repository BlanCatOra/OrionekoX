import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/app/ox_router.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/ox_action_guard.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

void main() {
  testWidgets('OxButton 绑定 OxActionGuard 后连点只执行一次', (tester) async {
    var count = 0;
    final guard = OxActionGuard();
    final controller = OxThemeController();

    await tester.pumpWidget(
      MaterialApp(
        home: OxThemeHost(
          controller: controller,
          child: Scaffold(
            body: OxButton(
              label: '提交动作',
              actionId: 'submit_1',
              actionGuard: guard,
              releaseOnComplete: false,
              onPressed: () => count += 1,
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('提交动作'));
    await tester.tap(find.text('提交动作'));
    await tester.pump();
    expect(count, 1);
    guard.finish('submit_1');
    controller.dispose();
  });

  testWidgets('OxButton busy 状态禁用重复点击', (tester) async {
    var count = 0;
    final controller = OxThemeController();
    await tester.pumpWidget(
      MaterialApp(
        home: OxThemeHost(
          controller: controller,
          child: Scaffold(
            body: OxButton(
              label: '保存中',
              busy: true,
              onPressed: () => count += 1,
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('保存中'));
    await tester.pump();
    expect(count, 0);
    controller.dispose();
  });

  testWidgets('OxDialog.confirm 取消返回 false 且不触发确认', (tester) async {
    bool? result;
    final controller = OxThemeController();
    await tester.pumpWidget(
      MaterialApp(
        home: OxThemeHost(
          controller: controller,
          child: Builder(
            builder: (ctx) => Scaffold(
              body: OxButton(
                label: '打开确认',
                onPressed: () async {
                  result = await OxDialog.confirm(
                    ctx,
                    title: '删除条目',
                    message: '确认后不可恢复。',
                    destructive: true,
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开确认'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(find.text('删除条目'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(result, isFalse);
    controller.dispose();
  });

  test('OxRouter 解析 ox://chat 与 ox://settings 深链并支持返回栈退栈', () {
    final router = OxRouter();
    router.openDeepLink('ox://chat/s9');
    expect(router.tab, OxMainTab.chat);
    expect(router.activeSubEntry?.targetId, 's9');
    expect(router.pop(), isTrue);
    expect(router.hasSubRoute, isFalse);

    router.openDeepLink('ox://settings/appearance');
    expect(router.tab, OxMainTab.settings);
    expect(router.activeSubEntry?.subRoute, OxSubRouteId.appearanceHub);
  });

  test('OxRouter 解析 ox://memory/recall 深链', () {
    final router = OxRouter();
    router.openDeepLink('ox://memory/recall');
    expect(router.tab, OxMainTab.memory);
    expect(router.activeSubEntry?.subRoute, OxSubRouteId.memoryRecall);
  });

  test('OxAppProviders 管理 Agent 切换、会话切换与终端草稿', () {
    final providers = OxAppProviders();
    providers.setAgent('architect');
    providers.setSession('s_custom');
    providers.updateTerminalDraft('dart analyze');
    expect(providers.currentAgentId, 'architect');
    expect(providers.currentSessionId, 's_custom');
    expect(providers.terminalDraft, 'dart analyze');
    providers.dispose();
  });
}
