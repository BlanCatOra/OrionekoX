import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/app/ox_router.dart';
import 'package:orionekox/app/ox_shell.dart';
import 'package:orionekox/core/design_tokens/ox_sun_schedule.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/appearance/appearance_center_page.dart';

const _locationChannel = MethodChannel('orionekox/location');
final _page = find.byType(AppearanceCenterPage);
final _modes = find.byType(OxSegmentedControl<OxBrightnessMode>);

class _Profile {
  _Profile()
    : directory = Directory.systemTemp.createTempSync('ox-sun-location-') {
    addTearDown(() => directory.deleteSync(recursive: true));
  }

  final Directory directory;

  OxPersistenceService get disk =>
      OxPersistenceService(filePath: '${directory.path}/state.json');

  OxAppProviders restore() {
    final app = OxAppProviders(persistence: disk)..restoreFromDisk();
    addTearDown(app.dispose);
    return app;
  }

  void expectSetting(
    OxAppProviders app, {
    required OxBrightnessMode mode,
    required String label,
    required double latitude,
    required double longitude,
  }) {
    final controller = app.themeController;
    expect(controller.brightnessMode, mode);
    expect(controller.sunLocationLabel, label);
    expect(controller.sunLatitude, latitude);
    expect(controller.sunLongitude, longitude);
    final saved = disk.loadSync();
    expect(saved?['themeBrightnessMode'], mode.name);
    expect(saved?['sunLocationLabel'], label);
    expect(saved?['sunLatitude'], latitude);
    expect(saved?['sunLongitude'], longitude);
  }
}

class _LocationRequests {
  _LocationRequests(WidgetTester tester) {
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_locationChannel, (call) {
      expect(call.method, 'getLastKnownLocation');
      final result = Completer<Map<String, Object>?>();
      requests.add(result);
      return result.future;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(_locationChannel, null),
    );
  }

  final requests = <Completer<Map<String, Object>?>>[];
}

void _setViewport(WidgetTester tester, {bool narrow = false}) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = narrow
      ? const Size(320, 760)
      : const Size(760, 930);
  if (narrow) tester.platformDispatcher.textScaleFactorTestValue = 1.8;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
}

