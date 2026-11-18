import 'dart:async';
import 'dart:convert';
import 'dart:io';

enum OxMcpProcessStatus { stopped, starting, running, crashed }

/// MCP stdio 子进程管理器，负责启动、停止、重启、异常退出监听及 JSON-RPC 2.0 收发。
class OxMcpProcessService {
  OxMcpProcessService({
    required this.command,
    this.arguments = const <String>[],
    this.environment = const <String, String>{},
  });

  final String command;
  final List<String> arguments;
  final Map<String, String> environment;

  Process? _process;
  StreamSubscription<String>? _stdoutSub;
  OxMcpProcessStatus status = OxMcpProcessStatus.stopped;
  int? lastExitCode;
  String? lastError;

  final Map<int, Completer<Map<String, dynamic>>> _pendingRpc =
      <int, Completer<Map<String, dynamic>>>{};
  int _nextRpcId = 1;

  Future<bool> start() async {
    if (status == OxMcpProcessStatus.running) return true;
    status = OxMcpProcessStatus.starting;
    lastError = null;
    try {
      final proc = await Process.start(
        command,
        arguments,
        environment: environment.isEmpty ? null : environment,
      );
      _process = proc;
      status = OxMcpProcessStatus.running;

      _stdoutSub = proc.stdout
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .listen(_handleStdoutLine);

      proc.exitCode.then((code) {
        lastExitCode = code;
        if (status != OxMcpProcessStatus.stopped) {
          status = OxMcpProcessStatus.crashed;
          lastError = 'MCP 进程异常退出（exitCode=$code）';
        }
        for (final completer in _pendingRpc.values) {
          if (!completer.isCompleted) {
            completer.completeError(StateError('MCP 进程已退出 ($code)'));
          }
        }
        _pendingRpc.clear();
      });
      return true;
    } catch (e) {
      status = OxMcpProcessStatus.crashed;
      lastError = '启动 MCP 进程失败：$e';
      return false;
    }
  }

  void _handleStdoutLine(String line) {
    final trimmed = line.trim();
    if (!trimmed.startsWith('{')) return;
    try {
      final decoded = jsonDecode(trimmed);
      if (decoded is Map<String, dynamic> && decoded['id'] is int) {
        final id = decoded['id'] as int;
        final completer = _pendingRpc.remove(id);
        if (completer != null && !completer.isCompleted) {
          completer.complete(decoded);
        }
      }
    } catch (_) {
      // 忽略非 JSON-RPC 诊断输出。
    }
  }

  Future<Map<String, dynamic>> sendRequest(
    String method, {
    Map<String, dynamic> params = const <String, dynamic>{},
    Duration timeout = const Duration(seconds: 5),
  }) async {
    final proc = _process;
    if (proc == null || status != OxMcpProcessStatus.running) {
      throw StateError('MCP 进程未运行');
    }
    final id = _nextRpcId++;
    final completer = Completer<Map<String, dynamic>>();
    _pendingRpc[id] = completer;

    final payload = jsonEncode(<String, dynamic>{
      'jsonrpc': '2.0',
      'id': id,
      'method': method,
      'params': params,
    });
    proc.stdin.writeln(payload);
    await proc.stdin.flush();

    return completer.future.timeout(
      timeout,
      onTimeout: () {
        _pendingRpc.remove(id);
        throw TimeoutException('MCP 请求超时: $method');
      },
    );
  }

  Future<void> stop() async {
    status = OxMcpProcessStatus.stopped;
    await _stdoutSub?.cancel();
    _stdoutSub = null;
    _process?.kill();
    _process = null;
  }

  Future<bool> restart() async {
    await stop();
    return start();
  }
}
