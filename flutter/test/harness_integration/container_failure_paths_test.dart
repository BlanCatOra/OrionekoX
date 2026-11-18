import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/container/ox_container_service.dart';

/// 覆盖未安装、安装取消、文件损坏、离线与重启恢复路径。
///
/// 「损坏」= 通道报告 error 且带原因，重试可恢复。
/// 「离线」= 通道调用抛异常（MissingPluginException / SocketException 等），
/// 服务必须落到 error 而不是让调用方崩溃。
/// 「重启恢复」= 服务不持久化状态，重启后从通道重新查询真实状态。
class _ThrowingChannel implements OxContainerChannel {
  _ThrowingChannel({this.throwOn = const {}});

  /// 哪些方法抛异常。
  final Set<String> throwOn;
  int stateCalls = 0;

  @override
  Future<OxContainerState> state() async {
    stateCalls++;
    if (throwOn.contains('state')) throw Exception('通道离线');
    return OxContainerState.none;
  }

  @override
  Future<String> errorText() async {
    if (throwOn.contains('errorText')) throw Exception('通道离线');
    return '';
  }

  @override
  Future<bool> install() async {
    if (throwOn.contains('install')) throw Exception('安装通道不可用');
    return false;
  }

  @override
  Future<void> cancelInstall() async {
    if (throwOn.contains('cancelInstall')) throw Exception('取消失败');
  }

  @override
  Future<bool> start() async {
    if (throwOn.contains('start')) throw Exception('启动通道不可用');
    return false;
  }

  @override
  Future<bool> stop() async {
    if (throwOn.contains('stop')) throw Exception('停止通道不可用');
    return false;
  }

  @override
  Future<bool> isRunning() async {
    if (throwOn.contains('isRunning')) throw Exception('通道离线');
    return false;
  }

  @override
  Future<String> diagnostics() async {
    if (throwOn.contains('diagnostics')) throw Exception('通道离线');
    return '';
  }
}

/// 可切换状态的通道，用于模拟重启后状态变化与损坏恢复。
class _SwitchableChannel implements OxContainerChannel {
  _SwitchableChannel(this._state);

  OxContainerState _state;
  bool running = false;
  String error = '';
  int installCalls = 0;

  void setState(OxContainerState s, {String? err}) {
    _state = s;
    if (err != null) error = err;
  }

  @override
  Future<OxContainerState> state() async => _state;

  @override
  Future<String> errorText() async => error;

  @override
  Future<bool> install() async {
    installCalls++;
    _state = OxContainerState.ready;
    error = '';
    return true;
  }

  @override
  Future<void> cancelInstall() async => _state = OxContainerState.none;

  @override
  Future<bool> start() async {
    if (_state != OxContainerState.ready) return false;
    running = true;
    return true;
  }

  @override
  Future<bool> stop() async {
    if (_state != OxContainerState.ready) return false;
    running = false;
    return true;
  }

  @override
  Future<bool> isRunning() async => running;

  @override
  Future<String> diagnostics() async => '磁盘占用 1.8 GB';
}

