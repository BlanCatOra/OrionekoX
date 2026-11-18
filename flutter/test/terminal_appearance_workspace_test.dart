import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/appearance/appearance_center_page.dart';
import 'package:orionekox/features/life/life_hub_page.dart';
import 'package:orionekox/features/notifications/notifications_page.dart';
import 'package:orionekox/features/terminal/terminal_session_page.dart';
import 'package:orionekox/features/workspace/workspace_page.dart';

void main() {
  testWidgets('终端能力空态不创建会话且无可见命令输入框', (tester) async {
    final providers = OxAppProviders();
    await tester.pumpWidget(
      MaterialApp(
        home: OxThemeHost(
          controller: providers.themeController,
          child: TerminalSessionPage(providers: providers),
        ),
      ),
    );
    expect(find.text('当前环境不支持原生 PTY'), findsOneWidget);
    expect(find.text('PTY 运行中'), findsNothing);
    expect(find.byType(TextField), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    providers.dispose();
  });

  testWidgets('外观中心支持草稿取消回滚与保存', (tester) async {
    double latestScale = 1.0;
    final controller = OxThemeController(OxThemeVariant.paperInk);
    await tester.pumpWidget(
      MaterialApp(
        home: OxThemeHost(
          controller: controller,
          child: AppearanceCenterPage(
            themeController: controller,
            initialFontScale: 1.0,
            onFontScaleChanged: (v) => latestScale = v,
          ),
        ),
      ),
    );
    expect(find.text('已保存'), findsOneWidget);
    expect(controller.value, OxThemeVariant.paperInk);

    // 切换草稿预设：预览更新但不提前改动已保存主题控制器，点击取消后完整回滚
    await tester.tap(find.text('terminalMono'));
    await tester.pumpAndSettle();
    expect(find.text('保存方案'), findsOneWidget);
    expect(find.text('取消'), findsOneWidget);
    expect(controller.value, OxThemeVariant.paperInk);

    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(find.text('已保存'), findsOneWidget);
    expect(controller.value, OxThemeVariant.paperInk);
    expect(latestScale, 1.0);

    // 再次修改草稿并点击保存方案，确认持久化同步到控制器
    await tester.tap(find.text('obsidianGlass'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('保存方案'));
    await tester.pumpAndSettle();
    expect(find.text('已保存'), findsOneWidget);
    expect(controller.value, OxThemeVariant.obsidianGlass);
    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });

  testWidgets('工作区七态、通知语音链与生活共读在 360dp 下无异常', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final controller = OxThemeController();
    for (final widget in <Widget>[
      const WorkspacePage(),
      const NotificationsPage(),
      const LifeHubPage(),
      const Scaffold(
        body: OxBoundaryStateView(
          kind: OxStateKind.partial,
          title: '恢复核对',
          description: '部分任务已完成，等待确认剩余操作。',
          preservedWork: '草稿已保存',
        ),
      ),
    ]) {
      await tester.pumpWidget(
        MaterialApp(
          home: OxThemeHost(
            controller: controller,
            fontScale: 1.25,
            child: widget,
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));
      expect(tester.takeException(), isNull);
    }
    controller.dispose();
  });
}
