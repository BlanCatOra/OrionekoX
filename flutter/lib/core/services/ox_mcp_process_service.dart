import 'dart:async';
import 'dart:convert';
import 'dart:io';

enum OxMcpProcessStatus { stopped, starting, running, crashed }

typedef OxMcpLauncher = Future<Process> Function(
  String command,
  List<String> arguments,
  Map<String, String> environment,
);

typedef OxMcpLaunchCommand = ({
  String command,
  List<String> arguments,
  Map<String, String> environment,
});
typedef OxMcpPrepare = Future<OxMcpLaunchCommand> Function(
  String command,
  List<String> arguments,
  Map<String, String> environment,
);

class OxMcpProtocolException implements Exception {
  const OxMcpProtocolException(this.message, {this.code, this.data});
  final String message;
  final int? code;
  final Object? data;
  @override
  String toString() => code == null ? message : 'MCP 协议错误（$code） $message';
}

/// 一个服务器配置拥有一个子进程。每一代进程独立关联请求、输出和退出事件。
class OxMcpProcessService {
  OxMcpProcessService({
    required this.command,
    this.arguments = const [],
    this.environment = const {},
    OxMcpLauncher? launch,
    this.prepare,
    this.requestTimeout = const Duration(seconds: 5),
    this.probeTimeout = const Duration(seconds: 2),
    this.onChanged,
  }) : _launch = launch ?? launchDesktop;

  static const modernVersion = '2026-07-28';
  static const legacyVersions = [
    '2025-11-25',
    '2025-06-18',
    '2025-03-26',
    '2024-11-05',
  ];
  static const _client = {'name': 'OrionekoX', 'version': '1'};
  static const _modernMeta = {
    'io.modelcontextprotocol/protocolVersion': modernVersion,
    'io.modelcontextprotocol/clientCapabilities': <String, Object?>{},
    'io.modelcontextprotocol/clientInfo': _client,
  };

  final String command;
  final List<String> arguments;
  final Map<String, String> environment;
  final OxMcpLauncher _launch;
  final OxMcpPrepare? prepare;
  final _opening = <Future<void>>{};
  final _retiring = <Future<void>>{};
  final Duration requestTimeout, probeTimeout;
  final void Function()? onChanged;
  OxMcpProcessStatus status = OxMcpProcessStatus.stopped;
  int? lastExitCode;
  String? lastError, protocolVersion;
  bool supportsTools = false;
  int catalogRevision = 0;
  _StdioConnection? _connection;
  Future<bool>? _starting;
  int _generation = 0;

  static Future<Process> launchDesktop(
    String command,
    List<String> args,
    Map<String, String> env,
  ) {
    return Process.start(
      command,
      args,
      includeParentEnvironment: false,
      environment: {
        for (final key in [
          'PATH',
          'HOME',
          'USER',
          'LOGNAME',
          'LANG',
          'LC_ALL',
          'TMPDIR',
          'TEMP',
          'TMP',
          'SystemRoot',
          'SYSTEMROOT',
          'USERPROFILE',
          'APPDATA',
          'LOCALAPPDATA',
          'PATHEXT',
        ])
          key: ?Platform.environment[key],
        ...env,
      },
    );
  }

  Future<bool> start() {
    if (status == OxMcpProcessStatus.running) return Future.value(true);
    return _starting ??= _start(++_generation);
  }

  Future<bool> _start(int generation) async {
    // 新的协议握手需要重新读取这次连接的工具声明。
    catalogRevision++;
    status = OxMcpProcessStatus.starting;
    lastError = null;
    lastExitCode = null;
    onChanged?.call();
    _StdioConnection? connection;
    try {
      final plan = prepare == null
          ? (command: command, arguments: arguments, environment: environment)
          : await prepare!(command, arguments, environment);
      if (generation != _generation) return false;
      connection = await _open(generation, plan);
      if (connection == null ||
          _connection != connection ||
          generation != _generation) {
        return false;
      }
      final handshake = await _negotiate(connection);
      if (generation != _generation || _connection != connection) return false;
      protocolVersion = handshake.version;
      supportsTools = handshake.tools;
      connection.modern = protocolVersion == modernVersion;
      status = OxMcpProcessStatus.running;
      onChanged?.call();
      return true;
    } catch (error) {
      if (generation == _generation) {
        _connection = null;
        status = OxMcpProcessStatus.crashed;
        supportsTools = false;
        lastError = error is ProcessException
            ? '命令启动失败（${error.errorCode}）'
            : error.toString();
        onChanged?.call();
      }
      if (connection != null) await _retire(connection);
      return false;
    } finally {
      if (generation == _generation) _starting = null;
    }
  }

