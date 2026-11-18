import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/container/ox_container_service.dart';
import 'package:orionekox/core/services/container/ox_platform_container_channel.dart';

/// 容器命令执行通道：compact 模板真正跑起来的那一环。
///
/// 对应原生 `OxContainerManager.runPersistent`：容器内常驻 shell，
/// 同步返回输出文本。超时带 `(timeout)`，会话退出带 `(session exited)`。
///
/// 这是唯一会跑用户命令的入口，只供 compact 模板这类明确配置的用途；
/// 安装与恢复路径不会调用它。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channelName = OxContainerRuntime.channelName;
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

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

  /// 让服务进入就绪态。
  Map<String, Object?> readyResponses({String commandOutput = ''}) =>
      <String, Object?>{
        'state': 'ready',
        'isRunning': false,
        'diagnostics': 'proot=ok; rootfs=ok',
        'errorText': '',
        'runCommand': commandOutput,
      };

  group('平台通道 runCommand', () {
    test('传命令与超时，返回输出', () async {
      final calls = installFake({'runCommand': 'compacted 42 messages'});
      final ch = OxPlatformContainerChannel();
      final out = await ch.runCommand('/compact', timeoutMs: 5000);
      expect(out, 'compacted 42 messages');
      expect(calls, contains('runCommand'));
    });

    test('默认超时 120 秒', () async {
      Object? captured;
      messenger.setMockMethodCallHandler(
        const MethodChannel(channelName),
        (call) async {
          if (call.method == 'runCommand') {
            captured = call.arguments;
            return 'ok';
          }
          return null;
        },
      );
      await OxPlatformContainerChannel().runCommand('/compact');
      expect(captured, isA<Map<Object?, Object?>>());
      expect((captured! as Map)['timeoutMs'], 120000);
    });

    test('返回 null 视为空串', () async {
      installFake({'runCommand': null});
      expect(await OxPlatformContainerChannel().runCommand('/x'), '');
    });

    test('超时标记原样透传，不改写', () async {
      installFake({'runCommand': 'partial output\n(timeout)'});
      final out = await OxPlatformContainerChannel().runCommand('/slow');
      expect(out, contains('(timeout)'));
    });

    test('会话退出标记原样透传', () async {
      installFake({'runCommand': 'some output\n(session exited)'});
      final out = await OxPlatformContainerChannel().runCommand('/x');
      expect(out, contains('(session exited)'));
    });

    test('无输出标记原样透传', () async {
      installFake({'runCommand': '(no output, exit=0)'});
      final out = await OxPlatformContainerChannel().runCommand('/true');
      expect(out, '(no output, exit=0)');
    });
  });

  group('服务层 runCommand 守卫', () {
    test('未就绪时返回 null 且不触达通道', () async {
      final calls = installFake({
        'state': 'none',
        'isRunning': false,
        'diagnostics': '',
      });
      final service = OxContainerService(channel: OxPlatformContainerChannel());
      await service.refresh();
      calls.clear();
      expect(await service.runCommand('/compact'), isNull);
      expect(calls, isEmpty);
    });

    test('安装中返回 null 且不触达通道', () async {
      final calls = installFake({
        'state': 'installing',
        'isRunning': false,
        'diagnostics': '',
      });
      final service = OxContainerService(channel: OxPlatformContainerChannel());
      await service.refresh();
      calls.clear();
      expect(await service.runCommand('/compact'), isNull);
      expect(calls, isEmpty);
    });

    test('错误态返回 null 且不触达通道', () async {
      final calls = installFake({
        'state': 'error',
        'isRunning': false,
        'diagnostics': '',
        'errorText': 'rootfs 损坏',
      });
      final service = OxContainerService(channel: OxPlatformContainerChannel());
      await service.refresh();
      calls.clear();
      expect(await service.runCommand('/compact'), isNull);
      expect(calls, isEmpty);
    });

    test('就绪时执行并返回输出', () async {
      installFake(readyResponses(commandOutput: 'done'));
      final service = OxContainerService(channel: OxPlatformContainerChannel());
      await service.refresh();
      expect(await service.runCommand('/compact'), 'done');
    });

    test('通道抛异常时返回 null 并记下原因', () async {
      messenger.setMockMethodCallHandler(
        const MethodChannel(channelName),
        (call) async {
          if (call.method == 'state') return 'ready';
          if (call.method == 'isRunning') return false;
          if (call.method == 'diagnostics') return '';
          if (call.method == 'runCommand') throw Exception('进程启动失败');
          return null;
        },
      );
      final service = OxContainerService(channel: OxPlatformContainerChannel());
      await service.refresh();
      expect(await service.runCommand('/compact'), isNull);
      expect(service.error, contains('命令执行失败'));
    });
  });

  group('降级通道不执行命令', () {
    test('降级通道不具备命令执行能力', () {
      const ch = OxUnavailableContainerChannel();
      // 降级通道不实现 OxContainerCommandRunner，服务层因此返回 null。
      expect(ch, isNot(isA<OxContainerCommandRunner>()));
    });

    test('降级通道的服务层 runCommand 返回 null', () async {
      final service = OxContainerService();
      await service.refresh();
      expect(await service.runCommand('/compact'), isNull);
    });
  });

  group('安装与恢复路径不跑命令', () {
    test('安装全程不调用 runCommand', () async {
      final calls = installFake({
        'state': 'ready',
        'isRunning': false,
        'diagnostics': '',
        'errorText': '',
        'install': true,
        'runCommand': 'should not run',
      });
      final service = OxContainerService(channel: OxPlatformContainerChannel());
      await service.refresh();
      calls.clear();
      await service.install();
      expect(calls, isNot(contains('runCommand')));
    });

    test('refresh 不调用 runCommand', () async {
      final calls = installFake(readyResponses());
      final service = OxContainerService(channel: OxPlatformContainerChannel());
      calls.clear();
      await service.refresh();
      expect(calls, isNot(contains('runCommand')));
    });

    test('start / stop 不调用 runCommand', () async {
      final calls = installFake({
        ...readyResponses(),
        'start': true,
        'stop': true,
      });
      final service = OxContainerService(channel: OxPlatformContainerChannel());
      await service.refresh();
      calls.clear();
      await service.start();
      await service.stop();
      expect(calls, isNot(contains('runCommand')));
    });
  });
}
