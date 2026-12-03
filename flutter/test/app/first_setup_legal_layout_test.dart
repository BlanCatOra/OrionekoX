import 'dart:io';
import 'dart:ui' show CheckedState;

import 'package:flutter/semantics.dart' show SemanticsAction;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/services/ox_first_setup_progress.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/widgets/ox_button.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/features/onboarding/first_setup_page.dart';
import 'package:orionekox/features/onboarding/variants/paper_ink/onboarding_page.dart';

const _consentLabel = '我已阅读开源协议与法律声明';
final _consent = find.bySemanticsLabel(_consentLabel);
final _next = find.widgetWithText(OxButton, '继续');

Future<OxAppProviders> _mount(
  WidgetTester tester,
  Size size,
  double scale,
) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  final directory = Directory.systemTemp.createTempSync(
    'ox-first-setup-legal-',
  );
  addTearDown(() => directory.deleteSync(recursive: true));
  final providers = OxAppProviders(
    persistence: OxPersistenceService(filePath: '${directory.path}/state.json'),
  )..beginFirstSetup();
  addTearDown(providers.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: OxThemeScope(
        tokens: OxThemes.paperInkDark,
        child: FirstSetupPage(providers: providers),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return providers;
}

OxFirstSetupProgress? _savedProgress(OxAppProviders providers) {
  final state = OxPersistenceService(filePath: providers.persistence!.filePath);
  return OxFirstSetupProgress.fromJson(state.loadSync()['firstSetupProgress']);
}

Future<void> _key(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pumpAndSettle();
}

Future<void> _tabTo(WidgetTester tester, FocusNode target) async {
  for (var i = 0; i < 12 && !target.hasPrimaryFocus; i++) {
    await _key(tester, LogicalKeyboardKey.tab);
  }
  expect(target.hasPrimaryFocus, isTrue);
}

FocusNode _focusOf(WidgetTester tester, Finder child) =>
    Focus.of(tester.element(child), createDependency: false);

void _expectVisibleFooter(WidgetTester tester, Size size) {
  expect(_consent.hitTestable(), findsOneWidget);
  expect(_next.hitTestable(), findsOneWidget);
  final scroll = find.descendant(
    of: find.byType(PaperInkOnboardingPage),
    matching: find.byType(ListView),
  );
  final body = tester.getRect(scroll);
  final consent = tester.getRect(_consent);
  final next = tester.getRect(_next);
  for (final target in [consent, next]) {
    expect(target.width, greaterThanOrEqualTo(44));
    expect(target.height, greaterThanOrEqualTo(44));
    expect(target.top, greaterThanOrEqualTo(body.bottom));
    expect(target.bottom, lessThanOrEqualTo(size.height));
  }
  expect(consent.overlaps(next), isFalse);
  expect(tester.widget<OxButton>(_next).onPressed, isNull);
}

void main() {
  final linux = TargetPlatformVariant.only(TargetPlatform.linux);

  testWidgets('小窗首屏可用键盘读许可、勾选并继续配置', (tester) async {
    const size = Size(640, 480);
    final providers = await _mount(tester, size, 1);
    expect(providers.firstSetupProgress, isNull);
    expect(_savedProgress(providers), isNull);
    await _tabTo(tester, _focusOf(tester, find.text('现在配置')));
    await _key(tester, LogicalKeyboardKey.enter);
    expect(find.text('开源与法律声明'), findsOneWidget);
    _expectVisibleFooter(tester, size);
    final check = tester.getSemantics(_consent).getSemanticsData();
    expect(check.flagsCollection.isChecked, CheckedState.isFalse);
    expect(check.hasAction(SemanticsAction.tap), isTrue);
    final beforeReading = _savedProgress(providers)!;
    expect(beforeReading.acceptedOpenSource, isFalse);
    expect(beforeReading.acceptedLegal, isFalse);

    final licenseLink = find.text('开源许可');
    await _tabTo(tester, _focusOf(tester, licenseLink));
    await _key(tester, LogicalKeyboardKey.enter);
    final license = find.byWidgetPredicate(
      (widget) =>
          widget is SelectableText &&
          widget.data?.trimLeft().startsWith(
                'GNU AFFERO GENERAL PUBLIC LICENSE',
              ) ==
              true,
    );
    expect(license, findsOneWidget);
    final original = tester.widget<SelectableText>(license).data!;
    expect(original, contains('15. Disclaimer of Warranty.'));
    expect(original, contains('16. Limitation of Liability.'));
    final back = find
        .descendant(
          of: find.byType(OxTopBarBackAction),
          matching: find.byType(GestureDetector),
        )
        .first;
    final backFocus = _focusOf(tester, back);
    await _tabTo(tester, backFocus);
    final scroll = Scrollable.of(tester.element(license)).position;
    final start = scroll.pixels;
    await _key(tester, LogicalKeyboardKey.pageDown);
    final below = scroll.pixels;
    expect(below, greaterThan(start));
    await _key(tester, LogicalKeyboardKey.pageUp);
    expect(scroll.pixels, lessThan(below));
    expect(backFocus.hasPrimaryFocus, isTrue);
    await _key(tester, LogicalKeyboardKey.enter);
    expect(license, findsNothing);
    _expectVisibleFooter(tester, size);
    expect(_savedProgress(providers)?.toJson(), beforeReading.toJson());

    await _tabTo(tester, _focusOf(tester, find.text(_consentLabel)));
    await _key(tester, LogicalKeyboardKey.space);
    expect(
      tester
          .getSemantics(_consent)
          .getSemanticsData()
          .flagsCollection
          .isChecked,
      CheckedState.isTrue,
    );
    expect(tester.widget<OxButton>(_next).onPressed, isNotNull);
    expect(providers.firstSetupProgress?.acceptedOpenSource, isTrue);
    expect(providers.firstSetupProgress?.acceptedLegal, isTrue);
    expect(_savedProgress(providers)?.acceptedOpenSource, isTrue);
    expect(_savedProgress(providers)?.acceptedLegal, isTrue);
    await _key(tester, LogicalKeyboardKey.space);
    expect(tester.widget<OxButton>(_next).onPressed, isNull);
    expect(_savedProgress(providers)?.acceptedOpenSource, isFalse);
    expect(_savedProgress(providers)?.acceptedLegal, isFalse);
    await _key(tester, LogicalKeyboardKey.enter);
    expect(tester.widget<OxButton>(_next).onPressed, isNotNull);
    await _key(tester, LogicalKeyboardKey.tab);
    expect(_focusOf(tester, find.text('继续')).hasPrimaryFocus, isTrue);
    await _key(tester, LogicalKeyboardKey.enter);
    expect(find.text('权限申请与等级'), findsOneWidget);
    expect(_consent, findsNothing);
    final saved = _savedProgress(providers)!;
    expect(saved.step, OnboardingStep.permissions);
    expect(saved.acceptedOpenSource, isTrue);
    expect(saved.acceptedLegal, isTrue);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  }, variant: linux);

  testWidgets('宽窗并列确认动作，窄窗大字上下排列且仍在首屏', (tester) async {
    const wide = Size(1280, 720);
    await _mount(tester, wide, 1);
    await tester.tap(find.text('现在配置'));
    await tester.pumpAndSettle();
    _expectVisibleFooter(tester, wide);
    expect(
      tester.getRect(_consent).right,
      lessThan(tester.getRect(_next).left),
    );
    expect(
      tester.getCenter(_consent).dy,
      closeTo(tester.getCenter(_next).dy, 1),
    );

    const narrow = Size(480, 480);
    tester.view.physicalSize = narrow;
    tester.platformDispatcher.textScaleFactorTestValue = 1.8;
    await tester.pumpAndSettle();
    _expectVisibleFooter(tester, narrow);
    expect(
      tester.getRect(_consent).bottom,
      lessThan(tester.getRect(_next).top),
    );
    await tester.tap(find.text(_consentLabel));
    await tester.pumpAndSettle();
    expect(tester.widget<OxButton>(_next).onPressed, isNotNull);
    await tester.tap(_next);
    await tester.pumpAndSettle();
    expect(find.text('权限申请与等级'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  }, variant: linux);
}
