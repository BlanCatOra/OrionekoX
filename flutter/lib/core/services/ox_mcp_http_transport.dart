part of 'ox_mcp_process_service.dart';

typedef _McpParameterHeader = ({String name, String type, List<String> path});

class _HttpMcpConnection extends _McpConnection {
  _HttpMcpConnection(this.endpoint, this.headers);

  static const _versionHeader = 'mcp-protocol-version';
  static const _sessionHeader = 'mcp-session-id';
  static const _responseLimit = 4 * 1024 * 1024;
  static const _resourceLimit = 1024 * 1024;
  static const _errorLimit = 64 * 1024;
  static const _cleanupTimeout = Duration(milliseconds: 500);
  static const _modernErrors = {-32020, -32021, -32022};
  static final _visibleAscii = RegExp(r'^[\x21-\x7e]+$');
  static final _headerText = RegExp(r'^[\x09\x20-\x7e]*$');
  static final _headerName = RegExp(r"^[a-zA-Z0-9!#$%&'*+.^_`|~-]+$");

  final Uri endpoint;
  final Map<String, String> headers;
  final _inFlight = <HttpClient, Completer<Never>>{};
  final _toolHeaders = <String, List<_McpParameterHeader>>{};
  int _nextId = 0;
  String? _legacyVersion, _session;
  bool _closed = false, authorizationRequired = false;
  Future<void>? _closing;
  late void Function(String) _onListChanged;
  late void Function(String, int?) _onEnd;

  @override
  void listen({
    required void Function(String) onListChanged,
    required void Function(String, int?) onEnd,
  }) {
    _onListChanged = onListChanged;
    _onEnd = onEnd;
  }

  @override
  Future<Map<String, dynamic>> request(
    String method,
    Map<String, dynamic> params,
    Duration timeout, {
    bool Function()? current,
  }) async {
    final id = ++_nextId;
    final probing =
        _legacyVersion == null && !modern && method == 'server/discover';
    final reply = (await _post(
      {
        'jsonrpc': '2.0',
        'id': id,
        'method': method,
        if (params.isNotEmpty) 'params': params,
      },
      timeout,
      responseId: id,
      probing: probing,
      current: current,
    ))!;
    if (reply['error'] case {'code': final int code}
        when probing && (code == -32020 || code == -32021)) {
      throw OxMcpProtocolException(_rpcErrorMessage(code), code: code);
    }
    return reply;
  }

  @override
  Future<void> initialized(String version, Duration timeout) async {
    _legacyVersion = version;
    await _post({
      'jsonrpc': '2.0',
      'method': 'notifications/initialized',
    }, timeout);
  }

  HttpClient _client(Duration timeout) {
    final client = HttpClient()..connectionTimeout = timeout;
    final host = endpoint.host;
    if (host == 'localhost' ||
        InternetAddress.tryParse(host)?.isLoopback == true) {
      client.findProxy = (_) => 'DIRECT';
    }
    return client;
  }

  void _setHeaders(HttpClientRequest request, {required bool modernRequest}) {
    request.followRedirects = false;
    request.persistentConnection = false;
    headers.forEach(request.headers.set);
    request.headers.set(
      HttpHeaders.acceptHeader,
      'application/json, text/event-stream',
    );
    if (modernRequest) {
      request.headers.set(_versionHeader, OxMcpProcessService.modernVersion);
    } else {
      if (_legacyVersion case final version?) {
        request.headers.set(_versionHeader, version);
      }
      if (_session case final session?) {
        request.headers.set(_sessionHeader, session);
      }
    }
  }

  Future<Map<String, dynamic>?> _post(
    Map<String, dynamic> packet,
    Duration timeout, {
    int? responseId,
    bool probing = false,
    bool Function()? current,
  }) async {
    if (_closed) throw const OxMcpProtocolException('远端 MCP 连接已停止');
    if (current?.call() == false) {
      throw const OxMcpProtocolException('MCP 资源选择已更改');
    }
    final client = _client(timeout);
    final cancelled = Completer<Never>();
    _inFlight[client] = cancelled;
    void checkCurrent([bool checkSelection = true]) {
      if (_closed || !_inFlight.containsKey(client)) {
        throw const OxMcpProtocolException('远端 MCP 请求已结束');
      }
      if (checkSelection && current?.call() == false) {
        throw const OxMcpProtocolException('MCP 资源选择已更改');
      }
    }

    try {
      return await Future.any<Map<String, dynamic>?>([
        _exchange(client, packet, timeout, responseId, probing, checkCurrent),
        cancelled.future,
      ]).timeout(timeout);
    } on TimeoutException {
      if (!_closed && _legacyVersion != null && responseId != null) {
        _post({
          'jsonrpc': '2.0',
          'method': 'notifications/cancelled',
          'params': {'requestId': responseId},
        }, _cleanupTimeout).ignore();
      }
      throw TimeoutException('远端 MCP 请求超时');
    } on OxMcpProtocolException {
      rethrow;
    } on FormatException {
      throw const OxMcpProtocolException('远端 MCP 响应格式无效');
    } catch (_) {
      throw const OxMcpProtocolException('无法与远端 MCP 服务通信');
    } finally {
      _inFlight.remove(client);
      client.close(force: true);
    }
  }

