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
    expect(find.text('暖纸朱砂'), findsOneWidget);
    expect(find.text('深空冰蓝'), findsOneWidget);
    expect(find.text('荧光终端'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('未完成时显示未完成状态', (tester) async {
    await pump(tester, OnboardingVariantsPage(providers: providers));
    expect(find.text('未完成 · 选择引导样式'), findsOneWidget);
  });

  testWidgets('已完成后显示已完成状态', (tester) async {
    providers.completeOnboarding();
    await pump(tester, OnboardingVariantsPage(providers: providers));
    expect(find.text('已完成 · 可重新运行'), findsOneWidget);
  });

  testWidgets('暖纸朱砂变体可进入', (tester) async {
    await pump(tester, OnboardingVariantsPage(providers: providers));
    await tester.tap(find.text('暖纸朱砂'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.takeException(), isNull);
  });

  testWidgets('深空冰蓝变体可进入', (tester) async {
    await pump(tester, OnboardingVariantsPage(providers: providers));
    await tester.tap(find.text('深空冰蓝'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.takeException(), isNull);
  });

  testWidgets('荧光终端变体可进入', (tester) async {
    await pump(tester, OnboardingVariantsPage(providers: providers));
    await tester.tap(find.text('荧光终端'));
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