  Future<_StdioConnection?> _open(
    int generation,
    OxMcpLaunchCommand plan,
  ) async {
    final settled = Completer<void>();
    _opening.add(settled.future);
    try {
      final process = await _launch(
        plan.command,
        plan.arguments,
        plan.environment,
      );
      final link = _StdioConnection(process);
      if (generation != _generation) {
        await _retire(link);
        return null;
      }
      _connection = link;
      process.exitCode.then((code) {
        if (generation == _generation) lastExitCode = code;
      });
      link.listen(
        onListChanged: () {
          if (_connection == link) {
            catalogRevision++;
            onChanged?.call();
          }
        },
        onEnd: (message, code) {
          if (_connection != link || generation != _generation) return;
          _connection = null;
          lastExitCode = code ?? lastExitCode;
          lastError = message;
          status = OxMcpProcessStatus.crashed;
          supportsTools = false;
          _retire(link).ignore();
          onChanged?.call();
        },
      );
      return link;
    } finally {
      _opening.remove(settled.future);
      settled.complete();
    }
  }

  Future<void> _retire(_StdioConnection link) {
    final cleanup = link.close();
    if (_retiring.add(cleanup)) {
      cleanup.whenComplete(() => _retiring.remove(cleanup)).ignore();
    }
    return cleanup;
  }

  Future<({String version, bool tools})> _negotiate(
    _StdioConnection link,
  ) async {
    Map<String, dynamic>? advertised;
    try {
      final response = await link.request('server/discover', {
        '_meta': _modernMeta,
      }, probeTimeout);
      final error = response['error'];
      if (error is Map && error['code'] == -32022) {
        throw OxMcpProtocolException(
          '无共同的现代 MCP 版本（本机 $modernVersion）',
          code: -32022,
        );
      }
      if (error == null) advertised = _result(response);
    } on TimeoutException {
      // 尚未握手的旧服务器可以忽略探测消息。
    }
    if (advertised != null) {
      if (advertised['supportedVersions'] is! List ||
          !(advertised['supportedVersions'] as List).contains(modernVersion) ||
          advertised['resultType'] != 'complete' ||
          advertised['capabilities'] is! Map) {
        throw const OxMcpProtocolException('服务器未返回兼容的协议版本和能力');
      }
      return (
        version: modernVersion,
        tools: (advertised['capabilities'] as Map)['tools'] is Map,
      );
    }
    final data = _result(
      await link.request('initialize', {
        'protocolVersion': legacyVersions.first,
        'capabilities': <String, dynamic>{},
        'clientInfo': _client,
      }, requestTimeout),
    );
    final version = data['protocolVersion'],
        caps = data['capabilities'],
        info = data['serverInfo'];
    if (version is! String ||
        !legacyVersions.contains(version) ||
        caps is! Map ||
        info is! Map ||
        info['name'] is! String ||
        info['version'] is! String) {
      throw const OxMcpProtocolException('服务器未完成兼容的 initialize 握手');
    }
    await link.write({'jsonrpc': '2.0', 'method': 'notifications/initialized'});
    return (version: version, tools: caps['tools'] is Map);
  }

  static Map<String, dynamic> _result(Map<String, dynamic> reply) {
    final error = reply['error'];
    if (error is Map) {
      throw OxMcpProtocolException(
        error['message']?.toString() ?? '请求失败',
        code: error['code'] is int ? error['code'] as int : null,
        data: error['data'],
      );
    }
    final result = reply['result'];
    if (result is! Map<String, dynamic>) {
      throw const OxMcpProtocolException('服务器返回的结果格式无效');
    }
    if (result['resultType'] == 'input_required') {
      throw const OxMcpProtocolException('服务器要求额外输入，当前工具调用已结束');
    }
    return result;
  }

