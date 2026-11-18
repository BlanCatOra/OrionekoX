import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/settings/ox_wireless_pairing.dart';
import 'package:orionekox/features/integrations/external_connections_page.dart';

void main() {
  late Directory dir;
  late String statePath;
  late OxAppProviders providers;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('wireless_');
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

  group('模型', () {
    test('默认未配对且无目标', () {
      const r = OxWirelessPairingRecord();
      expect(r.state, OxWirelessState.notPaired);
      expect(r.hasTarget, isFalse);
      expect(r.target, '');
    });

    test('target 拼接 host:port', () {
      const r = OxWirelessPairingRecord(
        state: OxWirelessState.paired,
        host: '192.0.2.30',
        port: 5555,
      );
      expect(r.target, '192.0.2.30:5555');
    });

    test('序列化往返保留字段', () {
      const r = OxWirelessPairingRecord(
        state: OxWirelessState.connected,
        host: 'h',
        port: 1,
      );
      final back = OxWirelessPairingRecord.fromJson(r.toJson());
      expect(back.state, OxWirelessState.connected);
      expect(back.host, 'h');
      expect(back.port, 1);
    });

    test('未知状态键回退未配对', () {
      final back = OxWirelessPairingRecord.fromJson(<String, dynamic>{
        'state': '乱写',
      });
      expect(back.state, OxWirelessState.notPaired);
    });

    test('说明文案区分状态', () {
      const connected = OxWirelessPairingRecord(
        state: OxWirelessState.connected,
        host: 'h',
        port: 1,
      );
      expect(connected.note, contains('不会自动知道'));
      const off = OxWirelessPairingRecord(state: OxWirelessState.off);
      expect(off.note, contains('系统未开启无线调试'));
    });
  });

  group('providers', () {
    test('标记配对后可读', () {
      providers.markWirelessPaired('192.0.2.30', 5555);
      expect(providers.wirelessPairing.state, OxWirelessState.paired);
      expect(providers.wirelessPairing.target, '192.0.2.30:5555');
    });

    test('空主机或非法端口被忽略', () {
      providers.markWirelessPaired('  ', 5555);
      expect(providers.wirelessPairing.hasTarget, isFalse);
      providers.markWirelessPaired('h', 0);
      expect(providers.wirelessPairing.hasTarget, isFalse);
    });

    test('标记连接与清除', () {
      providers.markWirelessPaired('h', 1);
      providers.markWirelessConnected();
      expect(providers.wirelessPairing.state, OxWirelessState.connected);
      providers.clearWirelessPairing();
      expect(providers.wirelessPairing.state, OxWirelessState.notPaired);
      expect(providers.wirelessPairing.hasTarget, isFalse);
    });

    test('配对记录持久化回读', () async {
      final first = OxAppProviders(
        persistence: OxPersistenceService(filePath: statePath),
      );
      first.markWirelessPaired('192.0.2.30', 5555);
      first.markWirelessConnected();
      await Future<void>.delayed(const Duration(milliseconds: 120));
      first.dispose();

      final second = OxAppProviders(
        persistence: OxPersistenceService(filePath: statePath),
      );
      addTearDown(second.dispose);
      second.restoreFromDisk();
      expect(second.wirelessPairing.state, OxWirelessState.connected);
      expect(second.wirelessPairing.target, '192.0.2.30:5555');
    });
  });

  group('页面', () {
    testWidgets('无记录时显示尚未配对', (tester) async {
      await pump(tester, ExternalConnectionsPage(providers: providers));
      expect(find.text('尚未配对'), findsOneWidget);
      expect(find.textContaining('还没有配对记录'), findsOneWidget);
      // 演示条目不能出现。
      expect(find.textContaining('home-server.local'), findsNothing);
    });

    testWidgets('有记录时显示真实目标与状态', (tester) async {
      providers.markWirelessPaired('192.0.2.30', 5555);
      await pump(tester, ExternalConnectionsPage(providers: providers));
      expect(find.text('192.0.2.30:5555'), findsOneWidget);
      expect(find.text('已配对'), findsOneWidget);
    });

    testWidgets('说明状态来源不是系统权威', (tester) async {
      await pump(tester, ExternalConnectionsPage(providers: providers));
      expect(find.textContaining('不是系统权威状态'), findsOneWidget);
    });

    testWidgets('清除按钮移除记录', (tester) async {
      providers.markWirelessPaired('h', 1);
      await pump(tester, ExternalConnectionsPage(providers: providers));
      await tester.tap(find.text('清除配对记录'));
      await tester.pump(const Duration(milliseconds: 200));
      expect(providers.wirelessPairing.hasTarget, isFalse);
    });

    testWidgets('未传 providers 时用演示条目', (tester) async {
      await pump(tester, const ExternalConnectionsPage());
      expect(find.textContaining('home-server.local'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
