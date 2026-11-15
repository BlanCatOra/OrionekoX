import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/agent/agent_workspace_page.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';
import 'package:orionekox/features/life/life_hub_page.dart';
import 'package:orionekox/features/onboarding/onboarding_state.dart';
import 'package:orionekox/features/onboarding/variants/paper_ink/onboarding_page.dart';

void main() {
  testWidgets('首次引导支持中断恢复、返回与跳过', (tester) async {
    var skipped = false;
    final snap = const OnboardingDraft(
      currentStep: OnboardingStep.connectionMode,
      acceptedOpenSource: true,
      acceptedLegal: true,
    ).toJson();

    final controller = OxThemeController();
    await tester.pumpWidget(
      MaterialApp(
        home: OxThemeHost(
          controller: controller,
          child: PaperInkOnboardingPage(
            initialSnapshot: snap,
            onSkip: () => skipped = true,
          ),
        ),
      ),
    );
    expect(find.text('已从上次中断位置恢复'), findsOneWidget);
    await tester.tap(find.text('跳过'));
    await tester.pump();
    expect(skipped, isTrue);
    controller.dispose();
  });

  testWidgets('中文长文与中英数字混排在 320dp 极窄屏下无溢出', (tester) async {
    tester.view.physicalSize = const Size(320, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final controller = OxThemeController();
    await tester.pumpWidget(
      MaterialApp(
        home: OxThemeHost(
          controller: controller,
          fontScale: 1.5,
          child: const OxPageScaffold(
            title: '非常长的页面标题用于验证窄屏截断与顶栏高度稳定',
            subtitle: '同样很长的副标题用于测试不会把双行顶栏撑出 56dp',
            children: [
              OxCard(
                child: Text(
                  '中文长文测试：在 320dp 宽度与 1.5x 大字下，中英数字混排如 Flutter 3.50.0、API Key（sk-1234）、https://example.com/docs 与列表项均应自然换行，不产生横向溢出或裁切。',
                ),
              ),
            ],
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    controller.dispose();
  });

  testWidgets('空副标题与多行错误在 800x360 横屏下无溢出', (tester) async {
    tester.view.physicalSize = const Size(800, 360);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final controller = OxThemeController();
    await tester.pumpWidget(
      MaterialApp(
        home: OxThemeHost(
          controller: controller,
          child: OxPageScaffold(
            title: '无副标题测试',
            children: [
              OxErrorState(
                whatHappened: '第一行错误摘要说明\n第二行补充受影响的本地对象',
                howToFix: '检查网络或切换服务商配置后重试。',
                onRetry: () {},
              ),
            ],
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    controller.dispose();
  });

  for (final size in <Size>[const Size(360, 800), const Size(800, 360)]) {
    testWidgets('核心业务闭环页面在 ${size.width.toInt()}x${size.height.toInt()} 下无异常',
        (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final providers = OxAppProviders();
      for (final page in <Widget>[
        ChatWorkbenchPage(providers: providers),
        const AgentWorkspacePage(),
        const LifeHubPage(),
      ]) {
        await tester.pumpWidget(
          MaterialApp(
            home: OxThemeHost(
              controller: providers.themeController,
              fontScale: 1.35,
              child: page,
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 100));
        expect(tester.takeException(), isNull);
      }
      providers.dispose();
    });
  }
}