Future<void> _open(WidgetTester tester, OxAppProviders providers) async {
  final router = OxRouter()
    ..switchTab(OxMainTab.settings)
    ..pushSubRoute(OxSubRouteId.appearanceCenter);
  addTearDown(router.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: OxShell(router: router, providers: providers),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _close(WidgetTester tester) async {
  expect(tester.takeException(), isNull);
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pumpAndSettle();
}

Finder _button(String label) => find.widgetWithText(OxButton, label);
Finder _mode(String label) =>
    find.descendant(of: _modes, matching: find.text(label));
Finder _city(String label) => find.byWidgetPredicate(
  (widget) => widget is Semantics && widget.properties.label == label,
);

Future<void> _reveal(
  WidgetTester tester,
  Finder target, {
  double step = 220,
}) async {
  final scrollable = find.descendant(
    of: _page,
    matching: find.byType(Scrollable),
  );
  await tester.scrollUntilVisible(target, step, scrollable: scrollable.first);
  await tester.pumpAndSettle();
  expect(target.hitTestable(), findsOneWidget);
}

Future<void> _tap(
  WidgetTester tester,
  Finder target, {
  double step = 220,
}) async {
  await _reveal(tester, target, step: step);
  await tester.tap(target.hitTestable());
  await tester.pumpAndSettle();
}

void _expectCity(WidgetTester tester, String name) {
  expect(tester.widget<Semantics>(_city(name)).properties.selected, isTrue);
  expect(find.textContaining(RegExp(r'^日出 \d{2}:\d{2}$')), findsOneWidget);
  expect(find.textContaining(RegExp(r'^日落 \d{2}:\d{2}$')), findsOneWidget);
}

void main() {
  testWidgets('窄窗大字手选城市后，先发定位迟到也保留手选及冷开结果', (tester) async {
    _setViewport(tester, narrow: true);
    final profile = _Profile();
    final channel = _LocationRequests(tester);
    final app = profile.restore();
    await _open(tester, app);
    await _tap(tester, _mode('日出日落'));
    final locate = _button('获取定位');
    await _reveal(tester, locate);
    expect(tester.getSize(locate).height, greaterThanOrEqualTo(44));
    await tester.tap(locate);
    await tester.tap(locate);
    await tester.pumpAndSettle();
    expect(channel.requests, hasLength(1));
    expect(find.text('正在定位…'), findsOneWidget);

    final cancel = _button('取消定位');
    await _reveal(tester, cancel);
    expect(tester.getSize(cancel).height, greaterThanOrEqualTo(44));
    final shanghai = _city('上海');
    await _reveal(tester, shanghai);
    expect(tester.getSize(shanghai).height, greaterThanOrEqualTo(44));
    await _tap(tester, shanghai);
    _expectCity(tester, '上海');
    expect(find.text('正在定位…'), findsNothing);
    expect(cancel, findsNothing);

    void expectShanghai(OxAppProviders providers) => profile.expectSetting(
      providers,
      mode: OxBrightnessMode.sunSchedule,
      label: '上海',
      latitude: 31.2304,
      longitude: 121.4737,
    );
    expectShanghai(app);
    channel.requests.single.complete({'latitude': 2.5, 'longitude': 130.5});
    await tester.pumpAndSettle();
    expectShanghai(app);
    _expectCity(tester, '上海');
    expect(find.textContaining('当前位置'), findsNothing);
    await _close(tester);

    final cold = profile.restore();
    await _open(tester, cold);
    await _reveal(tester, shanghai);
    _expectCity(tester, '上海');
    expectShanghai(cold);
    expect(channel.requests, hasLength(1));
    await _close(tester);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('取消后可再次定位，当前失败可重试并保存新结果', (tester) async {
    _setViewport(tester);
    final profile = _Profile();
    final channel = _LocationRequests(tester);
    final app = profile.restore();
    await _open(tester, app);
    await _tap(tester, _mode('日出日落'));
    await _tap(tester, _city('成都'));
    await _tap(tester, _button('获取定位'), step: -220);
    await _tap(tester, _button('取消定位'));
    expect(find.text('正在定位…'), findsNothing);
    _expectCity(tester, '成都');

    await _tap(tester, _button('获取定位'));
    expect(channel.requests, hasLength(2));
    channel.requests[0].complete({'latitude': 15.0, 'longitude': 120.0});
    await tester.pumpAndSettle();
    expect(find.text('正在定位…'), findsOneWidget);
    _expectCity(tester, '成都');
    expect(profile.disk.loadSync()?['sunLocationLabel'], '成都');

    channel.requests[1].complete(null);
    await tester.pumpAndSettle();
    expect(find.text('暂时无法获取定位。'), findsOneWidget);
    expect(find.text('正在定位…'), findsNothing);
    _expectCity(tester, '成都');
    await _tap(tester, _button('重试定位'));
    expect(channel.requests, hasLength(3));
    expect(find.text('暂时无法获取定位。'), findsNothing);
    channel.requests[2].complete({'latitude': 24.2, 'longitude': 114.8});
    await tester.pumpAndSettle();
    const label = '当前位置 (24.2°, 114.8°)';
    expect(find.text(label), findsOneWidget);
    expect(_button('获取定位').hitTestable(), findsOneWidget);
    profile.expectSetting(
      app,
      mode: OxBrightnessMode.sunSchedule,
      label: label,
      latitude: 24.2,
      longitude: 114.8,
    );
    await _close(tester);
    expect(profile.restore().themeController.sunLocationLabel, label);
  });

  testWidgets('切离后再返回日出日落时旧定位失效，冷开恢复已选深色与原城市', (tester) async {
    _setViewport(tester);
    final profile = _Profile();
    final channel = _LocationRequests(tester);
    final app = profile.restore();
    await _open(tester, app);
    await _tap(tester, _mode('日出日落'));
    await _tap(tester, _city('深圳'));
    await _tap(tester, _button('获取定位'), step: -220);
    await _tap(tester, _mode('浅色'), step: -220);
    expect(_button('取消定位'), findsNothing);
    expect(profile.disk.loadSync()?['themeBrightnessMode'], 'light');

    await _tap(tester, _mode('日出日落'));
    expect(_button('获取定位'), findsOneWidget);
    _expectCity(tester, '深圳');
    channel.requests.single.complete({'latitude': 26.0, 'longitude': 132.0});
    await tester.pumpAndSettle();
    _expectCity(tester, '深圳');
    expect(find.textContaining('当前位置'), findsNothing);
    await _tap(tester, _mode('深色'), step: -220);
    profile.expectSetting(
      app,
      mode: OxBrightnessMode.dark,
      label: '深圳',
      latitude: 22.5431,
      longitude: 114.0579,
    );
    await _close(tester);

    final cold = profile.restore();
    await _open(tester, cold);
    expect(
      tester.widget<OxSegmentedControl<OxBrightnessMode>>(_modes).selectedValue,
      OxBrightnessMode.dark,
    );
    expect(_button('获取定位'), findsNothing);
    await _tap(tester, _mode('日出日落'));
    _expectCity(tester, '深圳');
    expect(channel.requests, hasLength(1));
    await _close(tester);
  });
}
