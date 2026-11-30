import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/settings/ox_wireless_pairing.dart';
import 'package:orionekox/core/widgets/ox_v4_effects.dart';
import 'package:orionekox/features/cross_platform/cross_platform_page.dart';
import 'package:orionekox/features/cross_platform/ox_v4_devices_page.dart'
    show OxV4DevicesPage;
import 'package:orionekox/features/data_security/permissions_page.dart';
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
          child: Scaffold(body: page),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 200));
  }

  Future<void> openPermissionForm(
    WidgetTester tester, {
    OxPairHandshakeVerifier? verifier,
  }) async {
    await pump(
      tester,
      PermissionsPage(providers: providers, verifier: verifier),
    );
    final tile = find.text('无线调试配对');
    await tester.ensureVisible(tile);
    await tester.tap(tile);
    await tester.pumpAndSettle();
  }

  Future<void> tapVisible(WidgetTester tester, String label) async {
    final target = find.text(label);
    await tester.ensureVisible(target);
    await tester.tap(target);
    await tester.pumpAndSettle();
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

    test('保存配对回执，重新加载时调试连接尚未建立', () {
      const r = OxWirelessPairingRecord(
        state: OxWirelessState.connected,
        host: 'h',
        port: 1,
      );
      final back = OxWirelessPairingRecord.fromJson(r.toJson());
      expect(back.state, OxWirelessState.paired);
      expect(back.hasVerifiedPairing, isTrue);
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
      expect(connected.note, contains('已建立调试连接'));
      const off = OxWirelessPairingRecord(state: OxWirelessState.off);
      expect(off.note, contains('系统未开启无线调试'));
    });

    test('旧配对和连接记录仅恢复地址，可再次保存', () {
      for (final oldState in ['paired', 'connected']) {
        final record = OxWirelessPairingRecord.fromJson({
          'state': oldState,
          'host': '2001:db8::1',
          'port': 37213,
        });
        expect(record.state, OxWirelessState.unverified);
        expect(record.target, '[2001:db8::1]:37213');
        expect(record.hasVerifiedPairing, isFalse);
        expect(
          OxWirelessPairingRecord.fromJson(record.toJson()).state,
          OxWirelessState.unverified,
        );
      }
    });

    test('损坏的配对记录不阻断状态恢复', () {
      for (final raw in [
        {'state': 2, 'host': 'adb', 'port': 36},
        {
          'state': 'paired',
          'host': 'adb',
          'port': 70000,
          'pairingVerified': true,
        },
        {
          'state': 'connected',
          'host': '/',
          'port': 34,
          'pairingVerified': true,
        },
        {
          'state': 'connected',
          'host': 'adb',
          'port': 34,
          'pairingVerified': 'true',
        },
      ]) {
        expect(
          OxWirelessPairingRecord.fromJson(raw).hasVerifiedPairing,
          isFalse,
        );
      }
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
      providers.markWirelessConnected();
      expect(providers.wirelessPairing.state, OxWirelessState.notPaired);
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
      await first.flushPersistence();
      first.dispose();

      final second = OxAppProviders(
        persistence: OxPersistenceService(filePath: statePath),
      );
      addTearDown(second.dispose);
      second.restoreFromDisk();
      expect(second.wirelessPairing.state, OxWirelessState.paired);
      expect(second.wirelessPairing.target, '192.0.2.30:5555');
    });
  });

  group('页面', () {
    testWidgets('本机配对状态与远端地址记录独立保存', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      const channel = MethodChannel('orionekox/wireless_pairing');
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'status') return {'state': 'paired'};
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      providers.markWirelessPaired('192.0.2.10', 37123);

      await openPermissionForm(tester);

      expect(find.text('重新配对'), findsOneWidget);
      expect(providers.wirelessPairing.target, '192.0.2.10:37123');
    });

    testWidgets('配对通道不可用时两处入口都显示操作指南', (tester) async {
      var attempts = 0;
      await IOOverrides.runZoned(
        () async {
          await openPermissionForm(tester);
          expect(find.byType(TextField), findsNothing);
          expect(find.textContaining('adb pair IP:端口'), findsOneWidget);
          expect(providers.wirelessPairing.hasTarget, isFalse);
          await tester.binding.handlePopRoute();
          await tester.pumpAndSettle();

          await pump(
            tester,
            OxV4DevicesPage(providers: providers, initialPairMode: true),
          );
          await tester.pumpAndSettle();
          expect(find.byType(OxOtpCapsuleInput), findsNothing);
          expect(find.textContaining('adb pair IP:端口'), findsOneWidget);
          expect(providers.wirelessPairing.hasTarget, isFalse);
        },
        socketConnect: (host, port, {sourceAddress, sourcePort = 0, timeout}) {
          attempts++;
          throw StateError('unexpected TCP connection');
        },
      );
      expect(attempts, 0);
    });

    testWidgets('开发者选项跳转失败有手动路径，跳转成功也不写配对记录', (tester) async {
      const channel = MethodChannel('orionekox/lifecycle');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      var shouldOpen = false;
      final opens = <String>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        opens.add(call.method);
        return shouldOpen;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await openPermissionForm(tester);
      await tapVisible(tester, '打开开发者选项');
      expect(find.textContaining('请在系统设置中手动进入'), findsOneWidget);
      shouldOpen = true;
      await tapVisible(tester, '打开开发者选项');
      expect(find.textContaining('请在系统设置中手动进入'), findsNothing);
      await tapVisible(tester, '关于手机');
      expect(opens, ['openDeveloperOptions', 'openDeveloperOptions', 'openDeviceInfo']);
      expect(providers.wirelessPairing.hasTarget, isFalse);
    });

    testWidgets('权限页收到配对成功回执时只保存已配对', (tester) async {
      await openPermissionForm(
        tester,
        verifier: ({required host, required port, required code}) async {
          expect(host, '192.0.2.10');
          expect(port, 37123);
          expect(code, '123456');
          return const OxPairVerifyResult(ok: true, message: '配对成功');
        },
      );
      await tester.enterText(find.byType(TextField).first, '192.0.2.10:37123');
      await tester.enterText(find.byType(TextField).last, '123456');
      await tapVisible(tester, '验证配对码');
      expect(providers.wirelessPairing.state, OxWirelessState.paired);
      expect(find.text('已配对'), findsOneWidget);
    });

    testWidgets('已取消的校验晚回不覆盖新表单', (tester) async {
      final result = Completer<OxPairVerifyResult>();
      await pump(
        tester,
        OxV4DevicesPage(
          providers: providers,
          initialPairMode: true,
          verifier: ({required host, required port, required code}) =>
              result.future,
        ),
      );
      await tester.enterText(find.byType(TextField).first, '192.0.2.10:37123');
      tester
          .state<OxOtpCapsuleInputState>(find.byType(OxOtpCapsuleInput))
          .setCode('123456');
      await tester.tap(find.text('验证'));
      await tester.pump();
      await tapVisible(tester, '‹ 返回设备');
      await tapVisible(tester, '配对设备');
      result.complete(const OxPairVerifyResult(ok: true, message: '配对成功'));
      await tester.pumpAndSettle();
      expect(providers.wirelessPairing.hasTarget, isFalse);
      expect(find.text('配对成功'), findsNothing);
    });

    testWidgets('旧连接记录可预填地址，跨端已配对列表只显示有回执的设备', (tester) async {
      File(statePath).writeAsStringSync(
        jsonEncode({
          'wirelessPairing': {
            'host': '192.0.2.10',
            'port': 37123,
            'state': 'connected',
          },
        }),
      );
      providers.restoreFromDisk();
      providers.markWirelessConnected();
      expect(providers.wirelessPairing.state, OxWirelessState.unverified);
      await pump(tester, ExternalConnectionsPage(providers: providers));
      expect(find.text('待验证'), findsOneWidget);
      await openPermissionForm(
        tester,
        verifier: ({required host, required port, required code}) async =>
            const OxPairVerifyResult(ok: false, message: '没有配对回执'),
      );
      expect(
        tester.widget<TextField>(find.byType(TextField).first).controller?.text,
        '192.0.2.10:37123',
      );
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await pump(tester, CrossPlatformPage(providers: providers));
      await tapVisible(tester, '已配对设备');
      expect(find.text('暂无已配对设备'), findsOneWidget);
      expect(find.text('192.0.2.10:37123'), findsNothing);
      providers.markWirelessPaired('192.0.2.10', 37123);
      await tester.pumpAndSettle();
      expect(find.text('已配对'), findsOneWidget);
      expect(find.text('未连接'), findsOneWidget);
      expect(find.text('断线重连'), findsNothing);
      expect(find.text('清除本地记录'), findsOneWidget);
    });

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

    testWidgets('说明本地回执及系统撤销入口', (tester) async {
      await pump(tester, ExternalConnectionsPage(providers: providers));
      expect(find.textContaining('配对回执保存在本机'), findsOneWidget);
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
