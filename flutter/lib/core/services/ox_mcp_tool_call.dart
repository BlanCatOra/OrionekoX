part of 'ox_mcp_process_service.dart';

const _elicitationCapabilities = {
  'elicitation': {'form': <String, Object?>{}, 'url': <String, Object?>{}},
};
const _urlElicitationRequired = -32042;
const _maxToolContinuations = 8;
const _maxToolElicitations = 12;
const _maxRequestStateBytes = 64 * 1024;

class _McpCallEnded extends OxMcpProtocolException {
  const _McpCallEnded() : super('MCP 工具调用已结束');
}

class _McpUserTimeout extends TimeoutException {
  _McpUserTimeout() : super('MCP 补问等待超时');
}

/// 用户答复、续轮参数和取消信号均属于一次工具调用。
class _McpToolCall {
  _McpToolCall({
    required this.legacyVersion,
    required this.handler,
    required this._validate,
    required this._validateDeclaration,
    Future<void>? cancelled,
  }) {
    cancelled?.then<void>((_) => end(), onError: (Object _) => end());
  }

  final String? legacyVersion;
  final OxMcpElicitationHandler? handler;
  final void Function() _validate;
  final void Function() _validateDeclaration;
  final _ended = Completer<void>();
  final _userTime = Stopwatch();
  int _questions = 0;

  bool get legacyUrl => legacyVersion == '2025-11-25';
  bool get legacyInteractive =>
      handler != null && (legacyUrl || legacyVersion == '2025-06-18');
  bool get interacting => _questions > 0;

  void check({bool writing = false}) {
    if (_ended.isCompleted) throw const _McpCallEnded();
    _validate();
    if (writing || interacting) _validateDeclaration();
  }

  void end() {
    if (!_ended.isCompleted) _ended.complete();
  }

  Future<T> untilEnded<T>(Future<T> work) => Future.any<T>([
    work,
    _ended.future.then<T>((_) => throw const _McpCallEnded()),
  ]);

  void checkQuestionCount(int count) {
    if (count > _maxToolElicitations - _questions) {
      throw const OxMcpProtocolException('MCP 工具补问次数超过限制');
    }
  }

  Future<Map<String, Object?>> answer(
    OxMcpElicitation request, {
    void Function()? checkOrigin,
    Future<void>? originEnded,
  }) async {
    void current() {
      check(writing: true);
      checkOrigin?.call();
    }

    current();
    final ask = handler;
    if (ask == null) {
      throw const OxMcpProtocolException('请在当前聊天中处理 MCP 工具补问');
    }
    checkQuestionCount(1);
    if (_userTime.isRunning) {
      throw const OxMcpProtocolException('上一项 MCP 补问仍在处理');
    }
    _questions++;
    final remaining = const Duration(minutes: 10) - _userTime.elapsed;
    _userTime.start();
    try {
      if (remaining <= Duration.zero) throw _McpUserTimeout();
      final answer = Future.sync(() => ask(request, current))
          .timeout(remaining);
      final response = await untilEnded(
        originEnded == null
            ? answer
            : Future.any([
                answer,
                originEnded.then<OxMcpElicitationResponse>(
                  (_) => throw const _McpCallEnded(),
                ),
              ]),
      );
      current();
      return response.toWire(request);
    } on TimeoutException {
      throw _McpUserTimeout();
    } on _McpCallEnded {
      rethrow;
    } catch (_) {
      current();
      throw const OxMcpProtocolException('未能提交 MCP 补问答复');
    } finally {
      _userTime.stop();
    }
  }
}

class _McpNetworkDeadline {
  _McpNetworkDeadline(this.budget, this.onTimeout) {
    resume();
  }

  final Duration budget;
  final void Function() onTimeout;
  final _elapsed = Stopwatch();
  Timer? _timer;
  bool _closed = false;

  void pause() {
    _timer?.cancel();
    _elapsed.stop();
  }

  void resume() {
    if (_closed) return;
    _elapsed.start();
    _timer = Timer(budget - _elapsed.elapsed, onTimeout);
  }