void main() {
  group('离线：通道抛异常不崩溃', () {
    test('state 抛异常时 refresh 落到 error 并保留原因', () async {
      final service = OxContainerService(
        channel: _ThrowingChannel(throwOn: {'state'}),
      );
      await service.refresh();
      expect(service.state, OxContainerState.error);
      expect(service.error, contains('无法读取容器状态'));
      expect(service.isRunning, isFalse);
    });

    test('isRunning 抛异常同样落到 error', () async {
      final service = OxContainerService(
        channel: _ThrowingChannel(throwOn: {'isRunning'}),
      );
      await service.refresh();
      expect(service.state, OxContainerState.error);
    });

    test('diagnostics 抛异常同样落到 error', () async {
      final service = OxContainerService(
        channel: _ThrowingChannel(throwOn: {'diagnostics'}),
      );
      await service.refresh();
      expect(service.state, OxContainerState.error);
    });

    test('install 抛异常返回 false 且进入 error', () async {
      final service = OxContainerService(
        channel: _ThrowingChannel(throwOn: {'install'}),
      );
      final ok = await service.install();
      expect(ok, isFalse);
      expect(service.state, OxContainerState.error);
      expect(service.error, contains('安装失败'));
    });

    test('start 抛异常返回 false 且进入 error', () async {
      final service = OxContainerService(channel: _ReadyThrowingChannel());
      await service.refresh();
      expect(service.state, OxContainerState.ready);
      expect(await service.start(), isFalse);
      expect(service.state, OxContainerState.error);
      expect(service.error, contains('启动失败'));
    });

    test('stop 抛异常返回 false 且进入 error', () async {
      final s = OxContainerService(channel: _ReadyThrowingChannel());
      await s.refresh();
      expect(await s.stop(), isFalse);
      expect(s.state, OxContainerState.error);
      expect(s.error, contains('停止失败'));
    });

    test('cancelInstall 抛异常进入 error', () async {
      final channel = _InstallingThrowingChannel();
      final service = OxContainerService(channel: channel);
      await service.refresh();
      expect(service.state, OxContainerState.installing);
      await service.cancelInstall();
      expect(service.state, OxContainerState.error);
      expect(service.error, contains('取消安装失败'));
    });

    test('离线后再次 refresh 可恢复到真实状态', () async {
      final channel = _SwitchableChannel(OxContainerState.ready);
      final flaky = _FlakyChannel(channel);
      final service = OxContainerService(channel: flaky);
      await service.refresh();
      expect(service.state, OxContainerState.error);

      flaky.offline = false;
      await service.refresh();
      expect(service.state, OxContainerState.ready);
      expect(service.error, isEmpty);
    });
  });

  group('损坏：错误状态带原因且可重试', () {
    test('error 状态读取通道原因', () async {
      final channel = _SwitchableChannel(
        OxContainerState.error,
      )..error = '镜像校验失败：sha256 不匹配';
      final service = OxContainerService(channel: channel);
      await service.refresh();
      expect(service.state, OxContainerState.error);
      expect(service.error, '镜像校验失败：sha256 不匹配');
    });

    test('非 error 状态不残留旧原因', () async {
      final channel = _SwitchableChannel(
        OxContainerState.error,
      )..error = '旧错误';
      final service = OxContainerService(channel: channel);
      await service.refresh();
      expect(service.error, isNotEmpty);

      channel.setState(OxContainerState.ready);
      await service.refresh();
      expect(service.error, isEmpty);
    });

    test('损坏后重试安装可恢复就绪', () async {
      final channel = _SwitchableChannel(
        OxContainerState.error,
      )..error = '容器损坏';
      final service = OxContainerService(channel: channel);
      await service.refresh();
      expect(service.state, OxContainerState.error);

      final ok = await service.install();
      expect(ok, isTrue);
      expect(service.state, OxContainerState.ready);
      expect(service.error, isEmpty);
      expect(channel.installCalls, 1);
    });
  });

  group('重启恢复：不持久化，从通道重新查询', () {
    test('新建服务默认未安装，refresh 后取通道真实状态', () async {
      final channel = _SwitchableChannel(OxContainerState.ready);
      channel.running = true;
      final service = OxContainerService(channel: channel);
      // 未 refresh 前是初始值
      expect(service.state, OxContainerState.none);
      expect(service.isRunning, isFalse);

      await service.refresh();
      expect(service.state, OxContainerState.ready);
      expect(service.isRunning, isTrue);
    });

    test('重启后运行中的容器仍报告运行', () async {
      final channel = _SwitchableChannel(OxContainerState.ready);
      channel.running = true;
      final first = OxContainerService(channel: channel);
      await first.refresh();
      expect(first.isRunning, isTrue);

      // 模拟重启：新实例，同一底层通道
      final second = OxContainerService(channel: channel);
      await second.refresh();
      expect(second.state, OxContainerState.ready);
      expect(second.isRunning, isTrue);
    });

    test('重启后已停止的容器不报告运行', () async {
      final channel = _SwitchableChannel(OxContainerState.ready);
      channel.running = false;
      final service = OxContainerService(channel: channel);
      await service.refresh();
      expect(service.isRunning, isFalse);
    });

    test('每次 refresh 都重新查询通道而非用缓存', () async {
      final channel = _SwitchableChannel(OxContainerState.none);
      final service = OxContainerService(channel: channel);
      await service.refresh();
      expect(service.state, OxContainerState.none);

      // 外部把容器装好了
      channel.setState(OxContainerState.ready);
      await service.refresh();
      expect(service.state, OxContainerState.ready);
    });
  });

  group('未安装与取消', () {
    test('未安装时 start/stop 都拒绝且不触达通道', () async {
      final channel = _SwitchableChannel(OxContainerState.none);
      final service = OxContainerService(channel: channel);
      await service.refresh();
      expect(await service.start(), isFalse);
      expect(await service.stop(), isFalse);
      expect(channel.running, isFalse);
    });

    test('非安装中时 cancelInstall 是空操作', () async {
      final channel = _SwitchableChannel(OxContainerState.ready);
      final service = OxContainerService(channel: channel);
      await service.refresh();
      await service.cancelInstall();
      // 状态未被改动
      expect(service.state, OxContainerState.ready);
    });

    test('安装中重复触发被拒绝', () async {
      final channel = _InstallingChannel();
      final service = OxContainerService(channel: channel);
      await service.refresh();
      expect(service.state, OxContainerState.installing);
      expect(await service.install(), isFalse);
      expect(channel.installCalls, 0);
    });
  });

  group('降级通道', () {
    test('无平台通道时所有操作安全失败', () async {
      final service = OxContainerService();
      await service.refresh();
      expect(service.state, OxContainerState.none);
      expect(service.state.usable, isFalse);
      expect(await service.install(), isFalse);
      expect(await service.start(), isFalse);
      expect(await service.stop(), isFalse);
      // 降级通道报告 none（不是 error），因此 error 字段为空；
      // 不可用的原因由 diagnostics 承载。
      expect(service.error, isEmpty);
      expect(service.diagnostics, '容器通道不可用');
    });

    test('降级通道的 errorText 说明没有通道', () async {
      const channel = OxUnavailableContainerChannel();
      expect(await channel.errorText(), '当前平台没有容器通道');
      expect(await channel.state(), OxContainerState.none);
      expect(await channel.install(), isFalse);
      expect(await channel.start(), isFalse);
      expect(await channel.stop(), isFalse);
      expect(await channel.isRunning(), isFalse);
    });
  });
}