  Future<Map<String, dynamic>> sendRequest(
    String method, {
    Map<String, dynamic> params = const {},
    Duration? timeout,
  }) {
    final link = _connection;
    if (link == null || status != OxMcpProcessStatus.running) {
      throw StateError('MCP 服务未就绪');
    }
    return link.request(method, {
      ...params,
      if (link.modern) '_meta': _modernMeta,
    }, timeout ?? requestTimeout);
  }

  Future<List<Map<String, dynamic>>> listTools({
    Duration timeout = const Duration(seconds: 20),
  }) async {
    if (status != OxMcpProcessStatus.running) throw StateError('MCP 服务未就绪');
    if (!supportsTools) return const [];
    final origin = _connection;
    final elapsed = Stopwatch()..start();
    final all = <Map<String, dynamic>>[],
        seen = <String>{},
        cursors = <String>{};
    String? cursor;
    do {
      if (origin != _connection) throw StateError('MCP 服务已更换');
      final remaining = timeout - elapsed.elapsed;
      if (remaining <= Duration.zero) throw TimeoutException('读取 MCP 工具清单超时');
      final data = _result(
        await sendRequest(
          'tools/list',
          params: {'cursor': ?cursor},
          timeout: remaining < requestTimeout ? remaining : requestTimeout,
        ),
      );
      final rows = data['tools'];
      if (rows is! List) throw const OxMcpProtocolException('工具清单格式无效');
      for (final row in rows) {
        if (row is! Map<String, dynamic> ||
            row['name'] is! String ||
            (row['name'] as String).trim().isEmpty ||
            row['inputSchema'] is! Map ||
            (row['inputSchema'] as Map)['type'] != 'object' ||
            !seen.add(row['name'] as String)) {
          throw const OxMcpProtocolException('工具名称、参数 Schema 或分页数据无效');
        }
        all.add(row);
      }
      final next = data['nextCursor'];
      if (next != null && (next is! String || !cursors.add(next))) {
        throw const OxMcpProtocolException('工具分页游标无效或重复');
      }
      cursor = next as String?;
    } while (cursor != null);
    if (origin != _connection) throw StateError('MCP 服务已更换');
    return all;
  }

  Future<({bool isError, String content})> callTool(
    String name,
    Map<String, dynamic> args, {
    Duration timeout = const Duration(seconds: 30),
  }) async {
    if (!supportsTools) throw const OxMcpProtocolException('该服务器未提供工具能力');
    final generation = _generation;
    final result = _result(
      await sendRequest(
        'tools/call',
        params: {'name': name, 'arguments': args},
        timeout: timeout,
      ),
    );
    if (generation != _generation) throw StateError('MCP 服务已更换');
    final content = result['content'];
    if (content is! List ||
        content.any((block) => block is! Map || block['type'] is! String) ||
        (result.containsKey('isError') && result['isError'] is! bool)) {
      throw const OxMcpProtocolException('工具结果格式无效');
    }
    final text =
        content.every(
              (block) => block['type'] == 'text' && block['text'] is String,
            ) &&
            !result.containsKey('structuredContent')
        ? content.map((block) => block['text'] as String).join('\n')
        : jsonEncode({
            'content': content,
            if (result.containsKey('structuredContent'))
              'structuredContent': result['structuredContent'],
          });
    return (isError: result['isError'] == true, content: text);
  }

  Future<void> stop() async {
    final stopping = ++_generation;
    _starting = null;
    final link = _connection;
    _connection = null;
    status = OxMcpProcessStatus.stopped;
    supportsTools = false;
    protocolVersion = null;
    if (link != null) _retire(link).ignore();
    final remaining = [..._opening, ..._retiring];
    onChanged?.call();
    try {
      await Future.wait(remaining).timeout(const Duration(seconds: 3));
    } on TimeoutException {
      if (stopping == _generation) {
        status = OxMcpProcessStatus.crashed;
        lastError = '等待 MCP 进程退出超时';
        onChanged?.call();
      }
    }
  }

