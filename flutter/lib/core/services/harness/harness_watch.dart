part of 'harness_transport.dart';

typedef OxWatchCode = ({String code, DateTime expiresAt});

enum OxWatchEventKind {
  text,
  thinking,
  toolCall,
  toolResult,
  permission,
  permissionResolved,
  done,
  error,
  update,
}

class OxWatchEvent {
  const OxWatchEvent(
    this.seq,
    this.kind, {
    this.text = '',
    this.name = '',
    this.failed = false,
  });

  final int seq;
  final OxWatchEventKind kind;
  final String text, name;
  final bool failed;

  bool get terminal =>
      kind == OxWatchEventKind.done || kind == OxWatchEventKind.error;

  static final _publicToolName = RegExp(
    r'^[\p{L}\p{N}_][\p{L}\p{N}_.:-]{0,95}$',
    unicode: true,
  );

  static OxWatchEvent decode(List<int> line, {String? bridge}) {
    final Object? raw;
    try {
      raw = utf8.decoder.fuse(json.decoder).convert(line);
    } on FormatException {
      throw const OxWatchException('主机返回的观看记录无法读取。');
    }
    final sequence = raw is Map ? raw[bridge == null ? 'seq' : 'event_seq'] : null;
    if (raw is! Map ||
        sequence is! int ||
        sequence < 1 ||
        (bridge != null && raw['session_id'] != bridge) ||
        raw['type'] is! String) {
      throw const OxWatchException('主机返回的观看记录缺少有效序号或类型。');
    }
    final kind = switch (raw['type']) {
      'text' || 'delta' => OxWatchEventKind.text,
      'thinking' => OxWatchEventKind.thinking,
      'tool_call' => OxWatchEventKind.toolCall,
      'tool_result' => OxWatchEventKind.toolResult,
      'permission' || 'permission_request' => OxWatchEventKind.permission,
      'permission_resolved' => OxWatchEventKind.permissionResolved,
      'done' => OxWatchEventKind.done,
      'error' => OxWatchEventKind.error,
      _ => OxWatchEventKind.update,
    };
    final carriesText =
        kind == OxWatchEventKind.text ||
        kind == OxWatchEventKind.thinking ||
        kind == OxWatchEventKind.done;
    final tool =
        kind == OxWatchEventKind.toolCall ||
        kind == OxWatchEventKind.toolResult;
    return OxWatchEvent(
      sequence,
      kind,
      text: carriesText && raw['text'] is String ? raw['text'] as String : '',
      name:
          tool &&
              raw['name'] is String &&
              _publicToolName.hasMatch(raw['name'] as String)
          ? raw['name'] as String
          : '',
      failed: kind == OxWatchEventKind.toolResult &&
          raw[bridge == null ? 'failed' : 'is_error'] == true,
    );
  }
}

class OxWatchException implements Exception {
  const OxWatchException(this.message, {this.expired = false});
  final bool expired;
  final String message;
  @override
  String toString() => message;
}

extension OxWatchTransport on OxHarnessTransport {
  void _checkWatchConfig(OxHarnessConnectionConfig config, {bool source = false}) {
    if (source && config.usesDesktop && config.isConfigured) return;
    final uri = Uri.tryParse(config.normalizedEndpoint);
    if (!config.isConfigured ||
        config.usesManagedHost ||
        uri == null ||
        !{'http', 'https'}.contains(uri.scheme) ||
        uri.host.isEmpty ||
        uri.authority.contains('@') ||
        uri.hasFragment ||
        uri.hasQuery) {
      throw const OxWatchException('请先为 Agent 配置远端 Host。');
    }
  }

