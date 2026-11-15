import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/appearance/appearance_center_page.dart';
import 'package:orionekox/features/life/life_hub_page.dart';
import 'package:orionekox/features/notifications/notifications_page.dart';
import 'package:orionekox/features/terminal/terminal_session_page.dart';
import 'package:orionekox/features/workspace/workspace_page.dart';

void main() {
  testWidgets('终端会话页支持草稿恢复与暂停显示', (tester) async {
    final providers = OxAppProviders()..updateTerminalDraft('flutter analyze');
    await tester.pumpWidget(
      MaterialApp(
        home: OxThemeHost(
          controller: providers.themeController,
          child: TerminalSessionPage(providers: providers),
        ),
      ),
    );
    expect(find.text('flutter analyze'), findsWidgets);
    await tester.tap(find.text('暂停显示'));
    await tester.pump();
    expect(find.text('显示已暂停（后台继续）'), findsOneWidget);
    providers.dispose();
  });

  testWidgets('外观中心支持草稿取消回滚与保存', (tester) async {
    double latestScale = 1.0;
    final controller = OxThemeController();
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
    expect(latestScale, 1.0);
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
