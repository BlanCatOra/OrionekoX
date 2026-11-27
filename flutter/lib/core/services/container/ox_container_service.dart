import 'dart:async';

/// 容器状态。
///
/// 与原生 `OxContainerManager` 的四态一致：未安装、安装中、就绪、错误。
enum OxContainerState {
  none('未安装'),
  installing('安装中'),
  ready('就绪'),
  error('错误');

  const OxContainerState(this.label);

  final String label;

  /// 是否可用于执行命令。
  bool get usable => this == OxContainerState.ready;

  /// 是否处于过渡态（不应重复触发安装）。
  bool get busy => this == OxContainerState.installing;
}

/// 容器安装/检查/启动/停止的抽象通道。
///
/// 实际实现由平台侧提供；这里只定义契约，便于在测试与无平台环境下降级。
abstract class OxContainerChannel {
  /// 当前状态。
  Future<OxContainerState> state();

  /// 错误文本；状态不是 error 时为空。
  Future<String> errorText();

  /// 安装；返回是否成功。已在安装中时立即返回 false。
  Future<bool> install();

  /// 取消安装。
  Future<void> cancelInstall();

  /// 启动运行时。
  Future<bool> start();

  /// 停止运行时。
  Future<bool> stop();

  /// 运行时是否在跑。
  Future<bool> isRunning();

  /// 诊断信息，用于展示磁盘占用与已装组件。
  Future<String> diagnostics();
}

typedef OxContainerArchive = ({String uri, String name, String release});

/// 选择已通过本机发行版校验的系统文档。
mixin OxContainerArchiveInstaller {
  bool get supportsArchive;
  Future<OxContainerArchive?> pickArchive();
  Future<bool> installArchive(OxContainerArchive archive);
}

/// 支持按页面取消的原生磁盘诊断。
mixin OxScopedContainerDiagnostics {
  Future<String> diagnosticsFor(int owner);
  Future<void> cancelDiagnostics(int owner);
}

class OxContainerRefreshScope {
  static int _next = 0;
  final int _owner = ++_next;
  bool _closed = false;
  final _pending = <OxScopedContainerDiagnostics, int>{};

  Future<String> _read(OxScopedContainerDiagnostics channel) async {
    _pending[channel] = (_pending[channel] ?? 0) + 1;
    try {
      return await channel.diagnosticsFor(_owner);
    } finally {
      final remaining = _pending[channel]! - 1;
      if (remaining == 0) {
        _pending.remove(channel);
      } else {
        _pending[channel] = remaining;
      }
    }
  }

  void dispose() {
    if (_closed) return;
    _closed = true;
    for (final channel in _pending.keys.toList()) {
      unawaited(channel.cancelDiagnostics(_owner).catchError((Object _) {}));
    }
  }
}

/// 容器命令执行能力。
///
/// 独立于 [OxContainerChannel]：只有真实平台通道支持，降级通道与测试替身
/// 不必实现。用 mixin 而不是抽象方法，是为了不破坏已有的 `implements`
/// 实现——`implements` 不继承默认实现，加抽象方法会让所有替身编译失败。
mixin OxContainerCommandRunner {
  /// 在容器内执行一条命令并返回输出。
  ///
  /// 对应原生 `OxContainerManager.runPersistent`：容器内常驻 shell，
  /// 同步返回输出文本。超时带 `(timeout)`，会话退出带 `(session exited)`。
  Future<String?> runCommand(String command, {int timeoutMs = 120000});
}

/// 无平台通道时的降级实现：所有操作都报告不可用。
class OxUnavailableContainerChannel implements OxContainerChannel {
  const OxUnavailableContainerChannel();

  @override
  Future<OxContainerState> state() async => OxContainerState.none;

  @override
  Future<String> errorText() async => '当前平台没有容器通道';

  @override
  Future<bool> install() async => false;

  @override
  Future<void> cancelInstall() async {}

  @override
  Future<bool> start() async => false;

  @override
  Future<bool> stop() async => false;

  @override
  Future<bool> isRunning() async => false;

  @override
  Future<String> diagnostics() async => '容器通道不可用';
}

/// 容器管理服务：串行化安装与启停，避免重复触发。
///
/// 安装是长任务：同一时间只允许一次；取消后状态回到未安装；安装失败
/// 保留错误文本供用户重试。
class OxContainerService {
  OxContainerService({OxContainerChannel? channel})
      : _channel = channel ?? const OxUnavailableContainerChannel();

  final OxContainerChannel _channel;

  OxContainerState _state = OxContainerState.none;
  String _error = '';
  String _diagnostics = '';
  bool _running = false;

