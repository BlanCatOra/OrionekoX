import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'harness_connection_code.dart';
import 'harness_digest.dart';
import 'harness_private_address.dart';
import '../network/ox_app_proxy_runtime.dart';
import '../network/ox_network_proxy.dart';
import 'harness_types.dart';

part 'harness_desktop_sharing.dart';
part 'harness_project_routes.dart';

typedef OxLocalHarnessConnection = ({String endpoint, String token});

/// 一个工作目录对应一个回环 Host，配置与会话始终使用逻辑地址。
class OxDesktopHarnessHost {
  OxDesktopHarnessHost({
    required this.dataDirectory,
    String? bridgePath,
    String? python,
    this.environment = const {},
    this.startTimeout = const Duration(seconds: 8),
  }) : python = python ?? (Platform.isWindows ? 'py.exe' : 'python3'),
       _pythonArguments = python == null && Platform.isWindows
           ? const ['-3', '-X', 'utf8'] : const [],
       script =
           bridgePath ??
           '${File(Platform.resolvedExecutable).parent.path}/libexec/ox-harness-bridge.py';

  factory OxDesktopHarnessHost.fromStatePath(String path) =>
      OxDesktopHarnessHost(
        dataDirectory: Directory(
          '${File(path).absolute.parent.path}/desktop-harness',
        ),
      );

  final Directory dataDirectory;
  final String script, python;
  final List<String> _pythonArguments;
  final Map<String, String> environment;
  final Duration startTimeout;
  final _hosts = <String, Future<_DesktopHost>>{};
  bool _closed = false;
  Future<void>? _closing;

  Directory _stateFor(String cwd) => Directory(
    '${dataDirectory.path}/hosts/${OxHarnessDigest.sha256Hex(cwd)}',
  );

  Future<String> projectDirectory(String requestedDirectory) async {
    if (_closed) throw OxHarnessException('本机 Host 已关闭。');
    try {
      final dir = requestedDirectory.isEmpty
          ? await Directory('${dataDirectory.path}/workspace')
                .create(recursive: true)
          : Directory(requestedDirectory);
      if (!dir.isAbsolute || !await dir.exists()) {
        throw OxHarnessException('请选择已存在的本机工作目录。');
      }
      return await dir.resolveSymbolicLinks();
    } on FileSystemException {
      throw const OxHarnessException('无法访问本机工作目录，请检查目录权限。');
    }
  }

  Future<OxLocalHarnessConnection> resolve(String requestedDirectory) async =>
      (await _resolveHost(requestedDirectory)).connection;

  Future<_DesktopHost> _resolveHost(String requestedDirectory) async {
    try {
      final cwd = await projectDirectory(requestedDirectory);
      if (_closed) throw OxHarnessException('本机 Host 已关闭。');
      final existing = _hosts[cwd];
      if (existing != null) return await existing;
      late final Future<_DesktopHost> starting;
      void forget() {
        if (identical(_hosts[cwd], starting)) _hosts.remove(cwd);
      }

      starting = _start(cwd, forget);
      _hosts[cwd] = starting;
      try {
        return await starting;
      } catch (_) {
        forget();
        rethrow;
      }
    } on FileSystemException {
      throw OxHarnessException('无法访问本机工作目录或 Host 存储。');
    }
  }

  Future<_DesktopHost> _start(String cwd, void Function() forget) async {
    if (!await File(script).exists()) {
      throw OxHarnessException('缺少 Ox Host 文件，请重新解压完整的桌面应用。');
    }
    final state = await _stateFor(cwd).create(recursive: true);
    final tokenFile = File('${state.path}/token');
    if (_closed) throw OxHarnessException('本机 Host 已关闭。');
    final Process process;
    try {
      process = await Process.start(
        python,
        [
          ..._pythonArguments,
          '-I',
          script,
          '--state-dir',
          state.path,
          '--token-file',
          tokenFile.path,
          '--workdir',
          cwd,
          '--project-client',
        ],
        environment: OxAppProxyRuntime.instance.envFor(
          OxProxyScope.other,
          baseEnv: {...environment, 'OX_BRIDGE_TOKEN': ''},
        ),
      );
    } on ProcessException {
      throw OxHarnessException('无法启动系统 Python 3，请检查安装。');
    }
    unawaited(process.stderr.drain<void>());
    unawaited(process.exitCode.then((_) => forget()));
    final host = _DesktopHost(process);
    try {
      final port = await host.ready.timeout(startTimeout);
      final token = (await tokenFile.readAsString()).trim();
      if (token.isEmpty || _closed) throw const FormatException();
      host.connection = (endpoint: 'http://127.0.0.1:$port', token: token);
      return host;
    } catch (_) {
      await _stop(process);
      throw OxHarnessException('本机 Host 启动失败，请检查 Python 版本和本机存储权限。');
    }
  }

