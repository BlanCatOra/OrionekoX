import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/onboarding/onboarding_variants_page.dart';

void main() {
  late Directory dir;
  late OxAppProviders providers;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('onboarding_');
    providers = OxAppProviders(
      persistence: OxPersistenceService(filePath: '${dir.path}/state.json'),
    );
  });

  tearDown(() async {
    providers.dispose();
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  Future<void> pump(WidgetTester tester, Widget page) async {
    await tester.pumpWidget(
      MaterialApp(
        home: OxThemeHost(
          controller: providers.themeController,
          child: Builder(builder: (context) => page),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 200));
  }

  testWidgets('三个引导变体入口全部可见', (tester) async {
    await pump(tester, OnboardingVariantsPage(providers: providers));
    expect(find.text('浅色纸墨'), findsOneWidget);
    expect(find.text('深色玻璃'), findsOneWidget);
    expect(find.text('深色终端'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('未完成时正常渲染三种引导变体', (tester) async {
    expect(providers.onboardingCompleted, isFalse);
    await pump(tester, OnboardingVariantsPage(providers: providers));
    expect(find.text('三种引导样式'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('已完成后仍可重新运行引导变体', (tester) async {
    providers.completeOnboarding();
    expect(providers.onboardingCompleted, isTrue);
    await pump(tester, OnboardingVariantsPage(providers: providers));
    expect(find.text('浅色纸墨'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('浅色纸墨变体可进入', (tester) async {
    await pump(tester, OnboardingVariantsPage(providers: providers));
    await tester.tap(find.text('浅色纸墨'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.takeException(), isNull);
  });

  testWidgets('深色玻璃变体可进入', (tester) async {
    await pump(tester, OnboardingVariantsPage(providers: providers));
    await tester.tap(find.text('深色玻璃'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.takeException(), isNull);
  });

  testWidgets('深色终端变体可进入', (tester) async {
    await pump(tester, OnboardingVariantsPage(providers: providers));
    await tester.tap(find.text('深色终端'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.takeException(), isNull);
  });

  testWidgets('未传 providers 时不崩溃', (tester) async {
    await pump(tester, const OnboardingVariantsPage());
    expect(find.text('三种引导样式'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