  Future<void> _checkWatchStatus(
    HttpClientResponse response, {
    required bool source,
    OxHarnessCall? call,
  }) async {
    final status = response.statusCode;
    if (status == 200) return;
    if (status == 404) {
      final body = BytesBuilder(copy: false);
      await _readStream(
        response,
        const Duration(seconds: 3),
        call: call,
        onChunk: (chunk) {
          if (body.length + chunk.length > 4096) return false;
          body.add(chunk);
          return true;
        },
      );
      Object? decoded;
      try {
        decoded = utf8.decoder.fuse(json.decoder).convert(body.takeBytes());
      } on FormatException {
        // 旧版代理也可能返回没有结构化错误码的 404。
      }
      if (decoded case {'error': 'not found'}) {
        throw const OxWatchException('此 Host 尚未提供观看接口，请更新主机。');
      }
      throw OxWatchException(
        source ? '主机已不再保留本轮回复。' : '观看码不存在或已失效，请确认两台设备连接同一主机。',
        expired: true,
      );
    }
    if (!source &&
        (status == 408 || status == 502 || status == 503 || status == 504)) {
      throw HttpException('观看连接暂不可用（HTTP $status）');
    }
    throw OxWatchException(switch (status) {
      401 || 403 => '主机未接受此 Agent 的连接凭据，请检查配对。',
      410 => '观看码已失效，请向源设备获取新码。',
      409 => '主机已移除早期记录，无法完整续看本轮。',
      405 || 501 => '此 Host 不支持观看，请更新主机。',
      429 => '主机的观看人数已满，请稍后再试。',
      _ => '主机暂时无法提供观看服务（HTTP $status）。',
    }, expired: status == 410);
  }

  Future<Map> _manageWatch(
    OxHarnessConnectionConfig config,
    OxHarnessReplay replay,
    String method,
  ) async {
    _checkWatchConfig(config, source: true);
    if (config.usesDesktop && config.memoryBinding != replay.watchSourceBinding) {
      throw const OxWatchException('本轮所属的 Agent 连接已变更。');
    }
    if (!RegExp(r'^[A-Za-z0-9_-]{1,200}$').hasMatch(replay.bridge) ||
        !RegExp(r'^[a-f0-9]{32}$').hasMatch(replay.turn)) {
      throw const OxWatchException('本轮缺少有效的主机标识。');
    }
    final client = HttpClient()..connectionTimeout = connectTimeout;
    try {
      final response = await _open(
        client,
        config,
        '/v1/sessions/${replay.bridge}/turns/${replay.turn}/watch',
        method,
        requestReadTimeout,
        body: method == 'POST' ? {} : null,
        followRedirects: false,
        onConnection: config.usesDesktop
            ? (binding) {
                if (binding != replay.connection) {
                  throw const OxWatchException('本轮所属的本机 Host 已变更。');
                }
              }
            : null,
      );
      await _checkWatchStatus(response, source: true);
      final body = BytesBuilder(copy: false);
      await _readStream(
        response,
        requestReadTimeout,
        onChunk: (bytes) {
          if (body.length + bytes.length > 8192) {
            throw const OxWatchException('主机返回的观看码信息过大。');
          }
          body.add(bytes);
          return true;
        },
      );
      final decoded = utf8.decoder.fuse(json.decoder).convert(body.takeBytes());
      if (decoded is Map) return decoded;
      throw const OxWatchException('主机返回的观看码信息无法读取。');
    } on FormatException {
      throw const OxWatchException('主机返回的观看码信息无法读取。');
    } finally {
      client.close(force: true);
    }
  }

  Future<OxWatchCode> issueWatch(
    OxHarnessConnectionConfig config,
    OxHarnessReplay replay,
  ) async {
    final data = await _manageWatch(config, replay, 'POST');
    if (data case {'code': String code, 'expires_in': int seconds}
        when RegExp(r'^[A-Z2-7]{12}$').hasMatch(code) &&
            seconds >= 0 &&
            seconds <= 600) {
      return (
        code: code,
        expiresAt: DateTime.now().add(Duration(seconds: seconds)),
      );
    }
    throw const OxWatchException('主机返回的观看码或有效期无效。');
  }

  Future<void> revokeWatch(
    OxHarnessConnectionConfig config,
    OxHarnessReplay replay,
  ) async {
    final data = await _manageWatch(config, replay, 'DELETE');
    if (data['ok'] != true) throw const OxWatchException('主机尚未确认撤回观看码。');
  }

