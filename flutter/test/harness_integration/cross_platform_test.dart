import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/settings/ox_device_discovery.dart';
import 'package:orionekox/features/cross_platform/cross_platform_page.dart';

/// 注册一个明确返回 false 的发现通道，避免依赖 MissingPluginException。
void _registerUnsupportedDiscovery() {
  const channel = MethodChannel('test/missing_discovery');
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(channel, (call) async {
    if (call.method == 'isSupported') return false;
    if (call.method == 'discover') return <Object?>[];
    return null;
  });
}

void main() {
  late Directory dir;
  late OxAppProviders providers;

  setUp(() async {
    _registerUnsupportedDiscovery();
    dir = await Directory.systemTemp.createTemp('crossplat_');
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

  group('发现模型', () {
    test('合法映射可还原', () {
      final h = OxDiscoveredHost.fromMap(<String, Object?>{
        'name': 'Orion-Workstation',
        'host': '192.0.2.30',
        'port': 8080,
      });
      expect(h, isNotNull);
      expect(h!.endpoint, '192.0.2.30:8080');
    });

    test('非法映射返回 null', () {
      expect(OxDiscoveredHost.fromMap(null), isNull);
      expect(OxDiscoveredHost.fromMap(<String, Object?>{'host': ''}), isNull);
      expect(
        OxDiscoveredHost.fromMap(<String, Object?>{
          'name': 'x',
          'host': 'h',
          'port': 0,
        }),
        isNull,
      );
    });
  });

  group('发现服务', () {
    test('通道缺失时 isSupported 为 false', () async {
      final service = OxDeviceDiscoveryService(
        channel: const MethodChannel('test/missing_discovery'),
      );
      expect(await service.isSupported(), isFalse);
    });

    testWidgets('取消只撤销对应轮次，稍后到达的旧结果不会改写新扫描', (tester) async {
      const channel = MethodChannel('test/discovery_cancel');
      final pending = <int, Completer<List<Object?>>>{};
      final cancelled = <int>[];
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'isSupported') return true;
        final id = (call.arguments as Map)['scanId'] as int;
        if (call.method == 'cancel') {
          cancelled.add(id);
          return null;
        }
        final reply = Completer<List<Object?>>();
        pending[id] = reply;
        return reply.future;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final service = OxDeviceDiscoveryService(channel: channel);
      final oldPage = OxDeviceDiscoveryScan();
      final newPage = OxDeviceDiscoveryScan();
      addTearDown(newPage.dispose);
      final oldScan = oldPage.start(service);
      await tester.pump();
      final oldId = pending.keys.single;
      final newScan = newPage.start(service);
      await tester.pump();
      final newId = pending.keys.last;
      expect(newId, isNot(oldId));
      oldPage.dispose();
      await tester.pump();
      expect(cancelled, [oldId]);
      pending[oldId]!.complete([
        {'name': '旧结果', 'host': '192.0.2.1', 'port': 80},
      ]);
      await oldScan;
      expect(newPage.scanning, isTrue);
      pending[newId]!.complete([
        {'name': '新结果', 'host': '192.0.2.2', 'port': 81},
      ]);
      await newScan;
      expect(newPage.hosts!.single.endpoint, '192.0.2.2:81');
    }, skip: !Platform.isLinux);

    test('通道缺失时 discover 返回空列表', () async {
      final service = OxDeviceDiscoveryService(
        channel: const MethodChannel('test/missing_discovery'),
      );
      expect(await service.discover(), isEmpty);
    });
  });

  group('页面', () {
    testWidgets('未传依赖时用演示数据', (tester) async {
      await pump(tester, const CrossPlatformPage());
      expect(find.textContaining('Orion-Workstation'), findsWidgets);
      expect(tester.takeException(), isNull);
    });

    testWidgets('传 providers 后配对设备来自真实记录', (tester) async {
      providers.markWirelessPaired('192.0.2.30', 5555);
      await pump(
        tester,
        CrossPlatformPage(
          providers: providers,
          discovery: OxDeviceDiscoveryService(
            channel: const MethodChannel('test/missing_discovery'),
          ),
        ),
      );
      await tester.tap(find.textContaining('已配对设备'));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.textContaining('192.0.2.30:5555'), findsWidgets);
    });

    testWidgets('无配对记录时配对页为空', (tester) async {
      await pump(
        tester,
        CrossPlatformPage(
          providers: providers,
          discovery: OxDeviceDiscoveryService(
            channel: const MethodChannel('test/missing_discovery'),
          ),
        ),
      );
      await tester.tap(find.textContaining('已配对设备'));
      await tester.pump(const Duration(milliseconds: 200));
      // 演示设备不能出现。
      expect(find.textContaining('Office-Desktop'), findsNothing);
    });

    testWidgets('扫描期间系统减弱动效后仍显示阶段，发现结果到达后结束等待', (tester) async {
      const channel = MethodChannel('test/pending_discovery');
      final result = Completer<List<Object?>>();
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'isSupported') return true;
        if (call.method == 'discover') return result.future;
        return null;
      });
      final dispatcher = tester.platformDispatcher;
      addTearDown(dispatcher.clearAccessibilityFeaturesTestValue);
      await pump(
        tester,
        CrossPlatformPage(
          providers: providers,
          discovery: OxDeviceDiscoveryService(channel: channel),
        ),
      );
      await tester.tap(find.text('重新扫描'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('正在扫描局域网服务'), findsOneWidget);
      expect(tester.binding.hasScheduledFrame, isTrue);

      dispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('正在查找同一网络中的 Ox Host'), findsOneWidget);
      expect(tester.binding.hasScheduledFrame, isFalse);

      result.complete([
        {'name': '工作站', 'host': '192.0.2.1', 'port': 8080},
      ]);
      await tester.pumpAndSettle();
      expect(find.text('正在扫描局域网服务'), findsNothing);
      expect(find.text('发现 1 台主机。'), findsOneWidget);
      expect(find.text('重新扫描'), findsOneWidget);
    });

    testWidgets('扫描不支持时如实说明', (tester) async {
      await pump(
        tester,
        CrossPlatformPage(
          providers: providers,
          discovery: OxDeviceDiscoveryService(
            channel: const MethodChannel('test/missing_discovery'),
          ),
        ),
      );
      await tester.tap(find.text('重新扫描'));
      // isSupported 走通道，需要多轮 pump 让 Future 完成。
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(find.textContaining('不支持设备发现'), findsOneWidget);
      // 演示主机不能出现。
      expect(find.textContaining('MacBook-Pro-M4'), findsNothing);
    });
  });
}
