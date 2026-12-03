import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_page_route.dart';
import 'package:orionekox/features/appearance/motion_settings_page.dart';

void main() {
  testWidgets('页面转场与预览跟随系统、应用偏好和总开关', (tester) async {
    final providers = OxAppProviders();
    addTearDown(providers.dispose);
    final platform = tester.platformDispatcher;
    addTearDown(platform.clearAccessibilityFeaturesTestValue);
    void system(bool reduce) {
      platform.accessibilityFeaturesTestValue = FakeAccessibilityFeatures(
        disableAnimations: reduce,
      );
    }

    system(false);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(420, 980);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        builder: (_, child) => ListenableBuilder(
          listenable: providers,
          builder: (_, _) => OxMotionScope(
            config: providers.motion,
            child: OxThemeHost(
              controller: providers.themeController,
              child: child!,
            ),
          ),
        ),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => oxPushPage<void>(
                context,
                MotionSettingsPage(providers: providers),
              ),
              child: const Text('进入'),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final page = find.byType(MotionSettingsPage);
    Future<OxPageRoute<void>> open() async {
      await tester.tap(find.text('进入'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 1));
      return ModalRoute.of(tester.element(page))! as OxPageRoute<void>;
    }

    Future<void> back() async {
      Navigator.of(tester.element(page)).pop();
      await tester.pumpAndSettle();
    }

    bool springs() =>
        OxMotionScope.of(tester.element(find.byType(OxMagneticSnap)))
            .physicsEnabled;
    final normal = await open();
    await tester.pumpAndSettle();
    expect(
      find.text('标准 ${normal.transitionDuration.inMilliseconds} ms'),
      findsOneWidget,
    );
    expect(springs(), isTrue);

    system(true);
    await tester.pumpAndSettle();
    expect(find.text('系统已减弱动态'), findsOneWidget);
    expect(find.text('弹簧已关闭'), findsOneWidget);
    expect(springs(), isFalse);
    expect(providers.motion.reduceMotion, isFalse);
    await back();
    final reduced = await open();
    await tester.pump(const Duration(milliseconds: 40));
    expect(reduced.animation!.isCompleted, isTrue);
    expect(reduced.transitionDuration, const Duration(milliseconds: 100));
    expect(find.text('跟随系统'), findsOneWidget);
    await tester.pumpAndSettle();

    system(false);
    await tester.pumpAndSettle();
    expect(springs(), isTrue);
    await tester.tap(find.bySemanticsLabel('减弱动态效果'));
    await tester.pumpAndSettle();
    expect(providers.motion.reduceMotion, isTrue);
    expect(find.text('已减弱动态'), findsOneWidget);
    expect(find.text('淡入 100 ms'), findsOneWidget);
    await back();
    final appReduced = await open();
    expect(appReduced.transitionDuration, reduced.transitionDuration);
    await tester.pump(const Duration(milliseconds: 40));
    expect(appReduced.animation!.value, inExclusiveRange(0.0, 1.0));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('界面过渡动画'));
    await tester.pumpAndSettle();
    expect(find.text('直接切换'), findsOneWidget);
    expect(springs(), isFalse);
    await back();
    expect((await open()).transitionDuration, Duration.zero);
    await tester.pumpWidget(const SizedBox.shrink());
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));
}
