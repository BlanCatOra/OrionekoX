import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'harness_digest.dart';
import 'harness_types.dart';

typedef OxLocalHarnessConnection = ({String endpoint, String token});

/// 一个工作目录对应一个回环 Host，配置与会话始终使用逻辑地址。
class OxDesktopHarnessHost {
  OxDesktopHarnessHost({
    required this.dataDirectory,
    String? bridgePath,
    this.python = 'python3',
    this.environment = const {},
    this.startTimeout = const Duration(seconds: 8),
  }) : script =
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
  final Map<String, String> environment;
  final Duration startTimeout;
  final _hosts = <String, Future<_DesktopHost>>{};
  bool _closed = false;
  Future<void>? _closing;

  Future<String> projectDirectory(String requestedDirectory) async {
    if (_closed) throw OxHarnessException('本机 Host 已关闭。');
    final dir = requestedDirectory.isEmpty
        ? await Directory('${dataDirectory.path}/workspace')
              .create(recursive: true)
        : Directory(requestedDirectory);
    if (!dir.isAbsolute || !await dir.exists()) {
      throw OxHarnessException('请选择已存在的本机工作目录。');
    }
    return dir.resolveSymbolicLinks();
  }

  Future<OxLocalHarnessConnection> resolve(String requestedDirectory) async {
    try {
      final cwd = await projectDirectory(requestedDirectory);
      if (_closed) throw OxHarnessException('本机 Host 已关闭。');
      final existing = _hosts[cwd];
      if (existing != null) return (await existing).connection;
      late final Future<_DesktopHost> starting;
      void forget() {
        if (identical(_hosts[cwd], starting)) _hosts.remove(cwd);
      }

      starting = _start(cwd, forget);
      _hosts[cwd] = starting;
      try {
        return (await starting).connection;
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
      throw OxHarnessException('缺少 Ox Host 文件，请重新安装完整的 Linux 应用。');
    }
    final state = await Directory(
      '${dataDirectory.path}/hosts/${OxHarnessDigest.sha256Hex(cwd)}',
    ).create(recursive: true);
    final tokenFile = File('${state.path}/token');
    if (_closed) throw OxHarnessException('本机 Host 已关闭。');
    final Process process;
    try {
      process = await Process.start(
        python,
        [
          '-I',
          script,
          '--host',
          '127.0.0.1',
          '--port',
          '0',
          '--state-dir',
          state.path,
          '--token-file',
          tokenFile.path,
          '--workdir',
          cwd,
          '--allow-root',
          cwd,
          '--announce-stdio',
          '--stop-on-stdin-eof',
          '--exclusive-state',
        ],
        environment: {...environment, 'OX_BRIDGE_TOKEN': ''},
      );
    } on ProcessException {
      throw OxHarnessException('无法启动系统 Python 3，请检查安装。');
    }
    unawaited(process.stderr.drain<void>());
    unawaited(process.exitCode.then((_) => forget()));
    try {
      final line = await process.stdout
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .first
          .timeout(startTimeout);
      final value = jsonDecode(line);
      final port = value is Map ? value['port'] : null;
      if (port is! int || port < 1 || port > 65535) {
        throw const FormatException();
      }
      final token = (await tokenFile.readAsString()).trim();
      if (token.isEmpty || _closed) throw const FormatException();
      return _DesktopHost(process, (
        endpoint: 'http://127.0.0.1:$port',
        token: token,
      ));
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
  const _DesktopHost(this.process, this.connection);
  final Process process;
  final OxLocalHarnessConnection connection;
}
