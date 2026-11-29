import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/device_usage/ox_device_usage_platform.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel(OxDeviceUsagePlatform.channelName);
  const platform = OxDeviceUsagePlatform(channel: channel);
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('缺少平台实现时报告当前平台不可用', () async {
    expect(await platform.status(), OxDeviceUsageStatus.unsupported);
    expect(await platform.openSettings(), isFalse);
    expect((await platform.listApps()).status, OxDeviceUsageStatus.unsupported);
    expect(
      (await platform.queryToday([])).status,
      OxDeviceUsageStatus.unsupported,
    );
  });

  test('打开设置后重新读取系统授权状态', () async {
    var granted = false;
    messenger.setMockMethodCallHandler(channel, (call) async {
      return switch (call.method) {
        'status' => {'status': granted ? 'available' : 'permissionRequired'},
        'openSettings' => true,
        _ => throw MissingPluginException(),
      };
    });
    expect(await platform.status(), OxDeviceUsageStatus.permissionRequired);
    expect(await platform.openSettings(), isTrue);
    expect(await platform.status(), OxDeviceUsageStatus.permissionRequired);
    granted = true;
    expect(await platform.status(), OxDeviceUsageStatus.available);
  });

  test('应用选择保留启动器名称及唯一包名', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'listApps');
      return {
        'status': 'available',
        'apps': [
          {'packageName': 'test.reader', 'label': '阅读器'},
          {'packageName': 'test.reader', 'label': '阅读器快捷入口'},
          {'packageName': 'test.notes', 'label': '笔记'},
        ],
      };
    });
    final apps = await platform.listApps();
    expect(apps.status, OxDeviceUsageStatus.available);
    expect(apps.apps.map((app) => app.packageName), [
      'test.reader',
      'test.notes',
    ]);
    expect(apps.apps.map((app) => app.label), ['阅读器', '笔记']);
  });

  test('当天统计只包含本次选中的包和窗口内正时长', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'queryToday');
      expect(call.arguments, {
        'packageNames': ['test.reader', 'test.notes'],
      });
      return {
        'status': 'available',
        'windowStartMs': 1000,
        'windowEndMs': 2000,
        'foregroundMsByPackage': {
          'test.reader': 500,
          'test.notes': 0,
          'test.other': 100,
        },
      };
    });
    final today = await platform.queryToday([
      'test.reader',
      'test.notes',
      'test.reader',
    ]);
    expect(today.status, OxDeviceUsageStatus.available);
    expect(today.windowStart?.millisecondsSinceEpoch, 1000);
    expect(today.windowEnd?.millisecondsSinceEpoch, 2000);
    expect(today.foregroundByPackage, {
      'test.reader': const Duration(milliseconds: 500),
    });
  });

  test('可用无记录、授权撤销、用户锁定和查询失败各有状态', () async {
    for (final (state, expected) in [
      ('available', OxDeviceUsageStatus.available),
      ('permissionRequired', OxDeviceUsageStatus.permissionRequired),
      ('userLocked', OxDeviceUsageStatus.userLocked),
      ('unavailable', OxDeviceUsageStatus.unavailable),
    ]) {
      messenger.setMockMethodCallHandler(
        channel,
        (_) async => {
          'status': state,
          'windowStartMs': 1000,
          'windowEndMs': 2000,
          'foregroundMsByPackage': state == 'available'
              ? <String, int>{}
              : {'test.reader': 500},
        },
      );
      final today = await platform.queryToday(['test.reader']);
      expect(today.status, expected);
      expect(today.foregroundByPackage, isEmpty);
      expect(today.windowStart != null, state == 'available');
    }
  });

  test('拒绝超限或无效应用选择', () async {
    messenger.setMockMethodCallHandler(channel, (_) async {
      fail('无效选择已触达平台');
    });
    await expectLater(
      platform.queryToday(
        List.generate(
          OxDeviceUsagePlatform.maxSelectedApps + 1,
          (index) => 'test.app$index',
        ),
      ),
      throwsArgumentError,
    );
    await expectLater(
      platform.queryToday(['test/reader']),
      throwsArgumentError,
    );
  });
}
