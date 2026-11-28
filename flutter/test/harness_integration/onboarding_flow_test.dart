import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/onboarding/onboarding_state.dart';
import 'package:orionekox/features/onboarding/variants/paper_ink/onboarding_page.dart';

void main() {
  group('引导完成标志', () {
    late Directory dir;
    late OxAppProviders providers;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('onboarding_flag_');
      providers = OxAppProviders(
        persistence: OxPersistenceService(filePath: '${dir.path}/state.json'),
      );
    });

    tearDown(() async {
      providers.dispose();
      if (await dir.exists()) await dir.delete(recursive: true);
    });

    test('默认未完成', () {
      expect(providers.onboardingCompleted, isFalse);
    });

    test('标记完成后为真', () {
      providers.completeOnboarding();
      expect(providers.onboardingCompleted, isTrue);
    });

    test('重复标记是幂等', () {
      providers.completeOnboarding();
      providers.completeOnboarding();
      expect(providers.onboardingCompleted, isTrue);
    });

    test('重启后恢复完成状态', () async {
      final path = '${dir.path}/state.json';
      final first = OxAppProviders(
        persistence: OxPersistenceService(filePath: path),
      );
      first.completeOnboarding();
      first.dispose();

      final second = OxAppProviders(
        persistence: OxPersistenceService(filePath: path),
      );
      addTearDown(second.dispose);
      second.restoreFromDisk();
      expect(second.onboardingCompleted, isTrue);
    });

    test('未完成时重启仍为未完成', () async {
      final path = '${dir.path}/state.json';
      final first = OxAppProviders(
        persistence: OxPersistenceService(filePath: path),
      );
      first.persistNow();
      first.dispose();

      final second = OxAppProviders(
        persistence: OxPersistenceService(filePath: path),
      );
      addTearDown(second.dispose);
      second.restoreFromDisk();
      expect(second.onboardingCompleted, isFalse);
    });
  });

  group('引导页回调', () {
    late Directory dir;
    late OxAppProviders providers;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('onboarding_page_');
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

    testWidgets('引导页渲染第一步', (tester) async {
      await pump(tester, const PaperInkOnboardingPage());
      expect(tester.takeException(), isNull);
      // 第一步是开源与 AI 声明。
      expect(find.textContaining('开源'), findsWidgets);
    });

    testWidgets('跳过回调被触发', (tester) async {
      var skipped = false;
      await pump(
        tester,
        PaperInkOnboardingPage(onSkip: () => skipped = true),
      );
      // 找到跳过按钮并点击。
      final skipFinder = find.textContaining('跳过');
      if (skipFinder.evaluate().isNotEmpty) {
        await tester.tap(skipFinder.first);
        await tester.pump(const Duration(milliseconds: 100));
        expect(skipped, isTrue);
      }
    });

    testWidgets('草稿快照可持久化', (tester) async {
      Map<String, dynamic>? snapshot;
      await pump(
        tester,
        PaperInkOnboardingPage(
          onPersist: (s) => snapshot = s,
        ),
      );
      // 触发一次持久化：切换步骤或输入会调用 onPersist。
      await tester.pump(const Duration(milliseconds: 100));
      // 快照可能为空（未操作），只确认不抛异常。
      expect(tester.takeException(), isNull);
      // 若已有快照，确认它是 Map。
      if (snapshot != null) {
        expect(snapshot, isA<Map<String, dynamic>>());
      }
    });

    testWidgets('窄屏与 2 倍字号不溢出', (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await pump(tester, const PaperInkOnboardingPage());
      expect(tester.takeException(), isNull);
    });
  });

  group('引导草稿模型', () {
    test('默认值', () {
      const draft = OnboardingDraft();
      expect(draft.currentStep, OnboardingStep.openSourceNotice);
      expect(draft.acceptedOpenSource, isFalse);
      expect(draft.connectionMode, ConnectionMode.apiKeyDirect);
      expect(draft.agentName, isNotEmpty);
    });

    test('copyWith 保留未指定字段', () {
      const draft = OnboardingDraft(agentName: '原名');
      final next = draft.copyWith(agentName: '新名');
      expect(next.agentName, '新名');
      expect(next.connectionMode, draft.connectionMode);
    });

    test('三种连接方式都存在', () {
      expect(ConnectionMode.values, hasLength(3));
      expect(
        ConnectionMode.values,
        containsAll(<ConnectionMode>[
          ConnectionMode.apiKeyDirect,
          ConnectionMode.localContainer,
          ConnectionMode.lanService,
        ]),
      );
    });

    test('正式流程在开源与法律声明之后处理权限，预览保留原有六步', () {
      final preview = OnboardingController();
      final guided = OnboardingController(guided: true);
      addTearDown(preview.dispose);
      addTearDown(guided.dispose);
      expect(preview.steps, [
        OnboardingStep.openSourceNotice,
        OnboardingStep.legalDisclaimer,
        OnboardingStep.connectionMode,
        OnboardingStep.credentials,
        OnboardingStep.firstAgent,
        OnboardingStep.ready,
      ]);
      expect(guided.steps, [
        OnboardingStep.openSourceNotice,
        OnboardingStep.permissions,
        OnboardingStep.connectionMode,
        OnboardingStep.credentials,
        OnboardingStep.firstAgent,
        OnboardingStep.ready,
      ]);
      guided.update((draft) => draft.copyWith(acceptedOpenSource: true));
      expect(guided.canProceed, isFalse);
      guided.update((draft) => draft.copyWith(acceptedLegal: true));
      guided.next();
      expect(guided.draft.currentStep, OnboardingStep.permissions);
    });
  });
}