  Future<void> close() => _closing ??= _closeAll();

  Future<void> _closeAll() async {
    _closed = true;
    final hosts = _hosts.values.toList();
    _hosts.clear();
    await Future.wait(
      hosts.map((future) async {
        try {
          await _stop((await future).process);
        } on OxHarnessException {
          // 启动失败的进程已关闭。
        } on FileSystemException {
          // 建立工作目录失败时还没有子进程。
        }
      }),
    );
  }

  static Future<void> _stop(Process process) async {
    try {
      await process.stdin.close();
    } on IOException {
      // 已退出的 Host 可能已经关闭管道。
    }
    try {
      await process.exitCode.timeout(const Duration(seconds: 5));
    } on TimeoutException {
      process.kill(ProcessSignal.sigkill);
      await process.exitCode;
    }
  }
}

class _DesktopHost {
  _DesktopHost(this.process) {
    process.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen(
          _receive,
          onError: (Object _) => _disconnect(),
          onDone: _disconnect,
        );
    unawaited(
      process.stdin.done.then<void>(
        (_) {},
        onError: (Object _) => _disconnect(),
      ),
    );
  }

  final Process process;
  late final OxLocalHarnessConnection connection;
  final _port = Completer<int>();
  final _commands = <int, Completer<Map<String, dynamic>>>{};
  int _nextId = 0;
  bool _disconnected = false;

  Future<int> get ready => _port.future;

  void _receive(String line) {
    final Map<String, dynamic> message;
    try {
      final raw = jsonDecode(line);
      if (raw is! Map<String, dynamic>) throw const FormatException();
      message = raw;
    } on FormatException {
      _disconnect();
      return;
    }
    if (!_port.isCompleted) {
      final port = message['port'];
      if (port is int && port > 0 && port <= 65535) {
        _port.complete(port);
      } else {
        _disconnect();
      }
      return;
    }
    final id = message['id'];
    if (id is int) _commands.remove(id)?.complete(message);
  }

  void _disconnect() {
    if (_disconnected) return;
    _disconnected = true;
    final error = OxHarnessException('本机 Host 控制连接已关闭。');
    if (!_port.isCompleted) _port.completeError(error);
    for (final command in _commands.values) {
      command.completeError(error);
    }
    _commands.clear();
  }

  Future<Map<String, dynamic>> request(
    String action, {
    Map<String, Object> fields = const {},
    Duration timeout = const Duration(seconds: 8),
  }) async {
    if (_disconnected) throw OxHarnessException('本机 Host 控制连接已关闭。');
    final id = ++_nextId;
    final result = _commands[id] = Completer<Map<String, dynamic>>();
    final isRoute = action.startsWith('route.');
    try {
      process.stdin.writeln(
        jsonEncode({...fields, 'id': id, 'action': action}),
      );
      final message = await result.future.timeout(timeout);
      if (message['ok'] != true) {
        final code = message['code'];
        // 旧版项目路由把未知的 route.* 命令报告为 invalid_route。
        if (action == 'route.profiles' && code == 'invalid_route') {
          throw const OxDesktopProjectRoutesUnsupported();
        }
        throw isRoute
            ? _projectRouteError(code)
            : OxHarnessException(_shareError(code));
      }
      return message;
    } on TimeoutException {
      throw OxHarnessException(isRoute
          ? '读取本机 Host 的路由响应超时，请重试。'
          : '等待本机 Host 响应超时，请刷新共享状态。');
    } on IOException {
      throw OxHarnessException('无法连接本机 Host。');
    } on StateError {
      throw OxHarnessException('本机 Host 控制连接已关闭。');
    } finally {
      _commands.remove(id);
    }
  }
}