  Future<Map<String, dynamic>?> _exchange(
    HttpClient client,
    Map<String, dynamic> packet,
    Duration timeout,
    int? responseId,
    bool probing,
    void Function([bool]) checkCurrent,
  ) async {
    final method = packet['method'];
    final params = packet['params'];
    final modernRequest = modern || probing;
    final request = await client.postUrl(endpoint);
    checkCurrent();
    _setHeaders(request, modernRequest: modernRequest);
    request.headers.contentType = ContentType.json;
    if (modernRequest && method is String) {
      request.headers.set('mcp-method', method);
      final key = switch (method) {
        'tools/call' || 'prompts/get' => 'name',
        'resources/read' => 'uri',
        _ => null,
      };
      if (key != null) {
        final name = params is Map ? params[key] : null;
        if (name is! String || name.isEmpty) {
          throw const OxMcpProtocolException('MCP 请求缺少目标名称');
        }
        request.headers.set('mcp-name', _encodeHeader(name));
        if (method == 'tools/call' && params is Map) {
          _applyToolHeaders(request, name, params['arguments']);
        }
      }
    }
    final bytes = utf8.encode(jsonEncode(packet));
    request.contentLength = bytes.length;
    request.add(bytes);
    final response = await request.close();
    checkCurrent(false);
    final status = response.statusCode;
    if (status == HttpStatus.unauthorized || status == HttpStatus.forbidden) {
      authorizationRequired =
          status == HttpStatus.unauthorized ||
          response.headers[HttpHeaders.wwwAuthenticateHeader]?.isNotEmpty ==
              true;
      _invalidate(
        authorizationRequired
            ? '远端 MCP 服务需要授权（HTTP $status）'
            : '远端 MCP 服务拒绝访问（HTTP $status）',
      );
    }
    if (status == HttpStatus.notFound && _session != null) {
      _invalidate('远端 MCP 会话已过期，请重新连接');
    }
    checkCurrent();
    if (status >= 300 && status < 400) {
      throw OxMcpProtocolException('远端 MCP 端点返回重定向（HTTP $status）');
    }
    if (responseId == null && status == HttpStatus.accepted) return null;

    final mime = response.headers.contentType?.mimeType.toLowerCase();
    if (responseId == null || status < 200 || status >= 300) {
      if (responseId != null && status >= 400) {
        final remoteError = mime == 'application/json'
            ? await _readError(response, responseId, probing: probing)
            : null;
        checkCurrent();
        if (remoteError != null) return remoteError;
        if (probing && const {400, 404, 405}.contains(status)) {
          return _rpcError(responseId, -32601);
        }
      }
      throw OxMcpProtocolException('远端 MCP 请求失败（HTTP $status）');
    }

    final limit = method == 'resources/read' || method == 'resources/list'
        ? _resourceLimit
        : _responseLimit;
    final Map<String, dynamic> reply;
    if (mime == 'application/json') {
      reply = _checkedResponse(await _readJson(response, limit), responseId);
    } else if (mime == 'text/event-stream') {
      reply = await _readEvents(
        response,
        responseId,
        limit,
        modernRequest,
        timeout,
        checkCurrent,
      );
    } else {
      throw const OxMcpProtocolException('远端 MCP 响应的内容类型不受支持');
    }
    checkCurrent();
    if (method == 'initialize' && reply.containsKey('result')) {
      final sessions = response.headers[_sessionHeader];
      if (sessions != null) {
        if (sessions.length != 1 || !_visibleAscii.hasMatch(sessions.single)) {
          throw const OxMcpProtocolException('远端 MCP 会话标识格式无效');
        }
        _session = sessions.single;
      }
    }
    return reply;
  }