  /// 最近一次读取的状态。
  OxContainerState get state => _state;

  /// 最近一次错误文本。
  String get error => _error;

  /// 最近一次诊断信息。
  String get diagnostics => _diagnostics;

  /// 运行时是否在跑。
  bool get isRunning => _running;

  OxContainerArchiveInstaller? get archiveInstaller {
    final channel = _channel;
    if (channel is! OxContainerArchiveInstaller) return null;
    final installer = channel as OxContainerArchiveInstaller;
    return installer.supportsArchive ? installer : null;
  }

  /// 刷新状态、运行标志与诊断。
  ///
  /// 通道在离线、平台通道缺失或实现抛异常时不应让调用方崩溃：
  /// 统一落到 [OxContainerState.error] 并保留原因，页面据此显示重试入口。
  Future<void> refresh({OxContainerRefreshScope? scope}) async {
    if (scope?._closed == true) return;
    try {
      final state = await _channel.state();
      final error = state == OxContainerState.error ? await _channel.errorText() : '';
      final running = await _channel.isRunning();
      if (scope?._closed == true) return;
      _state = state;
      _error = error;
      _running = running;
      final channel = _channel;
      final diagnostics = scope != null && channel is OxScopedContainerDiagnostics
          ? await scope._read(channel as OxScopedContainerDiagnostics)
          : await channel.diagnostics();
      if (scope?._closed == true) return;
      _diagnostics = diagnostics;
    } catch (e) {
      if (scope?._closed == true) return;
      _state = OxContainerState.error;
      _error = '无法读取容器状态：$e';
      _running = false;
      _diagnostics = '';
    }
  }

  /// 安装。已在安装中时直接返回 false，不重复触发。
  Future<bool> install({
    OxContainerRefreshScope? scope,
    OxContainerArchive? archive,
  }) async {
    if (_state.busy) return false;
    _state = OxContainerState.installing;
    _error = '';
    try {
      final installer = archiveInstaller;
      if (archive != null && installer == null) {
        throw UnsupportedError('当前平台不支持从文件安装 Ubuntu');
      }
      final ok = archive == null
          ? await _channel.install()
          : await installer!.installArchive(archive);
      if (ok) {
        _state = OxContainerState.ready;
        await refresh(scope: scope);
      } else {
        // 失败时以通道实际状态为准：取消回到未安装，失败进入错误。
        final actual = await _channel.state();
        _state = actual == OxContainerState.installing
            ? OxContainerState.none
            : actual;
        _error = _state == OxContainerState.error
            ? await _channel.errorText()
            : '';
      }
      return ok;
    } catch (e) {
      _state = OxContainerState.error;
      _error = '安装失败：$e';
      return false;
    }
  }

  /// 取消安装。
  Future<void> cancelInstall() async {
    if (!_state.busy) return;
    try {
      await _channel.cancelInstall();
      _state = await _channel.state();
      _error = '';
    } catch (e) {
      _state = OxContainerState.error;
      _error = '取消安装失败：$e';
    }
  }

  /// 启动。未就绪时拒绝。
  Future<bool> start() async {
    if (!_state.usable) return false;
    try {
      final ok = await _channel.start();
      _running = ok ? true : await _channel.isRunning();
      return ok;
    } catch (e) {
      _state = OxContainerState.error;
      _error = '启动失败：$e';
      _running = false;
      return false;
    }
  }

  /// 停止。未就绪时拒绝。
  Future<bool> stop() async {
    if (!_state.usable) return false;
    try {
      final ok = await _channel.stop();
      _running = ok ? false : await _channel.isRunning();
      return ok;
    } catch (e) {
      _state = OxContainerState.error;
      _error = '停止失败：$e';
      return false;
    }
  }

  /// 在容器内执行一条命令并返回输出。
  ///
  /// 未就绪时返回 null，不触达通道——避免在没装好的容器上跑命令。
  /// 通道不支持时也返回 null，由调用方报能力缺失。
  ///
  /// 这是唯一会跑用户命令的入口，只供 compact 模板这类明确配置的用途；
  /// 安装与恢复路径不会调用它。
  Future<String?> runCommand(String command, {int timeoutMs = 120000}) async {
    if (!_state.usable) return null;
    final channel = _channel;
    if (channel is! OxContainerCommandRunner) return null;
    try {
      return await (channel as OxContainerCommandRunner)
          .runCommand(command, timeoutMs: timeoutMs);
    } catch (e) {
      _error = '命令执行失败：$e';
      return null;
    }
  }
}
