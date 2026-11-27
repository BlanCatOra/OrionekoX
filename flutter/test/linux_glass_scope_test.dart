import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/widgets.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/app/ox_router.dart';
import 'package:orionekox/core/design_tokens/ox_appearance_types.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/widgets/ox_linux_glass_host.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/main.dart';
import 'package:ox_glass/ox_glass.dart';

void main() {
  testWidgets('窗口切换材质时保留面板内容并撤下背景滤镜', (tester) async {
    const child = Directionality(
      textDirection: TextDirection.ltr,
      child: SizedBox(
        width: 240,
        height: 120,
        child: OxRefractiveBackdrop(
          radius: 22,
          blurSigma: 5,
          child: OxFrostedSheetSurface(
            tintColor: Color(0x40889999),
            fallbackColor: Color(0x80eeeeee),
            borderColor: Color(0xff888888),
            highlightColor: Color(0x00ffffff),
            shadowColor: Color(0x00000000),
            child: Text('打开消息'),
          ),
        ),
      ),
    );
    for (final mode in [
      OxBackdropMode.opaque,
      OxBackdropMode.blur,
      OxBackdropMode.opaque,
    ]) {
      await tester.pumpWidget(OxGlassScope(mode: mode, child: child));
      expect(find.text('打开消息'), findsOneWidget);
      if (mode == OxBackdropMode.opaque) {
        final fills = tester.widgetList<DecoratedBox>(
          find.byType(DecoratedBox),
        );
        expect(
          fills.any(
            (box) =>
                box.decoration is BoxDecoration &&
                (box.decoration as BoxDecoration).color ==
                    const Color(0xffeeeeee),
          ),
          isTrue,
        );
      }
      expect(
        find.byType(BackdropFilter),
        findsNWidgets(mode == OxBackdropMode.blur ? 2 : 0),
      );
    }
  });

  testWidgets('Linux 聊天尊重应用、系统和皮肤的材质设置', (tester) async {
    final providers = OxAppProviders();
    final router = OxRouter();
    addTearDown(providers.dispose);
    addTearDown(router.dispose);
    addTearDown(
      tester.binding.platformDispatcher.clearAccessibilityFeaturesTestValue,
    );
    await tester.pumpWidget(OxApp(providers: providers, router: router));
    await tester.pumpAndSettle();
    OxBackdropMode mode() =>
        tester.widget<OxLinuxGlassHost>(find.byType(OxLinuxGlassHost)).mode;
    expect(mode(), OxBackdropMode.refractive);
    providers.updateHighContrast(true);
    await tester.pumpAndSettle();
    expect(mode(), OxBackdropMode.opaque);
    providers.updateHighContrast(false);
    providers.updateMotion(const OxMotionConfig(reduceMotion: true));
    await tester.pumpAndSettle();
    expect(mode(), OxBackdropMode.blur);
    providers.updateMotion(const OxMotionConfig());
    tester.binding.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(highContrast: true);
    await tester.pumpAndSettle();
    expect(mode(), OxBackdropMode.opaque);
    tester.binding.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    await tester.pumpAndSettle();
    expect(mode(), OxBackdropMode.blur);
    tester.binding.platformDispatcher.clearAccessibilityFeaturesTestValue();
    final original = OxAppearanceConfig.forVariant(OxThemeVariant.paperInk);
    for (final (config, expected) in [
      (
        original.copyWith(glassTier: OxGlassPerformanceTier.offFallback),
        OxBackdropMode.opaque,
      ),
      (original.copyWith(glassStrength: 0), OxBackdropMode.opaque),
      (
        original.copyWith(glassTier: OxGlassPerformanceTier.balancedStatic),
        OxBackdropMode.blur,
      ),
      (original, OxBackdropMode.refractive),
    ]) {
      providers.themeController.applyCommittedSkin(
        variant: OxThemeVariant.paperInk,
        config: config,
      );
      await tester.pumpAndSettle();
      expect(mode(), expected);
    }
    providers.themeController.setBrightnessMode(OxBrightnessMode.dark);
    providers.themeController.applyCommittedSkin(
      variant: OxThemeVariant.paperInk,
      config: original.copyWith(glassStrength: 0),
    );
    await tester.pumpAndSettle();
    expect(mode(), OxBackdropMode.opaque);
    await tester.pumpWidget(const SizedBox.shrink());
  }, skip: !Platform.isLinux);
}