  static String _encodeHeader(String value) {
    if (value.trim() == value &&
        _headerText.hasMatch(value) &&
        !(value.startsWith('=?base64?') && value.endsWith('?='))) {
      return value;
    }
    return '=?base64?${base64.encode(utf8.encode(value))}?=';
  }

  List<Map<String, dynamic>> acceptToolCatalog(
    List<Map<String, dynamic>> tools,
  ) {
    final accepted = <Map<String, dynamic>>[];
    _toolHeaders.clear();
    for (final tool in tools) {
      final fields = _readToolHeaderSchema(tool['inputSchema']);
      if (fields == null) continue;
      _toolHeaders[tool['name'] as String] = fields;
      accepted.add(tool);
    }
    return accepted;
  }

  static List<_McpParameterHeader>? _readToolHeaderSchema(Object? schema) {
    final found = <_McpParameterHeader>[];
    final names = <String>{};
    final pending = <({Object? value, List<String>? path, bool properties})>[
      (value: schema, path: const [], properties: false),
    ];
    while (pending.isNotEmpty) {
      final (value: node, :path, :properties) = pending.removeLast();
      if (node is List) {
        for (final value in node) {
          pending.add((value: value, path: null, properties: false));
        }
        continue;
      }
      if (node is! Map<String, dynamic>) continue;
      if (!properties && node.containsKey('x-mcp-header')) {
        final name = node['x-mcp-header'];
        final type = node['type'];
        if (path == null ||
            path.isEmpty ||
            name is! String ||
            !_headerName.hasMatch(name) ||
            !names.add(name.toLowerCase()) ||
            type is! String ||
            !const {'string', 'integer', 'boolean'}.contains(type)) {
          return null;
        }
        found.add((name: 'mcp-param-$name', type: type, path: path));
      }
      for (final entry in node.entries) {
        if (entry.value is! Map && entry.value is! List) continue;
        final isProperties = !properties && entry.key == 'properties';
        pending.add((
          value: entry.value,
          path: isProperties
              ? path
              : properties && path != null && path.length < 64
              ? [...path, entry.key]
              : null,
          properties: isProperties,
        ));
      }
    }
    return found;
  }

  void _applyToolHeaders(HttpClientRequest request, String tool, Object? args) {
    for (final field in _toolHeaders[tool] ?? const <_McpParameterHeader>[]) {
      Object? value = args;
      for (final property in field.path) {
        value = value is Map ? value[property] : null;
      }
      if (value == null) continue;
      final encoded = switch ((field.type, value)) {
        ('string', final String text) => _encodeHeader(text),
        ('boolean', final bool boolean) => boolean.toString(),
        ('integer', final num number)
            when number >= -9007199254740991 &&
                number <= 9007199254740991 &&
                number.toInt() == number =>
          number.toInt().toString(),
        _ => throw const OxMcpProtocolException('MCP 工具的请求头参数值无效'),
      };
      request.headers.set(field.name, encoded);
    }
  }