/// 就绪但 start/stop 抛异常的通道。
class _ReadyThrowingChannel implements OxContainerChannel {
  @override
  Future<OxContainerState> state() async => OxContainerState.ready;

  @override
  Future<String> errorText() async => '';

  @override
  Future<bool> install() async => true;

  @override
  Future<void> cancelInstall() async {}

  @override
  Future<bool> start() async => throw Exception('启动通道不可用');

  @override
  Future<bool> stop() async => throw Exception('停止通道不可用');

  @override
  Future<bool> isRunning() async => false;

  @override
  Future<String> diagnostics() async => '';
}

/// 安装中且 cancelInstall 抛异常的通道。
class _InstallingThrowingChannel implements OxContainerChannel {
  @override
  Future<OxContainerState> state() async => OxContainerState.installing;

  @override
  Future<String> errorText() async => '';

  @override
  Future<bool> install() async => false;

  @override
  Future<void> cancelInstall() async => throw Exception('取消失败');

  @override
  Future<bool> start() async => false;

  @override
  Future<bool> stop() async => false;

  @override
  Future<bool> isRunning() async => false;

  @override
  Future<String> diagnostics() async => '';
}

/// 安装中的通道，记录 install 调用次数。
class _InstallingChannel implements OxContainerChannel {
  int installCalls = 0;

  @override
  Future<OxContainerState> state() async => OxContainerState.installing;

  @override
  Future<String> errorText() async => '';

  @override
  Future<bool> install() async {
    installCalls++;
    return true;
  }

  @override
  Future<void> cancelInstall() async {}

  @override
  Future<bool> start() async => false;

  @override
  Future<bool> stop() async => false;

  @override
  Future<bool> isRunning() async => false;

  @override
  Future<String> diagnostics() async => '';
}

/// 可切换离线状态的包装通道。
class _FlakyChannel implements OxContainerChannel {
  _FlakyChannel(this._inner);

  final _SwitchableChannel _inner;
  bool offline = true;

  @override
  Future<OxContainerState> state() async {
    if (offline) throw Exception('通道离线');
    return _inner.state();
  }

  @override
  Future<String> errorText() async {
    if (offline) throw Exception('通道离线');
    return _inner.errorText();
  }

  @override
  Future<bool> install() async {
    if (offline) throw Exception('通道离线');
    return _inner.install();
  }

  @override
  Future<void> cancelInstall() async {
    if (offline) throw Exception('通道离线');
    return _inner.cancelInstall();
  }

  @override
  Future<bool> start() async {
    if (offline) throw Exception('通道离线');
    return _inner.start();
  }

  @override
  Future<bool> stop() async {
    if (offline) throw Exception('通道离线');
    return _inner.stop();
  }

  @override
  Future<bool> isRunning() async {
    if (offline) throw Exception('通道离线');
    return _inner.isRunning();
  }

  @override
  Future<String> diagnostics() async {
    if (offline) throw Exception('通道离线');
    return _inner.diagnostics();
  }
}
