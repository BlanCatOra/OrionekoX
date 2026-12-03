import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/app/ox_router.dart';
import 'package:orionekox/core/design_tokens/ox_appearance_types.dart';
import 'package:orionekox/core/design_tokens/ox_contrast_audit.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/widgets/ox_segmented_control.dart';
import 'package:orionekox/core/widgets/ox_text_field.dart';
import 'package:orionekox/features/appearance/appearance_center_page.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';
import 'package:orionekox/main.dart';

const _canvas = 0xffe3f1ff;
const _session = 'field-notes';
const _message = '继续记录河岸的水位。';
const _terminalEvents = MethodChannel('orionekox/terminal_events');
final _appearance = find.byType(AppearanceCenterPage);
final _mode = find.byType(OxSegmentedControl<OxBrightnessMode>);

Future<({OxAppProviders providers, OxRouter router})> _openApp(
  WidgetTester tester,
  OxPersistenceService disk,
) async {
  final providers = OxAppProviders(persistence: disk);
  final router = OxRouter();
  addTearDown(providers.dispose);
  addTearDown(router.dispose);
  await tester.pumpWidget(
    OxApp(persistence: disk, providers: providers, router: router),
  );
  await tester.pumpAndSettle();
  return (providers: providers, router: router);
}

Future<void> _reach(WidgetTester tester, Finder control) async {
  if (control.evaluate().isEmpty) {
    final content = find
        .descendant(of: _appearance, matching: find.byType(Scrollable))
        .first;
    await tester.scrollUntilVisible(control, 180, scrollable: content);
  }
  await tester.ensureVisible(control);
  await tester.pumpAndSettle();
  expect(control.hitTestable(), findsOneWidget);
}

Future<void> _tap(WidgetTester tester, Finder control) async {
  await _reach(tester, control);
  await tester.tap(control.hitTestable());
  await tester.pumpAndSettle();
}

OxThemeTokens _expectChat(WidgetTester tester, Brightness expected) {
  final context = tester.element(find.byType(ChatWorkbenchPage));
  final tokens = OxThemeScope.of(context);
  final colors = tokens.colors;
  expect(tokens.brightness, expected);
  expect(Theme.of(context).brightness, expected);
  expect(find.text(_message), findsOneWidget);
  final wordmark = tester.widget<Text>(find.text('OrionekoX'));
  expect(
    OxContrastAudit.contrastRatio(wordmark.style!.color!, colors.canvas),
    greaterThanOrEqualTo(4.5),
  );
  expect(
    OxContrastAudit.contrastRatio(colors.inkPrimary, colors.readingSurface),
    greaterThanOrEqualTo(4.5),
  );
  return tokens;
}

