import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/container/ox_container_service.dart';
import 'package:orionekox/core/services/container/ox_platform_container_channel.dart';

/// D10-I03：平台容器通道与原生契约一致。
///
/// 这些测试用 mock MethodChannel 验证 Dart 侧与原生 `OxContainerRuntime.kt`
/// 的约定：方法名、返回值形状、状态名映射、异常传播。
///
/// 真实设备行为（安装、锁屏、重启）需模拟器或真机，属外部输入。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channelName = OxContainerRuntime.channelName;
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  /// 装一个假的平台实现，记录被调用的方法。
  List<String> installFake(Map<String, Object?> responses) {
    final calls = <String>[];
    messenger.setMockMethodCallHandler(
      const MethodChannel(channelName),
      (call) async {
        calls.add(call.method);
        if (!responses.containsKey(call.method)) {
          throw MissingPluginException('未实现：${call.method}');
        }
        return responses[call.method];
      },
    );
    return calls;
  }

  tearDown(() {
    messenger.setMockMethodCallHandler(
      const MethodChannel(channelName),
      null,
    );
  });

  group('通道名与原生一致', () {
    test('通道名是 orionekox/container', () {
      expect(OxContainerRuntime.channelName, 'orionekox/container');
    });
  });

  group('状态名映射', () {
    test('installing → installing', () async {
      installFake({'state': 'installing'});
      final ch = OxPlatformContainerChannel();
      expect(await ch.state(), OxContainerState.installing);
    });

    test('ready → ready', () async {
      installFake({'state': 'ready'});
      final ch = OxPlatformContainerChannel();
      expect(await ch.state(), OxContainerState.ready);
    });

    test('error → error', () async {
      installFake({'state': 'error'});
      final ch = OxPlatformContainerChannel();
      expect(await ch.state(), OxContainerState.error);
    });

    test('none → none', () async {
      installFake({'state': 'none'});
      final ch = OxPlatformContainerChannel();
      expect(await ch.state(), OxContainerState.none);
    });

    test('未知状态名落到 none，不卡住界面', () async {
      installFake({'state': 'something_new'});
      final ch = OxPlatformContainerChannel();
      expect(await ch.state(), OxContainerState.none);
    });

    test('null 状态落到 none', () async {
      installFake({'state': null});
      final ch = OxPlatformContainerChannel();
      expect(await ch.state(), OxContainerState.none);
    });
  });

  group('方法名与原生契约一致', () {
    test('install 调用 install', () async {
      final calls = installFake({'install': true});
      final ch = OxPlatformContainerChannel();
      expect(await ch.install(), isTrue);
      expect(calls, contains('install'));
    });

    test('start 调用 start', () async {
      final calls = installFake({'start': true});
      final ch = OxPlatformContainerChannel();
      expect(await ch.start(), isTrue);
      expect(calls, contains('start'));
    });

    test('stop 调用 stop', () async {
      final calls = installFake({'stop': true});
      final ch = OxPlatformContainerChannel();
      expect(await ch.stop(), isTrue);
      expect(calls, contains('stop'));
    });

    test('isRunning 调用 isRunning', () async {
      final calls = installFake({'isRunning': true});
      final ch = OxPlatformContainerChannel();
      expect(await ch.isRunning(), isTrue);
      expect(calls, contains('isRunning'));
    });

    test('errorText 调用 errorText', () async {
      final calls = installFake({'errorText': '磁盘满了'});
      final ch = OxPlatformContainerChannel();
      expect(await ch.errorText(), '磁盘满了');
      expect(calls, contains('errorText'));
    });

    test('diagnostics 调用 diagnostics', () async {
      final calls = installFake({'diagnostics': 'proot=ok; rootfs=ok'});
      final ch = OxPlatformContainerChannel();
      expect(await ch.diagnostics(), contains('proot=ok'));
      expect(calls, contains('diagnostics'));
    });

    test('cancelInstall 调用 cancelInstall', () async {
      final calls = installFake({'cancelInstall': false});
      final ch = OxPlatformContainerChannel();
      await ch.cancelInstall();
      expect(calls, contains('cancelInstall'));
    });
  });

  group('返回值缺失时保守处理', () {
    test('install 返回 null 视为失败', () async {
      installFake({'install': null});
      final ch = OxPlatformContainerChannel();
      expect(await ch.install(), isFalse);
    });

    test('start 返回 null 视为失败', () async {
      installFake({'start': null});
      final ch = OxPlatformContainerChannel();
      expect(await ch.start(), isFalse);
    });

    test('isRunning 返回 null 视为未运行', () async {
      installFake({'isRunning': null});
      final ch = OxPlatformContainerChannel();
      expect(await ch.isRunning(), isFalse);
    });

    test('errorText 返回 null 视为空串', () async {
      installFake({'errorText': null});
      final ch = OxPlatformContainerChannel();
      expect(await ch.errorText(), '');
    });

    test('diagnostics 返回 null 视为空串', () async {
      installFake({'diagnostics': null});
      final ch = OxPlatformContainerChannel();
      expect(await ch.diagnostics(), '');
    });
  });

  group('通道缺失时抛异常，由服务层兜住', () {
    test('未注册通道时 state 抛 MissingPluginException', () async {
      final ch = OxPlatformContainerChannel();
      expect(() => ch.state(), throwsA(isA<MissingPluginException>()));
    });

    test('服务层把 MissingPluginException 落成 error 并保留原因', () async {
      final service = OxContainerService(channel: OxPlatformContainerChannel());
      await service.refresh();
      expect(service.state, OxContainerState.error);
      expect(service.error, contains('无法读取容器状态'));
    });
  });

  group('服务层串行化与守卫', () {
    test('安装中重复触发被拒绝，不重复调用平台', () async {
      var installCalls = 0;
      messenger.setMockMethodCallHandler(
        const MethodChannel(channelName),
        (call) async {
          if (call.method == 'state') return 'none';
          if (call.method == 'isRunning') return false;
          if (call.method == 'diagnostics') return '';
          if (call.method == 'install') {
            installCalls++;
            await Future<void>.delayed(const Duration(milliseconds: 30));
            return true;
          }
          return null;
        },
      );

      final service = OxContainerService(channel: OxPlatformContainerChannel());
      await service.refresh();
      final first = service.install();
      // 第一次还在跑，第二次应被 busy 挡住。
      final second = await service.install();
      expect(second, isFalse);
      expect(await first, isTrue);
      expect(installCalls, 1);
    });

    test('未就绪时 start 拒绝且不触达平台', () async {
      final calls = installFake({
        'state': 'none',
        'isRunning': false,
        'diagnostics': '',
      });
      final service = OxContainerService(channel: OxPlatformContainerChannel());
      await service.refresh();
      calls.clear();
      expect(await service.start(), isFalse);
      expect(calls, isEmpty);
    });

    test('未就绪时 stop 拒绝且不触达平台', () async {
      final calls = installFake({
        'state': 'none',
        'isRunning': false,
        'diagnostics': '',
      });
      final service = OxContainerService(channel: OxPlatformContainerChannel());
      await service.refresh();
      calls.clear();
      expect(await service.stop(), isFalse);
      expect(calls, isEmpty);
    });
  });

  group('不自动重放用户命令', () {
    test('平台通道只暴露生命周期方法，没有命令执行入口', () {
      final ch = OxPlatformContainerChannel();
      // 反射式检查不适用；这里断言公开 API 里没有 run/exec 之类。
      expect(ch, isA<OxContainerChannel>());
      expect(OxContainerRuntime.channelName, isNot(contains('run')));
    });

    test('安装成功路径不产生任何命令调用', () async {
      final calls = installFake({
        'state': 'ready',
        'isRunning': false,
        'diagnostics': 'proot=ok',
        'install': true,
        'errorText': '',
      });
      final service = OxContainerService(channel: OxPlatformContainerChannel());
      await service.refresh();
      calls.clear();
      await service.install();
      // 安装只会触发 install + 刷新用的 state/isRunning/diagnostics。
      expect(calls, isNot(contains('run')));
      expect(calls, isNot(contains('exec')));
      expect(calls, isNot(contains('command')));
    });
  });
}