  static Future<Object?> _readJson(
    HttpClientResponse response,
    int limit,
  ) async {
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in _boundedBody(response, limit)) {
      bytes.add(chunk);
    }
    return jsonDecode(utf8.decode(bytes.takeBytes()));
  }

  static Future<Map<String, dynamic>?> _readError(
    HttpClientResponse response,
    int id, {
    required bool probing,
  }) async {
    final Object? packet;
    try {
      packet = await _readJson(response, _errorLimit);
    } on FormatException {
      return null;
    }
    if (packet is! Map<String, dynamic> ||
        packet['jsonrpc'] != '2.0' ||
        packet['error'] is! Map) {
      return null;
    }
    if (probing) {
      // 握手前的通用 HTTP 拒绝只用于判断是否尝试旧协议。
      final code = packet['error']['code'];
      if (code is! int || !_modernErrors.contains(code)) return null;
      if (packet['id'] == null) {
        throw OxMcpProtocolException(_rpcErrorMessage(code), code: code);
      }
    }
    return _checkedResponse(packet, id);
  }

  Future<Map<String, dynamic>> _readEvents(
    HttpClientResponse response,
    int id,
    int limit,
    bool modernRequest,
    Duration timeout,
    void Function() checkCurrent,
  ) async {
    final data = StringBuffer();
    await for (final line in _boundedBody(
      response,
      limit,
    ).transform(utf8.decoder).transform(const LineSplitter())) {
      checkCurrent();
      if (line.isEmpty) {
        final body = data.toString();
        data.clear();
        if (body.trim().isEmpty) continue;
        final packet = jsonDecode(body);
        if (packet case {'jsonrpc': '2.0', 'method': final String method}) {
          if (!packet.containsKey('id')) {
            if (method == 'notifications/tools/list_changed') {
              _toolHeaders.clear();
            }
            _onListChanged(method);
          } else if (modernRequest) {
            throw const OxMcpProtocolException('远端 MCP 发送了不支持的服务器请求');
          } else {
            final serverId = packet['id'];
            if (serverId is! int && serverId is! String) {
              throw const OxMcpProtocolException('远端 MCP 请求编号无效');
            }
            await _post(
              {
                'jsonrpc': '2.0',
                'id': serverId,
                if (method == 'ping')
                  'result': <String, dynamic>{}
                else
                  'error': {'code': -32601, 'message': 'Method not supported'},
              },
              timeout,
              current: () {
                checkCurrent();
                return true;
              },
            );
          }
          continue;
        }
        return _checkedResponse(packet, id);
      }
      if (line.startsWith('data:')) {
        final prefix = line.startsWith('data: ') ? 6 : 5;
        data.writeln(line.substring(prefix));
      } else if (line == 'data') {
        data.writeln();
      }
    }
    throw const OxMcpProtocolException('远端 MCP 事件流结束，未收到请求结果');
  }

  static Stream<List<int>> _boundedBody(
    HttpClientResponse response,
    int limit,
  ) async* {
    if (response.contentLength > limit) {
      throw const OxMcpProtocolException('远端 MCP 响应超过大小限制');
    }
    var total = 0;
    await for (final chunk in response) {
      total += chunk.length;
      if (total > limit) {
        throw const OxMcpProtocolException('远端 MCP 响应超过大小限制');
      }
      yield chunk;
    }
  }

  static Map<String, dynamic> _checkedResponse(Object? packet, int id) {
    if (packet is! Map<String, dynamic> ||
        packet['jsonrpc'] != '2.0' ||
        packet.containsKey('method') ||
        packet.containsKey('result') == packet.containsKey('error')) {
      throw const OxMcpProtocolException('远端 MCP 响应格式无效');
    }
    if (packet['id'] is! int || packet['id'] != id) {
      throw const OxMcpProtocolException('远端 MCP 响应与请求编号不匹配');
    }
    if (packet.containsKey('error')) {
      if (packet['error'] case {'code': final int code, 'message': String _}) {
        return _rpcError(id, code);
      }
      throw const OxMcpProtocolException('远端 MCP 错误响应格式无效');
    }
    return packet;
  }

  static Map<String, dynamic> _rpcError(int id, int code) => {
    'jsonrpc': '2.0',
    'id': id,
    'error': {'code': code, 'message': _rpcErrorMessage(code)},
  };

  static String _rpcErrorMessage(int code) => switch (code) {
    -32601 => '远端 MCP 服务未提供此方法',
    -32020 => '远端 MCP 服务拒绝请求头',
    -32021 => '远端 MCP 服务要求额外的客户端能力',
    -32022 => '远端 MCP 服务不支持此协议版本',
    _ => '远端 MCP 服务返回错误',
  };

  Never _invalidate(String message) {
    final failure = OxMcpProtocolException(message);
    _terminate(failure);
    _onEnd(message, null);
    throw failure;
  }

  void _terminate(OxMcpProtocolException failure) {
    _closed = true;
    final active = _inFlight.entries.toList();
    _inFlight.clear();
    for (final entry in active) {
      entry.value.completeError(failure);
      entry.key.close(force: true);
    }
  }

  @override
  Future<void> close() => _closing ??= _close();

  Future<void> _close() async {
    if (_closed) return;
    _terminate(const OxMcpProtocolException('远端 MCP 连接已停止'));
    if (_session == null || _legacyVersion == null) return;
    final client = _client(_cleanupTimeout);
    try {
      await (() async {
        final request = await client.deleteUrl(endpoint);
        _setHeaders(request, modernRequest: false);
        await request.close();
      })().timeout(_cleanupTimeout);
    } catch (_) {
      // 服务器会在会话过期后释放剩余状态。
    } finally {
      client.close(force: true);
    }
  }
}
