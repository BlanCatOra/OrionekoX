import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/widgets/ox_switch.dart';
import 'package:orionekox/features/data_security/privacy_settings_page.dart';

void main() {
  late Directory dir;
  late String statePath;
  late OxAppProviders providers;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('privacy_');
    statePath = '${dir.path}/state.json';
    providers = OxAppProviders(
      persistence: OxPersistenceService(filePath: statePath),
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

  test('默认：遥测关闭、日志脱敏开启', () {
    expect(providers.telemetry, isFalse);
    expect(providers.redactLogs, isTrue);
  });

  test('两项写入后可回读', () async {
    final first = OxAppProviders(
      persistence: OxPersistenceService(filePath: statePath),
    );
    first.updateTelemetry(true);
    first.updateRedactLogs(false);
    await Future<void>.delayed(const Duration(milliseconds: 120));
    first.dispose();

    final second = OxAppProviders(
      persistence: OxPersistenceService(filePath: statePath),
    );
    addTearDown(second.dispose);
    second.restoreFromDisk();
    expect(second.telemetry, isTrue);
    expect(second.redactLogs, isFalse);
  });

  test('非法值回退默认', () async {
    final first = OxAppProviders(
      persistence: OxPersistenceService(filePath: statePath),
    );
    first.updateTelemetry(true);
    await Future<void>.delayed(const Duration(milliseconds: 120));
    first.dispose();

    final f = File(statePath);
    final raw = await f.readAsString();
    await f.writeAsString(
      raw.replaceAll('"telemetry":true', '"telemetry":1'),
    );

    final second = OxAppProviders(
      persistence: OxPersistenceService(filePath: statePath),
    );
    addTearDown(second.dispose);
    second.restoreFromDisk();
    expect(second.telemetry, isFalse, reason: '非 bool 不采纳');
  });

  testWidgets('显示真实开关状态', (tester) async {
    providers.updateTelemetry(true);
    await pump(tester, PrivacySettingsPage(providers: providers));
    final switches = tester.widgetList<OxSwitch>(find.byType(OxSwitch)).toList();
    expect(switches.length, 2);
    expect(switches[0].value, isTrue, reason: '遥测已开');
    expect(switches[1].value, isTrue, reason: '脱敏默认开');
    expect(find.text('已开启'), findsOneWidget);
  });

  testWidgets('切换遥测写回真实状态', (tester) async {
    await pump(tester, PrivacySettingsPage(providers: providers));
    expect(providers.telemetry, isFalse);
    await tester.tap(find.byType(OxSwitch).first);
    await tester.pump(const Duration(milliseconds: 200));
    expect(providers.telemetry, isTrue);
  });

  testWidgets('未传 providers 时保留本地演示行为', (tester) async {
    await pump(tester, const PrivacySettingsPage());
    await tester.tap(find.byType(OxSwitch).first);
    await tester.pump(const Duration(milliseconds: 200));
    final switches = tester.widgetList<OxSwitch>(find.byType(OxSwitch)).toList();
    expect(switches[0].value, isTrue);
    expect(tester.takeException(), isNull);
  });
}
