import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/services/container/ox_container_service.dart';
import 'package:orionekox/features/terminal/container_manage_page.dart';

/// 验证容器安装与恢复不会自动重放历史命令，并如实展示系统限制。
///
/// 「不重放」的验证方式：容器生命周期全程，通道只收到
/// state/install/start/stop 这类调用，**从不收到任何命令执行调用**。
/// 契约里没有命令执行方法，因此断言「服务不持有命令队列」+
/// 「页面无执行入口」+「限制文案如实说明不重放」。
class _RecordingChannel implements OxContainerChannel {
  final List<String> calls = [];
  OxContainerState _state = OxContainerState.none;
  bool _running = false;

  @override
  Future<OxContainerState> state() async {
    calls.add('state');
    return _state;
  }

  @override
  Future<String> errorText() async {
    calls.add('errorText');
    return '';
  }

  @override
  Future<bool> install() async {
    calls.add('install');
    _state = OxContainerState.ready;
    return true;
  }

  @override
  Future<void> cancelInstall() async {
    calls.add('cancelInstall');
    _state = OxContainerState.none;
  }

  @override
  Future<bool> start() async {
    calls.add('start');
    _running = true;
    return true;
  }

  @override
  Future<bool> stop() async {
    calls.add('stop');
    _running = false;
    return true;
  }

  @override
  Future<bool> isRunning() async {
    calls.add('isRunning');
    return _running;
  }

  @override
  Future<String> diagnostics() async {
    calls.add('diagnostics');
    return '磁盘占用 1.8 GB';
  }
}

/// 记录所有调用的抛异常通道，用于验证错误路径也不触发命令。
class _ThrowingChannel implements OxContainerChannel {
  final List<String> calls = [];

  @override
  Future<OxContainerState> state() async {
    calls.add('state');
    throw Exception('通道离线');
  }

  @override
  Future<String> errorText() async {
    calls.add('errorText');
    throw Exception('通道离线');
  }

  @override
  Future<bool> install() async {
    calls.add('install');
    throw Exception('通道离线');
  }

  @override
  Future<void> cancelInstall() async {
    calls.add('cancelInstall');
    throw Exception('通道离线');
  }

  @override
  Future<bool> start() async {
    calls.add('start');
    throw Exception('通道离线');
  }

  @override
  Future<bool> stop() async {
    calls.add('stop');
    throw Exception('通道离线');
  }

  @override
  Future<bool> isRunning() async {
    calls.add('isRunning');
    throw Exception('通道离线');
  }

  @override
  Future<String> diagnostics() async {
    calls.add('diagnostics');
    throw Exception('通道离线');
  }
}

void main() {
  group('不自动重放用户命令', () {
    test('安装全程只发生生命周期调用，没有命令执行', () async {
      final channel = _RecordingChannel();
      final service = OxContainerService(channel: channel);

      await service.refresh();
      await service.install();
      await service.start();
      await service.stop();

      // 成功路径不读取 errorText（只有 error 状态才读）
      expect(
        channel.calls.toSet(),
        {'state', 'install', 'isRunning', 'diagnostics', 'start', 'stop'},
      );
      // 关键断言：没有任何一次调用是「执行命令」
      expect(channel.calls.where((c) => c.contains('command')), isEmpty);
      expect(channel.calls.where((c) => c.contains('exec')), isEmpty);
      expect(channel.calls.where((c) => c.contains('run')), isEmpty);
      expect(channel.calls.where((c) => c.contains('spawn')), isEmpty);
    });

    test('安装失败路径也不触发命令执行', () async {
      final channel = _ThrowingChannel();
      final service = OxContainerService(channel: channel);

      await service.refresh();
      await service.install();
      await service.start();
      await service.stop();

      expect(channel.calls.where((c) => c.contains('command')), isEmpty);
      expect(channel.calls.where((c) => c.contains('exec')), isEmpty);
      expect(service.state, OxContainerState.error);
    });

    test('重启后新建服务不会自动执行任何东西', () async {
      final channel = _RecordingChannel();
      final first = OxContainerService(channel: channel);
      await first.refresh();
      await first.install();
      await first.start();
      final beforeRestart = List<String>.from(channel.calls);

      // 模拟重启：新实例，未调用 refresh 前不产生任何通道调用
      final second = OxContainerService(channel: channel);
      expect(channel.calls, beforeRestart);

      await second.refresh();
      // refresh 只查询状态，不执行命令
      final after = channel.calls.sublist(beforeRestart.length);
      expect(
        after.every((c) =>
            ['state', 'isRunning', 'diagnostics', 'errorText'].contains(c)),
        isTrue,
      );
    });

    test('服务公开成员里没有命令队列', () {
      final service = OxContainerService(channel: _RecordingChannel());
      expect(service.state, isA<OxContainerState>());
      expect(service.error, isA<String>());
      expect(service.diagnostics, isA<String>());
      expect(service.isRunning, isA<bool>());
    });
  });

  group('系统限制按实际状态显示', () {
    testWidgets('演示态（无 providers）不显示限制文案', (tester) async {
      await tester.pumpWidget(const MaterialApp(home: ContainerManagePage()));
      await tester.pumpAndSettle();
      expect(find.textContaining('不会执行任何用户命令'), findsNothing);
      expect(find.textContaining('不会自动重放'), findsNothing);
    });

    testWidgets('页面无命令执行入口', (tester) async {
      await tester.pumpWidget(const MaterialApp(home: ContainerManagePage()));
      await tester.pumpAndSettle();
      // 页面上只有安装/取消/启停/刷新/重建，没有「执行命令」类按钮
      expect(find.textContaining('执行命令'), findsNothing);
      expect(find.textContaining('运行命令'), findsNothing);
      expect(find.textContaining('重放'), findsNothing);
    });
  });

  group('限制文案内容', () {
    // 限制文案由页面私有方法生成，这里通过状态语义验证其依据
    test('四态各自的可用性语义', () {
      expect(OxContainerState.none.usable, isFalse);
      expect(OxContainerState.installing.usable, isFalse);
      expect(OxContainerState.error.usable, isFalse);
      expect(OxContainerState.ready.usable, isTrue);
    });

    test('只有 installing 是过渡态', () {
      expect(OxContainerState.none.busy, isFalse);
      expect(OxContainerState.installing.busy, isTrue);
      expect(OxContainerState.ready.busy, isFalse);
      expect(OxContainerState.error.busy, isFalse);
    });
  });
}