  void close() {
    _closed = true;
    pause();
  }
}

typedef _McpToolInput = ({
  Map<String, OxMcpElicitation>? questions,
  String? state,
});

_McpToolInput _modernToolInput(Map<String, dynamic> result, _McpToolCall call) {
  final raw = result['inputRequests'];
  final state = result['requestState'];
  if (((raw == null || (raw is Map && raw.isEmpty)) && state == null) ||
      (result.containsKey('inputRequests') && raw is! Map<String, dynamic>) ||
      (result.containsKey('requestState') &&
          (state is! String ||
              state.length > _maxRequestStateBytes ||
              utf8.encode(state).length > _maxRequestStateBytes))) {
    throw const OxMcpProtocolException('MCP 工具补问格式无效');
  }
  Map<String, OxMcpElicitation>? questions;
  if (raw is Map<String, dynamic>) {
    call.checkQuestionCount(raw.length);
    questions = {};
    for (final MapEntry(key: id, :value) in raw.entries) {
      if (id.isEmpty ||
          id.length > 256 ||
          value is! Map ||
          value['method'] != 'elicitation/create') {
        throw const OxMcpProtocolException('MCP 工具提出了不支持的补问');
      }
      questions[id] = _parseElicitation(value['params']);
    }
  }
  return (questions: questions, state: state as String?);
}

OxMcpElicitation _parseElicitation(Object? raw, {bool legacy = false}) {
  try {
    return OxMcpElicitation.fromParams(raw, requireElicitationId: legacy);
  } on FormatException {
    throw const OxMcpProtocolException('MCP 工具补问格式无效');
  }
}

List<OxMcpElicitation> _requiredLegacyUrls(Object? data, _McpToolCall call) {
  final entries = data is Map ? data['elicitations'] : null;
  if (entries is! List || entries.isEmpty) {
    throw const OxMcpProtocolException('MCP 链接补问格式无效');
  }
  call.checkQuestionCount(entries.length);
  final ids = <String?>{};
  return [
    for (final entry in entries)
      switch (_parseElicitation(entry, legacy: true)) {
        final request
            when request.mode == OxMcpElicitationMode.url &&
                ids.add(request.elicitationId) =>
          request,
        _ => throw const OxMcpProtocolException('MCP 链接补问格式无效'),
      },
  ];
}

Map<String, dynamic> _legacyServerReply(
  Object id, {
  Map<String, Object?>? result,
  int code = -32601,
}) => {
  'jsonrpc': '2.0',
  'id': id,
  if (result != null)
    'result': result
  else
    'error': {
      'code': code,
      'message': code == -32602 ? 'Invalid params' : 'Method not supported',
    },
};

bool _validMcpServerId(Object? id) =>
    id is int || (id is String && id.isNotEmpty && id.length <= 256);

Future<Map<String, dynamic>> _answerLegacyRequest(
  Map<String, dynamic> packet,
  _McpToolCall? call,
  _McpNetworkDeadline deadline, {
  void Function()? checkOrigin,
  Future<void>? originEnded,
}) async {
  final id = packet['id'];
  if (!_validMcpServerId(id)) {
    throw const OxMcpProtocolException('MCP 服务器请求编号无效');
  }
  final method = packet['method'];
  if (method == 'ping') return _legacyServerReply(id!, result: const {});
  if (method != 'elicitation/create' || call?.legacyInteractive != true) {
    return _legacyServerReply(id!);
  }
  final OxMcpElicitation request;
  try {
    request = _parseElicitation(packet['params'], legacy: true);
  } on OxMcpProtocolException {
    return _legacyServerReply(id!, code: -32602);
  }
  final active = call!;
  if (request.mode == OxMcpElicitationMode.url && !active.legacyUrl) {
    return _legacyServerReply(id!, code: -32602);
  }
  deadline.pause();
  try {
    return _legacyServerReply(
      id!,
      result: await active.answer(
        request,
        checkOrigin: checkOrigin,
        originEnded: originEnded,
      ),
    );
  } finally {
    deadline.resume();
  }
}