void main() {
  testWidgets('自定义浅色底色只用于浅色外观，系统切换和冷开同步明暗', (tester) async {
    final directory = Directory.systemTemp.createTempSync(
      'ox-canvas-system-mode-',
    );
    addTearDown(() => directory.deleteSync(recursive: true));
    final filePath = '${directory.path}/state.json';
    final disk = OxPersistenceService(filePath: filePath);
    const agent = 'field-agent';
    disk.saveSync({
      'onboardingCompleted': true,
      'theme': 'paperInk',
      'themeBrightnessMode': 'system',
      'agentId': agent,
      'agents': [OxAgentSummary(id: agent, name: '观测助手').toJson()],
      'activeChatSessionId': _session,
      'chatSessions': [
        OxChatSessionMeta(
          id: _session,
          title: '河岸笔记',
          agentId: agent,
          updatedAt: '',
        ).toJson(),
      ],
      'chatMessages': {
        _session: [
          OxChatMessage(
            id: 'river-reading',
            isUser: true,
            text: _message,
          ).toJson(),
        ],
      },
    });

    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_terminalEvents, (_) async => null);
    addTearDown(
      () => messenger.setMockMethodCallHandler(_terminalEvents, null),
    );
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(600, 960);
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;

    Future<void> system(Brightness brightness) async {
      tester.platformDispatcher.platformBrightnessTestValue = brightness;
      await tester.pumpAndSettle();
    }

    final (:providers, :router) = await _openApp(tester, disk);
    final defaultLight = _expectChat(tester, Brightness.light).colors.canvas;
    await system(Brightness.dark);
    final defaultDark = _expectChat(tester, Brightness.dark).colors.canvas;
    expect(defaultDark, isNot(defaultLight));

    Future<void> openAppearance() async {
      router.pushSubRoute(OxSubRouteId.appearanceHub);
      await tester.pumpAndSettle();
      expect(_appearance, findsOneWidget);
    }

    Future<void> expectSystemMode() async {
      await _reach(tester, find.text('跟随系统'));
      expect(
        tester
            .widget<OxSegmentedControl<OxBrightnessMode>>(_mode)
            .selectedValue,
        OxBrightnessMode.system,
      );
    }

    Future<void> closeAppearance() async {
      expect(router.pop(), isTrue);
      await tester.pumpAndSettle();
    }

    await openAppearance();
    await expectSystemMode();
    await _tap(tester, find.byKey(const ValueKey('ox_swatch_canvas')));
    final colorInput = find.descendant(
      of: find.byWidgetPredicate(
        (widget) => widget is OxTextField && widget.label == 'HEX 颜色',
      ),
      matching: find.byType(EditableText),
    );
    await tester.ensureVisible(colorInput);
    await tester.enterText(colorInput, '#E3F1FF');
    await tester.pumpAndSettle();
    final apply = find.text('应用');
    await tester.ensureVisible(apply);
    await tester.pumpAndSettle();
    await tester.tap(apply.hitTestable());
    await tester.pumpAndSettle();
    final canvasScope = find.text('自定义页面底色用于浅色外观');
    await _reach(tester, canvasScope);
    expect(
      OxThemeScope.of(tester.element(canvasScope)).brightness,
      Brightness.dark,
    );
    await _tap(tester, find.text('保存方案'));
    expect(providers.themeController.committedConfig?.canvasHex, _canvas);
    await closeAppearance();

    final darkCanvas = _expectChat(tester, Brightness.dark).colors.canvas;
    expect(OxContrastAudit.relativeLuminance(darkCanvas), lessThan(0.10));
    await system(Brightness.light);
    final lightCanvas = _expectChat(tester, Brightness.light).colors.canvas;
    expect(lightCanvas, isNot(defaultLight));
    expect(lightCanvas, isNot(darkCanvas));
    expect(lightCanvas.b, greaterThan(lightCanvas.r));
    expect(
      providers.themeController.appearanceFor(Brightness.light)?.canvasHex,
      _canvas,
    );
    expect(
      providers.themeController.appearanceFor(Brightness.dark)?.canvasHex,
      isNot(_canvas),
    );
    await system(Brightness.dark);
    expect(_expectChat(tester, Brightness.dark).colors.canvas, darkCanvas);

    await openAppearance();
    await expectSystemMode();
    await _tap(tester, find.text('浅色'));
    await closeAppearance();
    expect(_expectChat(tester, Brightness.light).colors.canvas, lightCanvas);
    await openAppearance();
    await _tap(tester, find.text('跟随系统'));
    await closeAppearance();
    expect(_expectChat(tester, Brightness.dark).colors.canvas, darkCanvas);
    expect(disk.loadSync()['themeBrightnessMode'], 'system');

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    final reboot = await _openApp(
      tester,
      OxPersistenceService(filePath: filePath),
    );
    expect(
      reboot.providers.themeController.brightnessMode,
      OxBrightnessMode.system,
    );
    expect(
      reboot.providers.themeController.committedConfig?.canvasHex,
      _canvas,
    );
    expect(_expectChat(tester, Brightness.dark).colors.canvas, darkCanvas);
    await system(Brightness.light);
    expect(_expectChat(tester, Brightness.light).colors.canvas, lightCanvas);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  test('自定义深色底色给画布文字单独提供可读对比', () {
    const darkCanvas = 0xff141b2d;
    const variant = OxThemeVariant.paperInk;
    final original = OxAppearanceConfig.forVariant(variant)
        .copyWith(canvasHex: darkCanvas);
    final controller = OxThemeController(variant);
    addTearDown(controller.dispose);
    controller.applyCommittedSkin(variant: variant, config: original);

    final dark = controller.resolveTokens(platformBrightness: Brightness.dark);
    final light = controller.resolveTokens(
      platformBrightness: Brightness.light,
    );
    expect(dark.brightness, Brightness.dark);
    expect(light.brightness, Brightness.light);
    expect(controller.appearanceFor(Brightness.dark)?.canvasHex, darkCanvas);
    expect(light.colors.canvas, isNot(dark.colors.canvas));
    expect(dark.colors.inkPrimary.toARGB32(), original.inkHex);
    expect(
      OxContrastAudit.contrastRatio(dark.colors.inkPrimary, dark.colors.canvas),
      lessThan(4.5),
    );
    expect(
      OxContrastAudit.contrastRatio(
        dark.colors.contentOnCanvas,
        dark.colors.canvas,
      ),
      greaterThanOrEqualTo(4.5),
    );
    expect(
      OxContrastAudit.contrastRatio(
        dark.colors.inkPrimary,
        dark.colors.surfaceElevated,
      ),
      greaterThanOrEqualTo(4.5),
    );
    expect(controller.committedConfig, same(original));
  });
}