  Future<bool> restart() async {
    await stop();
    return start();
  }
}

class _StdioConnection {
  _StdioConnection(this.process);
  final Process process;
  final _pending = <int, Completer<Map<String, dynamic>>>{};
  int _nextId = 0;
  bool ended = false, modern = false;
  Future<void> _writes = Future.value();

  void listen({
    required void Function() onListChanged,
    required void Function(String, int?) onEnd,
  }) {
    process.stderr.drain<void>().catchError((Object _) {});
    void end(String reason, int? code) {
      if (ended) return;
      ended = true;
      _failPending(reason);
      onEnd(reason, code);
    }

    process.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen(
          (line) {
            if (ended) return;
            Object? data;
            try {
              data = jsonDecode(line);
            } on FormatException {
              end('服务器的标准输出含有无效 JSON', null);
              return;
            }
            if (data is! Map<String, dynamic> || data['jsonrpc'] != '2.0') {
              return;
            }
            if (data.containsKey('method')) {
              final method = data['method'];
              if (!data.containsKey('id')) {
                if (method == 'notifications/tools/list_changed') {
                  onListChanged();
                }
              } else if (!modern) {
                unawaited(
                  write({
                    'jsonrpc': '2.0',
                    'id': data['id'],
                    if (method == 'ping')
                      'result': <String, dynamic>{}
                    else
                      'error': {
                        'code': -32601,
                        'message': 'Method not supported',
                      },
                  }).catchError((Object _) {}),
                );
              }
              return;
            }
            if (data['id'] is int &&
                (data.containsKey('result') != data.containsKey('error'))) {
              _pending.remove(data['id'])?.complete(data);
            }
          },
          onError: (Object _) {
            end('无法读取 MCP 标准输出', null);
          },
          onDone: () {
            end('MCP 服务已关闭输出', null);
          },
        );
    process.exitCode.then((code) => end('MCP 服务已退出（$code）', code));
  }

  Future<void> write(Map<String, dynamic> packet) {
    final output = _writes.then((_) async {
      if (ended) throw StateError('MCP 服务已断开');
      process.stdin.writeln(jsonEncode(packet));
      await process.stdin.flush();
    });
    _writes = output.catchError((Object _) {});
    return output;
  }

  Future<Map<String, dynamic>> request(
    String method,
    Map<String, dynamic> params,
    Duration timeout,
  ) {
    if (ended) throw StateError('MCP 服务已断开');
    final id = ++_nextId;
    final pending = Completer<Map<String, dynamic>>();
    _pending[id] = pending;
    final timer = Timer(timeout, () {
      _pending.remove(id)?.completeError(TimeoutException('MCP 请求超时（$method）'));
      if (!modern && method != 'server/discover' && method != 'initialize') {
        unawaited(
          write({
            'jsonrpc': '2.0',
            'method': 'notifications/cancelled',
            'params': {'requestId': id},
          }).catchError((Object _) {}),
        );
      }
    });
    unawaited(
      write({
        'jsonrpc': '2.0',
        'id': id,
        'method': method,
        if (params.isNotEmpty) 'params': params,
      }).catchError((Object e) {
        _pending.remove(id)?.completeError(e);
      }),
    );
    return pending.future.whenComplete(timer.cancel);
  }

  void _failPending(String message) {
    for (final completer in _pending.values) {
      completer.completeError(StateError(message));
    }
    _pending.clear();
  }

  Future<void>? _closing;
  Future<void> close() => _closing ??= _close();

  Future<void> _close() async {
    ended = true;
    _failPending('MCP 服务已停止');
    try {
      await process.stdin.close().timeout(const Duration(milliseconds: 230));
    } catch (_) {}
    try {
      await process.exitCode.timeout(const Duration(milliseconds: 300));
      return;
    } on TimeoutException {
      process.kill();
    }
    try {
      await process.exitCode.timeout(const Duration(milliseconds: 350));
    } on TimeoutException {
      process.kill(ProcessSignal.sigkill);
      await process.exitCode.timeout(const Duration(seconds: 1));
    }
  }
}