  Future<void> readWatch(
    OxHarnessConnectionConfig config, {
    required String code,
    required int after,
    required OxHarnessCall call,
    required void Function() onConnected,
    required void Function(OxWatchEvent) onEvent,
  }) async {
    _checkWatchConfig(config);
    if (after < 0 || !RegExp(r'^[A-Z2-7]{12}$').hasMatch(code)) {
      throw const OxWatchException('请输入 12 位观看码。');
    }
    call.throwIfCancelled();
    final client = HttpClient()..connectionTimeout = connectTimeout;
    try {
      final response = await _open(
        client,
        config,
        '/v1/watch',
        'POST',
        requestReadTimeout,
        body: {'code': code, 'after': after},
        call: call,
        followRedirects: false,
      );
      await _checkWatchStatus(response, source: false, call: call);
      await _readWatchEvents(response, after, call, onConnected, onEvent);
    } finally {
      client.close(force: true);
    }
  }

  Future<void> readLocalHandoffReply(
    OxHarnessConnectionConfig config, {
    required String bridge,
    required String native,
    required String turn,
    required int after,
    required OxHarnessCall call,
    required void Function() onConnected,
    required void Function(OxWatchEvent) onEvent,
  }) async {
    if (!config.usesDesktop || !RegExp(r'^oxs_[a-f0-9]{16}$').hasMatch(bridge) ||
        !RegExp(r'^[a-f0-9]{32}$').hasMatch(turn) || after < 0) {
      throw const OxWatchException('当前对话缺少有效的本机轮次。');
    }
    String? connection;
    final session = await readSession(
      config, bridge, call: call, verifyContinuation: true,
      onConnection: (value) => connection = value,
    );
    if (native.isEmpty || session?.nativeSession != native) {
      throw const OxWatchException('原主机会话已变更。');
    }
    final client = HttpClient()..connectionTimeout = connectTimeout;
    try {
      final response = await _open(
        client, config, '/v1/sessions/$bridge/turns/$turn?after=$after',
        'GET', requestReadTimeout, call: call, followRedirects: false,
        onConnection: (value) {
          if (connection != value) throw const OxWatchException('本机 Host 已变更。');
        },
      );
      if (response.statusCode == 404 || response.statusCode == 409) {
        throw const OxWatchException('本轮流式记录已过期，可以接收已保存的问答。');
      }
      if (response.statusCode != 200 || response.headers.value('x-ox-turn-id') != turn) {
        throw const OxWatchException('主机未确认该轮回复。');
      }
      await _readWatchEvents(response, after, call, onConnected, onEvent, bridge: bridge);
    } finally {
      client.close(force: true);
    }
  }

  Future<void> _readWatchEvents(
    HttpClientResponse response,
    int after,
    OxHarnessCall call,
    void Function() onConnected,
    void Function(OxWatchEvent) onEvent, {
    String? bridge,
  }) async {
    if (response.headers.contentType?.mimeType != 'application/x-ndjson') {
      throw const OxWatchException('此 Host 未返回观看流，请检查主机版本。');
    }
    onConnected();
    var seen = after;
    var ended = false;
    final line = BytesBuilder(copy: false);
    void append(List<int> chunk, int start, int end) {
      if (line.length + end - start > 8 * 1024 * 1024) {
        throw const OxWatchException('单条观看记录超过显示上限。');
      }
      if (end > start) {
        line.add(
          chunk is Uint8List
              ? Uint8List.sublistView(chunk, start, end)
              : chunk.sublist(start, end),
        );
      }
    }

    void consume() {
      final bytes = line.takeBytes();
      if (bytes.isEmpty || bytes.length == 1 && bytes.first == 13) return;
      final event = OxWatchEvent.decode(bytes, bridge: bridge);
      if (event.seq <= seen) return;
      if (event.seq != seen + 1) {
        throw const OxWatchException('观看记录缺少连续序号，无法完整续看本轮。');
      }
      onEvent(event);
      seen = event.seq;
      ended = event.terminal;
    }

    await _readStream(
      response, turnReadTimeout, call: call,
      onChunk: (bytes) {
        var start = 0;
        for (var i = 0; i < bytes.length; i++) {
          if (bytes[i] != 10) continue;
          append(bytes, start, i);
          consume();
          if (ended) return false;
          start = i + 1;
        }
        append(bytes, start, bytes.length);
        return true;
      },
    );
    // 断开时未换行的半条记录留给下次从 seen 之后重读。
    if (!ended) throw const HttpException('观看连接中断');
  }
}
