import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'network/ox_app_proxy_runtime.dart';
import 'network/ox_network_proxy.dart';
import 'ox_mcp_elicitation.dart';
import 'tools/ox_mcp_server_config.dart';

export 'ox_mcp_elicitation.dart' show OxMcpElicitationHandler;

part 'ox_mcp_http_transport.dart';
part 'ox_mcp_tool_call.dart';
part 'ox_mcp_prompts.dart';
part 'ox_mcp_resources.dart';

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

/// 一个服务器配置拥有一代连接。请求、响应和目录跟随该连接的生命周期。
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
  }) : _launch = launch ?? launchDesktop,
       _remoteEndpoint = null,
       _remoteHeaders = const {};

  OxMcpProcessService.remote({
    required Uri endpoint,
    Map<String, String> headers = const {},
    this.requestTimeout = const Duration(seconds: 12),
    this.probeTimeout = const Duration(seconds: 2),
    this.onChanged,
  }) : command = '',
       arguments = const [],
       environment = const {},
       _launch = launchDesktop,
       prepare = null,
       _remoteEndpoint = endpoint,
       _remoteHeaders = Map.unmodifiable(headers);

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
  final Uri? _remoteEndpoint;
  final Map<String, String> _remoteHeaders;
  final _opening = <Future<void>>{};
  final _retiring = <Future<void>>{};
  final Duration requestTimeout, probeTimeout;
  final void Function()? onChanged;
  OxMcpProcessStatus status = OxMcpProcessStatus.stopped;
  int? lastExitCode;
  String? lastError, protocolVersion;
  bool _authorizationRequired = false;
  bool get authorizationRequired => _authorizationRequired;
  bool supportsTools = false,
      supportsPrompts = false,
      supportsResources = false;
  int resourceRevision = 0;
  final _listedResources = Expando<int>();
  int promptRevision = 0;
  int catalogRevision = 0;
  _McpConnection? _connection;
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
      environment: OxAppProxyRuntime.instance.envFor(
        OxProxyScope.other,
        baseEnv: {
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
      ),
    );
  }

  Future<bool> start() {
    if (status == OxMcpProcessStatus.running) return Future.value(true);
    if (_starting case final starting?) return starting;
    final started = Completer<bool>();
    _starting = started.future;
    started.complete(_start(++_generation));
    return started.future;
  }

  Future<bool> _start(int generation) async {
    // 新的协议握手需要重新读取这次连接的工具声明。
    catalogRevision++;
    promptRevision++;
    resourceRevision++;
    status = OxMcpProcessStatus.starting;
    lastError = null;
    lastExitCode = null;
    _authorizationRequired = false;
    onChanged?.call();
    _McpConnection? connection;
    try {
      if (generation != _generation) return false;
      if (_remoteEndpoint case final endpoint?) {
        if (!OxMcpServerConfig.canConnectRemote(endpoint, _remoteHeaders)) {
          throw const OxMcpProtocolException('MCP 端点或请求头配置无效');
        }
        connection = _HttpMcpConnection(endpoint, _remoteHeaders);
        _attach(generation, connection);
      } else {
        final plan = prepare == null
            ? (command: command, arguments: arguments, environment: environment)
            : await prepare!(command, arguments, environment);
        if (generation != _generation) return false;
        connection = await _openStdio(generation, plan);
      }
      if (connection == null ||
          _connection != connection ||
          generation != _generation) {
        return false;
      }
      final handshake = await _negotiate(connection);
      if (generation != _generation || _connection != connection) return false;
      protocolVersion = handshake.version;
      supportsTools = handshake.tools;
      supportsPrompts = handshake.prompts;
      supportsResources = handshake.resources;
      connection.modern = protocolVersion == modernVersion;
      status = OxMcpProcessStatus.running;
      onChanged?.call();
      return true;
    } catch (error) {
      if (generation == _generation && status != OxMcpProcessStatus.crashed) {
        _connection = null;
        status = OxMcpProcessStatus.crashed;
        supportsTools = supportsPrompts = supportsResources = false;
        lastError = switch (error) {
          OxMcpProtocolException() => error.toString(),
          TimeoutException() when _remoteEndpoint != null => '远端 MCP 握手超时',
          _ when _remoteEndpoint != null => '无法建立远端 MCP 连接',
          ProcessException(:final errorCode) => '命令启动失败（$errorCode）',
          _ => error.toString(),
        };
        onChanged?.call();
      }
      if (connection != null) await _retire(connection);
      return false;
    } finally {
      if (generation == _generation) _starting = null;
    }
  }

  Future<_StdioConnection?> _openStdio(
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
      process.exitCode.then((code) {
        if (generation == _generation) lastExitCode = code;
      });
      _attach(generation, link);
      return link;
    } finally {
      _opening.remove(settled.future);
      settled.complete();
    }
  }

  void _attach(int generation, _McpConnection link) {
    _connection = link;
    link.listen(
      onListChanged: (method) {
        if (_connection != link) return;
        switch (method) {
          case 'notifications/prompts/list_changed':
            promptRevision++;
          case 'notifications/resources/list_changed':
            resourceRevision++;
          case 'notifications/tools/list_changed':
            catalogRevision++;
            link.endToolCalls(interactingOnly: true);
          default:
            return;
        }
        onChanged?.call();
      },
      onEnd: (message, code) {
        if (_connection != link || generation != _generation) return;
        _connection = null;
        lastExitCode = code ?? lastExitCode;
        lastError = message;
        status = OxMcpProcessStatus.crashed;
        supportsTools = supportsPrompts = supportsResources = false;
        if (link is _HttpMcpConnection) {
          protocolVersion = null;
          _authorizationRequired = link.authorizationRequired;
          catalogRevision++;
          promptRevision++;
          resourceRevision++;
        }
        _retire(link).ignore();
        onChanged?.call();
      },
    );
  }

  Future<void> _retire(_McpConnection link) {
    final cleanup = link.close();
    if (_retiring.add(cleanup)) {
      cleanup.whenComplete(() => _retiring.remove(cleanup)).ignore();
    }
    return cleanup;
  }

  Future<({String version, bool tools, bool prompts, bool resources})>
  _negotiate(_McpConnection link) async {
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
        prompts: (advertised['capabilities'] as Map)['prompts'] is Map,
        resources: (advertised['capabilities'] as Map)['resources'] is Map,
      );
    }
    final data = _result(
      await link.request('initialize', {
        'protocolVersion': legacyVersions.first,
        'capabilities': _elicitationCapabilities,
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
    await link.initialized(version, requestTimeout);
    return (
      version: version,
      tools: caps['tools'] is Map,
      prompts: caps['prompts'] is Map,
      resources: caps['resources'] is Map,
    );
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
      throw const OxMcpProtocolException('服务器要求额外输入，本次请求未完成');
    }
    return result;
  }

  Future<Map<String, dynamic>> sendRequest(
    String method, {
    Map<String, dynamic> params = const {},
    Duration? timeout,
    bool Function()? current,
  }) {
    final link = _connection;
    if (link == null || status != OxMcpProcessStatus.running) {
      throw StateError('MCP 服务未就绪');
    }
    return link.request(
      method,
      {...params, if (link.modern) '_meta': _modernMeta},
      timeout ?? requestTimeout,
      current: current,
    );
  }

  Future<List<Map<String, dynamic>>> listTools({
    Duration timeout = const Duration(seconds: 20),
  }) async {
    if (status != OxMcpProcessStatus.running) throw StateError('MCP 服务未就绪');
    if (!supportsTools) return const [];
    final link = _connection;
    final revision = catalogRevision;
    final tools = await _listCatalog('tools', '工具', timeout);
    if (tools.any(
      (tool) =>
          tool['inputSchema'] is! Map ||
          (tool['inputSchema'] as Map)['type'] != 'object',
    )) {
      throw const OxMcpProtocolException('工具参数 Schema 无效');
    }
    if (link is _HttpMcpConnection && link.modern) {
      if (link != _connection || revision != catalogRevision) {
        throw const OxMcpProtocolException('工具清单在读取时已更新，请重新读取');
      }
      return link.acceptToolCatalog(tools);
    }
    return tools;
  }

  Future<List<OxMcpPrompt>> listPrompts({
    Duration timeout = const Duration(seconds: 20),
  }) async {
    if (status != OxMcpProcessStatus.running) throw StateError('MCP 服务未就绪');
    if (!supportsPrompts) return const [];
    final revision = promptRevision;
    final rows = await _listCatalog('prompts', '模板', timeout);
    if (revision != promptRevision) {
      throw const OxMcpProtocolException('模板列表已更改，请重新读取');
    }
    return rows.map(OxMcpPrompt.fromMap).toList();
  }

  Future<OxMcpPromptPreview> getPrompt(
    OxMcpPrompt prompt,
    Map<String, String> arguments,
  ) async {
    if (!supportsPrompts) throw const OxMcpProtocolException('该服务器未提供提示词模板');
    for (final argument in prompt.arguments) {
      if (argument.required &&
          (arguments[argument.name]?.trim().isEmpty ?? true)) {
        throw OxMcpProtocolException('请填写 ${argument.title}');
      }
    }
    final origin = _connection, revision = promptRevision;
    final data = _result(
      await sendRequest(
        'prompts/get',
        params: {
          'name': prompt.name,
          if (arguments.isNotEmpty) 'arguments': arguments,
        },
      ),
    );
    if (protocolVersion == modernVersion && data['resultType'] != 'complete') {
      throw const OxMcpProtocolException('服务器未返回完整的提示词模板');
    }
    if (origin != _connection || revision != promptRevision) {
      throw const OxMcpProtocolException('模板或其连接已更改，请重新读取');
    }
    return OxMcpPromptPreview.fromMap(data);
  }

  Future<List<OxMcpResource>> listResources({
    Duration timeout = const Duration(seconds: 20),
    bool Function()? current,
  }) async {
    if (status != OxMcpProcessStatus.running) throw StateError('MCP 服务未就绪');
    if (!supportsResources) return const [];
    final revision = resourceRevision;
    final rows = await _listCatalog(
      'resources',
      '资源',
      timeout,
      identity: 'uri',
      current: current,
    );
    if (revision != resourceRevision) {
      throw const OxMcpProtocolException('资源列表已更改，请重新读取');
    }
    return rows.map((row) {
      final resource = OxMcpResource.fromMap(row);
      _listedResources[resource] = revision;
      return resource;
    }).toList();
  }

  Future<List<OxMcpResourceContent>> readResource(
    OxMcpResource resource, {
    bool Function()? current,
  }) async {
    if (!supportsResources || _listedResources[resource] != resourceRevision) {
      throw const OxMcpProtocolException('请从当前服务器的资源列表重新选择');
    }
    if (resource.exceedsPreviewLimit) {
      throw const OxMcpProtocolException(_resourceTooLarge);
    }
    final origin = _connection, revision = resourceRevision;
    final result = _result(
      await sendRequest(
        'resources/read',
        params: {'uri': resource.uri},
        current: () =>
            origin == _connection &&
            revision == resourceRevision &&
            (current?.call() ?? true),
      ),
    );
    if (origin != _connection || revision != resourceRevision) {
      throw const OxMcpProtocolException('资源或其连接已更改，请重新读取');
    }
    if (protocolVersion == modernVersion &&
        result['resultType'] != 'complete') {
      throw const OxMcpProtocolException('服务器未返回完整的资源内容');
    }
    return OxMcpResourceContent.parse(result);
  }

  Future<List<Map<String, dynamic>>> _listCatalog(
    String field,
    String label,
    Duration timeout, {
    String identity = 'name',
    bool Function()? current,
  }) async {
    final origin = _connection;
    final elapsed = Stopwatch()..start();
    final all = <Map<String, dynamic>>[],
        seen = <String>{},
        cursors = <String>{};
    var remoteCatalogBudget = 8 * 1024 * 1024;
    String? cursor;
    do {
      if (origin != _connection) throw StateError('MCP 服务已更换');
      final remaining = timeout - elapsed.elapsed;
      if (remaining <= Duration.zero) {
        throw TimeoutException('读取 MCP $label清单超时');
      }
      final data = _result(
        await sendRequest(
          '$field/list',
          params: {'cursor': ?cursor},
          current: current,
          timeout: remaining < requestTimeout ? remaining : requestTimeout,
        ),
      );
      if (field != 'tools' &&
          protocolVersion == modernVersion &&
          data['resultType'] != 'complete') {
        throw OxMcpProtocolException('服务器未返回完整的$label列表');
      }
      final rows = data[field];
      if (rows is! List) throw OxMcpProtocolException('$label清单格式无效');
      if (origin is _HttpMcpConnection) {
        remoteCatalogBudget -= jsonEncode(rows).length;
        if (remoteCatalogBudget < 0) {
          throw OxMcpProtocolException('远端 MCP $label清单超过大小限制');
        }
      }
      for (final row in rows) {
        if (row is! Map<String, dynamic> ||
            row['name'] is! String ||
            (row['name'] as String).trim().isEmpty ||
            row[identity] is! String ||
            (row[identity] as String).trim().isEmpty ||
            !seen.add(row[identity] as String)) {
          throw OxMcpProtocolException('$label标识无效或重复');
        }
        all.add(row);
      }
      final next = data['nextCursor'];
      if (next != null && (next is! String || !cursors.add(next))) {
        throw OxMcpProtocolException('$label分页游标无效或重复');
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
    OxMcpElicitationHandler? onElicitation,
    void Function()? checkCurrent,
    Future<void>? cancelled,
  }) async {
    final link = _connection;
    if (!supportsTools || link == null) {
      throw const OxMcpProtocolException('该服务器未提供工具能力');
    }
    final generation = _generation, revision = catalogRevision;
    final tool = _McpToolCall(
      legacyVersion: link.modern ? null : protocolVersion,
      handler: onElicitation,
      cancelled: cancelled,
      validate: () {
        if (generation != _generation || link != _connection) {
          throw const _McpCallEnded();
        }
        checkCurrent?.call();
      },
      validateDeclaration: () {
        if (revision != catalogRevision) throw const _McpCallEnded();
      },
    );
    link.toolCalls.add(tool);
    try {
      tool.check(writing: true);
      final Map<String, dynamic> arguments;
      try {
        arguments = jsonDecode(jsonEncode(args)) as Map<String, dynamic>;
      } catch (_) {
        throw const OxMcpProtocolException('MCP 工具参数格式无效');
      }
      final original = <String, dynamic>{
        'name': name,
        'arguments': arguments,
        if (link.modern)
          '_meta': {
            ..._modernMeta,
            if (onElicitation != null)
              'io.modelcontextprotocol/clientCapabilities':
                  _elicitationCapabilities,
          },
      };
      final result = await _invokeTool(link, tool, original, timeout);
      tool.check();
      return _toolResult(result);
    } finally {
      link.toolCalls.remove(tool);
      tool.end();
    }
  }

  Future<Map<String, dynamic>> _invokeTool(
    _McpConnection link,
    _McpToolCall tool,
    Map<String, dynamic> original,
    Duration timeout,
  ) async {
    var params = original;
    for (var round = 0; ; round++) {
      tool.check(writing: true);
      final reply = await link.request(
        'tools/call',
        params,
        timeout,
        tool: tool,
      );
      tool.check();
      if (reply['result'] case final Map<String, dynamic> raw
          when link.modern && raw['resultType'] == 'input_required') {
        if (tool.handler == null) return _result(reply);
        if (round >= _maxToolContinuations) {
          throw const OxMcpProtocolException('MCP 工具补问轮数超过限制');
        }
        final input = _modernToolInput(raw, tool);
        final questions = input.questions;
        final responses = <String, Map<String, Object?>>{};
        if (questions != null) {
          for (final entry in questions.entries) {
            responses[entry.key] = await tool.answer(entry.value);
          }
        }
        params = {
          ...original,
          if (questions != null) 'inputResponses': responses,
          'requestState': ?input.state,
        };
        continue;
      }
      if (reply['error']
          case {'code': _urlElicitationRequired, 'data': final data}
          when tool.legacyUrl && tool.handler != null) {
        if (round >= _maxToolContinuations) {
          throw const OxMcpProtocolException('MCP 工具补问轮数超过限制');
        }
        for (final request in _requiredLegacyUrls(data, tool)) {
          final answer = await tool.answer(request);
          if (answer['action'] != 'accept') {
            throw const OxMcpProtocolException(
              '用户未继续 MCP 链接补问',
              code: _urlElicitationRequired,
            );
          }
        }
        // 旧版在用户主动确认完成链接操作后使用相同参数重试原请求。
        continue;
      }
      if (reply['error'] case {'code': _urlElicitationRequired}) {
        throw const OxMcpProtocolException(
          'MCP 服务要求链接补问',
          code: _urlElicitationRequired,
        );
      }
      return _result(reply);
    }
  }

  static ({bool isError, String content}) _toolResult(
    Map<String, dynamic> result,
  ) {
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
    supportsTools = supportsPrompts = supportsResources = false;
    protocolVersion = null;
    _authorizationRequired = false;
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

abstract class _McpConnection {
  bool modern = false;
  final toolCalls = <_McpToolCall>{};

  void endToolCalls({bool interactingOnly = false}) {
    for (final tool in toolCalls) {
      if (!interactingOnly || tool.interacting) tool.end();
    }
  }

  void listen({
    required void Function(String method) onListChanged,
    required void Function(String, int?) onEnd,
  });

  Future<Map<String, dynamic>> request(
    String method,
    Map<String, dynamic> params,
    Duration timeout, {
    bool Function()? current,
    _McpToolCall? tool,
  });

  Future<void> initialized(String version, Duration timeout);
  Future<void> close();
}

class _StdioConnection extends _McpConnection {
  _StdioConnection(this.process);
  final Process process;
  final _pending = <int, _StdioMcpRequest>{};
  int _nextId = 0;
  bool ended = false;
  Future<void> _writes = Future.value();
  Future<void>? _exclusiveSlot;
  bool _resourceOnWire = false;
  late void Function(String, int?) _end;

  @override
  void listen({
    required void Function(String method) onListChanged,
    required void Function(String, int?) onEnd,
  }) {
    process.stderr.drain<void>().catchError((Object _) {});
    void end(String reason, int? code) {
      if (ended) return;
      ended = true;
      _failPending(reason);
      endToolCalls();
      onEnd(reason, code);
    }

    _end = end;
    _boundedResourceFrames(process.stdout)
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
                if (method == 'notifications/tools/list_changed' ||
                    method == 'notifications/prompts/list_changed' ||
                    method == 'notifications/resources/list_changed') {
                  onListChanged(method as String);
                }
              } else if (!modern) {
                _handleServerRequest(data).ignore();
              }
              return;
            }
            if (data['id'] is int &&
                (data.containsKey('result') != data.containsKey('error'))) {
              final pending = _pending.remove(data['id']);
              pending?.end();
              pending?.response.complete(data);
            }
          },
          onError: (Object error) {
            end(
              error is OxMcpProtocolException ? error.message : '无法读取 MCP 标准输出',
              null,
            );
          },
          onDone: () {
            end('MCP 服务已关闭输出', null);
          },
        );
    process.exitCode.then((code) => end('MCP 服务已退出（$code）', code));
  }

  // stdio 的响应 ID 可以在 JSON 最后。资源请求独占一个响应窗口，其他 RPC 仍沿用原来的帧大小。
  Stream<List<int>> _boundedResourceFrames(Stream<List<int>> source) async* {
    var length = 0;
    await for (final chunk in source) {
      if (_resourceOnWire) {
        for (final byte in chunk) {
          if (byte == 10 || byte == 13) {
            length = 0;
          } else if (++length > 1024 * 1024) {
            throw const OxMcpProtocolException('资源响应超过 1 MiB，连接已关闭');
          }
        }
      } else {
        length = 0;
      }
      yield chunk;
    }
  }

  Future<void> write(
    Map<String, dynamic> packet, {
    void Function()? checkCurrent,
  }) {
    final output = _writes.then((_) async {
      if (ended) throw StateError('MCP 服务已断开');
      final line = jsonEncode(packet);
      checkCurrent?.call();
      process.stdin.writeln(line);
      await process.stdin.flush();
    });
    _writes = output.catchError((Object _) {});
    return output;
  }

  @override
  Future<void> initialized(String version, Duration timeout) =>
      write({'jsonrpc': '2.0', 'method': 'notifications/initialized'});

  @override
  Future<Map<String, dynamic>> request(
    String method,
    Map<String, dynamic> params,
    Duration timeout, {
    bool Function()? current,
    _McpToolCall? tool,
  }) async {
    final elapsed = Stopwatch()..start();
    Duration remaining() {
      final left = timeout - elapsed.elapsed;
      if (left <= Duration.zero) throw TimeoutException('MCP 请求超时（$method）');
      return left;
    }

    Future<T> within<T>(Future<T> future) {
      final bounded = future.timeout(remaining());
      return tool?.untilEnded(bounded) ?? bounded;
    }

    while (_exclusiveSlot != null) {
      await within(_exclusiveSlot!);
    }
    final resource = method == 'resources/list' || method == 'resources/read';
    if (!resource && tool?.legacyInteractive != true) {
      return _send(method, params, remaining(), tool: tool);
    }
    // 旧 stdio 补问没有原客户端请求 ID，待此前请求结束后独占这一段交互。
    final slot = Completer<void>();
    _exclusiveSlot = slot.future;
    try {
      final earlier = [..._pending.values];
      if (earlier.isNotEmpty) {
        await within(
          Future.wait(earlier.map((pending) => pending.finished.future)),
        );
      }
      if (current?.call() == false) throw StateError('资源选择已更改');
      final left = remaining();
      _resourceOnWire = resource;
      try {
        return await _send(method, params, left, tool: tool, current: current);
      } on TimeoutException {
        // 超时后仍可能收到大帧。关闭这一代连接，避免把迟到的内容当成下一轮 RPC。
        if (resource) _end('读取资源超时，连接已关闭', null);
        rethrow;
      }
    } finally {
      _resourceOnWire = false;
      _exclusiveSlot = null;
      slot.complete();
    }
  }

  Future<Map<String, dynamic>> _send(
    String method,
    Map<String, dynamic> params,
    Duration timeout, {
    _McpToolCall? tool,
    bool Function()? current,
  }) async {
    if (ended) throw StateError('MCP 服务已断开');
    tool?.check();
    final id = ++_nextId;
    final pending = _StdioMcpRequest(tool);
    _pending[id] = pending;
    final notifyCancel =
        !modern && method != 'server/discover' && method != 'initialize';
    pending.deadline = _McpNetworkDeadline(
      timeout,
      () => _failRequest(
        id,
        pending,
        TimeoutException('MCP 请求超时（$method）'),
        cancelled: notifyCancel,
      ),
    );
    write(
      {
        'jsonrpc': '2.0',
        'id': id,
        'method': method,
        if (params.isNotEmpty) 'params': params,
      },
      checkCurrent: () {
        if (_pending[id] != pending) throw const _McpCallEnded();
        tool?.check(writing: true);
        if (current?.call() == false) throw StateError('资源选择已更改');
        pending.sent = true;
      },
    ).catchError((Object error) => _failRequest(id, pending, error)).ignore();
    try {
      final reply = pending.response.future;
      return await (tool?.untilEnded(reply) ?? reply);
    } on _McpCallEnded catch (error) {
      _failRequest(id, pending, error, cancelled: notifyCancel);
      rethrow;
    }
  }

  Future<void> _handleServerRequest(Map<String, dynamic> packet) async {
    final serverId = packet['id'];
    if (!_validMcpServerId(serverId)) return;
    final method = packet['method'];
    if (method == 'ping') {
      await write(_legacyServerReply(serverId!, result: const {}));
      return;
    }
    final entry = _pending.length == 1 ? _pending.entries.single : null;
    final rpc = entry?.value;
    final tool = rpc?.tool;
    if (method != 'elicitation/create' ||
        rpc?.sent != true ||
        tool?.legacyInteractive != true) {
      await write(_legacyServerReply(serverId!));
      return;
    }
    final request = rpc!;
    final id = entry!.key;
    if (request.promptIds.contains(serverId)) return;
    if (request.awaitingInput ||
        request.promptIds.length >= _maxToolElicitations) {
      await write(_legacyServerReply(serverId!, code: -32602));
      return;
    }
    void checkOrigin() {
      if (ended || _pending[id] != request) throw const _McpCallEnded();
    }

    request.promptIds.add(serverId!);
    request.awaitingInput = true;
    try {
      final answer = await _answerLegacyRequest(
        packet,
        tool,
        request.deadline,
        checkOrigin: checkOrigin,
        originEnded: request.finished.future,
      );
      await write(
        answer,
        checkCurrent: () {
          checkOrigin();
          tool!.check(writing: true);
        },
      );
    } catch (error) {
      _failRequest(id, request, error, cancelled: true);
    } finally {
      request.awaitingInput = false;
    }
  }

  void _failRequest(
    int id,
    _StdioMcpRequest rpc,
    Object error, {
    bool cancelled = false,
  }) {
    if (_pending[id] != rpc) return;
    _pending.remove(id);
    rpc.end();
    rpc.response.completeError(error);
    if (!cancelled || !rpc.sent || ended) return;
    if (rpc.tool?.legacyInteractive == true) {
      // 中止后无法证明晚到的旧版 stdio 补问属于哪次调用。
      _end('MCP 交互已中止，旧连接已结束', null);
      return;
    }
    write({
      'jsonrpc': '2.0',
      'method': 'notifications/cancelled',
      'params': {'requestId': id},
    }).ignore();
  }

  void _failPending(String message) {
    for (final request in _pending.values) {
      request.end();
      request.response.completeError(StateError(message));
    }
    _pending.clear();
  }

  Future<void>? _closing;
  @override
  Future<void> close() => _closing ??= _close();

  Future<void> _close() async {
    ended = true;
    _failPending('MCP 服务已停止');
    endToolCalls();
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

class _StdioMcpRequest {
  _StdioMcpRequest(this.tool);

  final _McpToolCall? tool;
  final response = Completer<Map<String, dynamic>>();
  final finished = Completer<void>();
  final promptIds = <Object>{};
  late final _McpNetworkDeadline deadline;
  bool sent = false, awaitingInput = false;

  void end() {
    deadline.close();
    finished.complete();
  }
}
