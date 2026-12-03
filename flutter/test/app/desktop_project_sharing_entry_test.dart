import 'dart:io';

import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/services/harness/harness_types.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/cross_platform/ox_v4_devices_page.dart';
import 'package:orionekox/features/settings/harness_connection_page.dart';

const _agent = OxAgentSummary(
  id: 'engineering',
  name: '工程助手',
  harness: 'codex',
  harnessEndpoint: 'http://127.0.0.1:18763',
  harnessPermissionMode: 'workspace-write',
);
final _sharingEntry = find.widgetWithText(OxListTile, '从手机连接');
final _settingsButton = find.widgetWithText(OxButton, '打开 Harness 设置');
final _settingsPage = find.byType(HarnessConnectionPage);

Future<OxAppProviders> _mountDevices(
  WidgetTester tester,
  Size size, {
  double scale = 1,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  final root = Directory.systemTemp.createTempSync('ox-device-settings-');
  addTearDown(() => root.deleteSync(recursive: true));
  final providers =
      OxAppProviders(
          persistence: OxPersistenceService(
            filePath: '${root.path}/state.json',
          ),
        )
        ..upsertAgent(_agent)
        ..setAgent(_agent.id);
  addTearDown(providers.dispose);
  await tester.pumpWidget(
    OxThemeScope(
      tokens: OxThemes.paperInkDark,
      child: MaterialApp(
        home: Scaffold(body: OxV4DevicesPage(providers: providers)),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return providers;
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  final linux = TargetPlatformVariant.only(TargetPlatform.linux);

  testWidgets('窄窗大字下从项目共享打开当前助手连接设置，返回保留面板和已保存配置', (tester) async {
    final providers = await _mountDevices(
      tester,
      const Size(480, 480),
      scale: 1.8,
    );
    final other = providers.agents.firstWhere((agent) => agent.id != _agent.id);
    await _tap(tester, _sharingEntry);

    final settingsLabel = find.text('打开 Harness 设置');
    expect(_settingsButton.hitTestable(), findsOneWidget);
    expect(tester.getSize(_settingsButton).height, greaterThanOrEqualTo(48));
    expect(
      tester.renderObject<RenderParagraph>(settingsLabel).didExceedMaxLines,
      isFalse,
    );
    final shareRoute = ModalRoute.of(tester.element(_settingsButton));
    final focus = Focus.of(
      tester.element(settingsLabel),
      createDependency: false,
    );
    for (var i = 0; i < 5 && !focus.hasPrimaryFocus; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
    }
    expect(focus.hasPrimaryFocus, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();

    expect(
      tester.widget<HarnessConnectionPage>(_settingsPage).agentId,
      _agent.id,
    );
    expect(find.text('Harness 连接').hitTestable(), findsOneWidget);
    expect(
      tester.widget<OxPageScaffold>(find.byType(OxPageScaffold)).subtitle,
      _agent.name,
    );
    final connectionSource = find.byWidgetPredicate(
      (widget) =>
          widget is OxSegmentedControl<String> &&
          widget.items.any((item) => item.value == oxDesktopHarnessEndpoint),
    );
    expect(
      tester.widget<OxSegmentedControl<String>>(connectionSource).selectedValue,
      'remote',
    );
    await _tap(tester, find.text('本机 Linux'));
    expect(
      tester.widget<OxSegmentedControl<String>>(connectionSource).selectedValue,
      oxDesktopHarnessEndpoint,
    );
    await _tap(tester, find.byType(OxTopBarBackAction));

    expect(_settingsPage, findsNothing);
    expect(_settingsButton.hitTestable(), findsOneWidget);
    expect(ModalRoute.of(tester.element(_settingsButton)), same(shareRoute));
    expect(
      OxAppProviders.sameHarnessSettings(providers.currentAgent, _agent),
      isTrue,
    );
    expect(
      OxAppProviders.sameHarnessSettings(providers.agentById(other.id)!, other),
      isTrue,
    );
    expect(tester.takeException(), isNull);
  }, variant: linux);

  testWidgets('保存本机连接后同一分享面板读取当前助手项目', (tester) async {
    final providers = await _mountDevices(tester, const Size(640, 480));
    await _tap(tester, _sharingEntry);
    final shareRoute = ModalRoute.of(tester.element(_settingsButton));
    await _tap(tester, _settingsButton);
    await _tap(tester, find.text('本机 Linux'));

    await tester.runAsync(() async {
      await tester.tap(find.widgetWithText(OxButton, '保存'));
      await providers.flushPersistence(throwOnError: true);
    });
    final projectPicker = find.byWidgetPredicate(
      (widget) => widget is DropdownButton<String> && widget.value == _agent.id,
    );
    final refresh = find.byWidgetPredicate(
      (widget) =>
          widget is OxButton &&
          widget.label == '刷新' &&
          widget.onPressed != null,
    );
    for (var i = 0; i < 100 && refresh.evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
    }
    await tester.pumpAndSettle();

    expect(_settingsButton, findsNothing);
    expect(_settingsPage, findsNothing);
    expect(projectPicker, findsOneWidget);
    expect(ModalRoute.of(tester.element(projectPicker)), same(shareRoute));
    expect(providers.currentAgent.harnessEndpoint, oxDesktopHarnessEndpoint);
    final workspace = Directory(
      '${providers.desktopHarnessHost!.dataDirectory.path}/workspace',
    );
    expect(find.text(workspace.resolveSymbolicLinksSync()), findsOneWidget);
    expect(refresh, findsOneWidget);
    expect(tester.takeException(), isNull);
  }, variant: linux);

  testWidgets('Android 设备页仍可填写主机地址并返回配对入口', (tester) async {
    final providers = await _mountDevices(
      tester,
      const Size(390, 760),
      scale: 1.5,
    );
    expect(_sharingEntry, findsNothing);
    await _tap(tester, find.text('输入地址'));

    final settings = tester.widget<HarnessConnectionPage>(_settingsPage);
    expect(settings.agentId, _agent.id);
    expect(settings.remoteEndpointDraft, isEmpty);
    expect(_settingsButton, findsNothing);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(_settingsPage, findsNothing);
    expect(find.text('设备'), findsOneWidget);
    await _tap(tester, find.text('配对设备'));
    expect(find.text('设备配对'), findsOneWidget);
    expect(
      OxAppProviders.sameHarnessSettings(providers.currentAgent, _agent),
      isTrue,
    );
    expect(tester.takeException(), isNull);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));
}
