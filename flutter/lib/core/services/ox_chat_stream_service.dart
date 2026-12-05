import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:orionekox/core/services/providers/ox_provider_protocol.dart';
import 'package:orionekox/core/services/providers/ox_request_parameters.dart';

/// 单次流式请求的独立取消句柄，避免跨请求共享布尔状态产生竞态。
class OxStreamRequestHandle {
  OxStreamRequestHandle({this.onUsage, this.onResponseBoundary});
  final void Function(String sessionId, OxProviderUsage usage)? onUsage;
  final void Function(String sessionId, OxProviderResponseBoundary boundary)?
  onResponseBoundary;
  HttpClient? client;
  bool cancelled = false;
  bool _retriesCancelled = false;
  Completer<bool>? _retryWait;

  void _cancelRetries() {
    _retriesCancelled = true;
    final wait = _retryWait;
    if (wait != null && !wait.isCompleted) wait.complete(false);
  }

  Future<bool> _waitForRetry(Duration delay) async {
    if (_retriesCancelled) return false;
    final wait = Completer<bool>();
    _retryWait = wait;
    final timer = Timer(delay, () {
      if (!wait.isCompleted) wait.complete(true);
    });
    try {
      return await wait.future && !_retriesCancelled;
    } finally {
      timer.cancel();
      _retryWait = null;
    }
  }

  void cancel() {
    if (cancelled) return;
    cancelled = true;
    _cancelRetries();
    client?.close(force: true);
    client = null;
  }
}

/// 一条工具调用的流式增量。
///
/// 分片协议中首个分片通常携带 `id` 与函数名，后续分片携带索引与参数片段；
/// 整块下发协议可在完成事件中将 [replaceArguments] 置为 true 以完整参数定稿。
class OxStreamToolCallDelta {
  const OxStreamToolCallDelta({
    required this.index,
    this.hasExplicitIndex = true,
    this.id = '',
    this.name = '',
    this.arguments = '',
    this.replaceArguments = false,
  });

  /// 同一条调用在本次响应里的槽位序号。
  final int index;

  /// 服务端事件是否提供显式槽位索引。
  final bool hasExplicitIndex;

  /// 调用标识。
  final String id;

  /// 函数名。
  final String name;

  /// 参数片段或完整参数 JSON 字符串。
  final String arguments;

  /// 为 true 时用 [arguments] 替换已累积片段，避免完成事件重复追加。
  final bool replaceArguments;

  factory OxStreamToolCallDelta.fromProtocolDelta(OxProviderToolCallDelta d) {
    return OxStreamToolCallDelta(
      index: d.index,
      hasExplicitIndex: d.hasExplicitIndex,
      id: d.id,
      name: d.name,
      arguments: d.arguments,
      replaceArguments: d.replaceArguments,
    );
  }

  static OxStreamToolCallDelta fromJson(Map<String, dynamic> json) {
    final fn = json['function'];
    final fnMap = fn is Map ? Map<String, dynamic>.from(fn) : null;
    return OxStreamToolCallDelta(
      index: (json['index'] as num?)?.toInt() ?? 0,
      hasExplicitIndex: true,
      id: json['id'] is String ? json['id'] as String : '',
      name: fnMap?['name'] is String ? fnMap!['name'] as String : '',
      arguments: fnMap?['arguments'] is String
          ? fnMap!['arguments'] as String
          : '',
    );
  }
}

/// 一行 SSE 或单包响应解析出的增量，正文、思考、工具调用、内容块与流内错误分开。
class OxStreamEvent {
  const OxStreamEvent({
    this.text = '',
    this.thinking = '',
    this.toolCalls = const <OxStreamToolCallDelta>[],
    this.contentBlocks = const <OxProviderContentBlockDelta>[],
    this.error = '',
    this.usage,
    this.responseBoundary,
  });

  /// 正文增量。
  final String text;

  /// 思考/推理增量。
  final String thinking;

  /// 工具调用增量。
  final List<OxStreamToolCallDelta> toolCalls;

  /// 内容块增量（含签名区块与块索引）。
  final List<OxProviderContentBlockDelta> contentBlocks;

  /// 流内错误消息。
  final String error;
  final OxProviderUsage? usage;
  final OxProviderResponseBoundary? responseBoundary;

  bool get isEmpty =>
      text.isEmpty &&
      thinking.isEmpty &&
      toolCalls.isEmpty &&
      contentBlocks.isEmpty &&
      error.isEmpty && usage == null && responseBoundary == null;

  factory OxStreamEvent.fromProtocolEvent(OxProviderStreamEvent e) {
    return OxStreamEvent(
      text: e.text,
      thinking: e.thinking,
      toolCalls: <OxStreamToolCallDelta>[
        for (final tc in e.toolCalls)
          OxStreamToolCallDelta.fromProtocolDelta(tc),
      ],
      contentBlocks: e.contentBlocks,
      error: e.error,
      usage: e.usage,
      responseBoundary: e.responseBoundary,
    );
  }
}

/// 成功 HTTP 响应在传输结束时留下的协议结果。请求失败和主动停止仍由原回调分别处理。
enum OxStreamCompletion { completed, limited, interrupted, rejected, toolCall }

enum _ResponseFormat { eventStream, json, html }

typedef _ResponsePayload = ({_ResponseFormat format, String text});

final _htmlPrefix = RegExp(
  r'^<(?:!doctype\s+html\b|html\b|head\b|body\b)',
  caseSensitive: false,
);

bool _eventStreamPrefix(String line) =>
    line.startsWith(':') ||
    const ['data', 'event', 'id', 'retry'].any(
      (field) => line == field || line.startsWith('$field:'),
    );

Stream<_ResponsePayload> _responsePayloads(
  HttpClientResponse response,
  Duration? timeout,
) async* {
  final mime = response.headers.contentType?.mimeType.toLowerCase();
  if (mime == 'text/html' || mime == 'application/xhtml+xml') {
    yield (format: _ResponseFormat.html, text: '');
    return;
  }
  final prefersJson = mime == 'application/json' || (mime?.endsWith('+json') ?? false);
  _ResponseFormat? format;
  final json = StringBuffer();
  final data = <String>[];
  final bytes = timeout == null ? response : response.timeout(timeout);
  final lines = bytes.transform(utf8.decoder).transform(const LineSplitter());
  await for (final line in lines) {
    final field = line.trimLeft();
    if (format == null) {
      if (field.isEmpty) continue;
      if (_htmlPrefix.hasMatch(field)) {
        yield (format: _ResponseFormat.html, text: '');
        return;
      }
      format = prefersJson && !_eventStreamPrefix(field)
          ? _ResponseFormat.json
          : _ResponseFormat.eventStream;
    }
    if (format == _ResponseFormat.json) {
      json.writeln(line);
      continue;
    }
    if (field.isEmpty) {
      if (data.isNotEmpty) {
        yield (format: _ResponseFormat.eventStream, text: data.join('\n'));
        data.clear();
      }
      continue;
    }
    if (field != 'data' && !field.startsWith('data:')) continue;
    var value = field == 'data' ? '' : field.substring(5);
    if (value.startsWith(' ')) value = value.substring(1);
    if (value.trim() == '[DONE]') {
      if (data.isNotEmpty) {
        yield (format: _ResponseFormat.eventStream, text: data.join('\n'));
      }
      yield (format: _ResponseFormat.eventStream, text: '[DONE]');
      return;
    }
    // 部分兼容网关在完整的 JSON 对象之间省略空行。
    if (data.isNotEmpty &&
        data.last.trimRight().endsWith('}') &&
        value.trimLeft().startsWith('{')) {
      yield (format: _ResponseFormat.eventStream, text: data.join('\n'));
      data.clear();
    }
    data.add(value);
  }
  if (format == _ResponseFormat.json) {
    yield (format: _ResponseFormat.json, text: json.toString());
  } else if (data.isNotEmpty) {
    yield (format: _ResponseFormat.eventStream, text: data.join('\n'));
  }
}

class _CompletionReceipt {
  _CompletionReceipt(this.protocol, this.report);
  final String protocol;
  final void Function(OxStreamCompletion) report;
  bool terminal = false;
  // 某些协议会在结束原因之后单独发送用量；收到最后一帧再关闭流。
  bool lastFrame = false;
  OxStreamCompletion? reason;

  void _reason(Object? raw) {
    if (raw is! String || raw.isEmpty) return;
    reason = switch (raw) {
      'length' || 'max_tokens' || 'max_output_tokens' || 'model_context_window_exceeded' || 'MAX_TOKENS' =>
        OxStreamCompletion.limited,
      'content_filter' || 'refusal' || 'SAFETY' || 'RECITATION' || 'BLOCKLIST' || 'PROHIBITED_CONTENT' ||
      'SPII' || 'IMAGE_SAFETY' || 'IMAGE_PROHIBITED_CONTENT' || 'IMAGE_RECITATION' => OxStreamCompletion.rejected,
      'tool_calls' || 'function_call' || 'tool_use' => OxStreamCompletion.toolCall,
      'stop' || 'end_turn' || 'stop_sequence' || 'STOP' => OxStreamCompletion.completed,
      _ => OxStreamCompletion.interrupted,
    };
  }

  void observe(String payload, {bool jsonBody = false}) {
    if (payload == '[DONE]') {
      if (protocol == 'openai') {
        terminal = true;
        lastFrame = true;
      }
      return;
    }
    if (!jsonBody && !payload.contains('finish_reason') && !payload.contains('finishReason') &&
        !payload.contains('stop_reason') && !payload.contains('message_stop') &&
        !payload.contains('response.completed') && !payload.contains('response.incomplete')) {
      return;
    }
    try {
      final value = jsonDecode(payload);
      if (value is! Map) return;
      switch (protocol) {
        case 'openai':
          final choices = value['choices'];
          if (choices is List && choices.isNotEmpty && choices.first is Map) {
            final choice = choices.first as Map;
            if (choice['finish_reason'] case String finish when finish.isNotEmpty) {
              terminal = true;
              _reason(finish);
            } else if (jsonBody && choice['message'] is Map) {
              terminal = true;
            }
          }
        case 'openai-responses':
          if (value['type'] == 'response.completed' || (jsonBody && value['status'] == 'completed')) {
            terminal = true;
            lastFrame = true;
          } else if (value['type'] == 'response.incomplete' || value['status'] == 'incomplete') {
            lastFrame = true;
            final nested = value['response'];
            final details = nested is Map ? nested['incomplete_details'] : value['incomplete_details'];
            _reason(details is Map ? details['reason'] : null);
            reason ??= OxStreamCompletion.interrupted;
          }
        case 'anthropic':
          final delta = value['delta'];
          _reason(delta is Map ? delta['stop_reason'] : value['stop_reason']);
          if (value['type'] == 'message_stop') lastFrame = true;
          terminal = terminal || lastFrame || (jsonBody && value['type'] == 'message');
        case 'gemini':
          final candidates = value['candidates'];
          if (candidates is List && candidates.isNotEmpty && candidates.first is Map) {
            final finish = (candidates.first as Map)['finishReason'];
            if (finish is String && finish.isNotEmpty) {
              terminal = true;
              _reason(finish);
            }
          }
      }
    } on FormatException {
      return;
    }
  }

  void finish() => report(switch (reason) {
    null || OxStreamCompletion.completed => terminal ? OxStreamCompletion.completed : OxStreamCompletion.interrupted,
    OxStreamCompletion.toolCall when !terminal => OxStreamCompletion.interrupted,
    final result => result,
  });
}

/// SSE / HTTP 流式聊天客户端，支持独立请求句柄取消、按协议解析事件与异常保留。
class OxChatStreamService {
  OxStreamRequestHandle? _activeHandle;
  OxProviderProtocol? _nextProtocol;
  _CompletionReceipt? _nextReceipt;
  int? _nextTimeoutSec;
  int _nextMaxRetries = 0;
  void Function(String sessionId, OxProviderUsage usage)? _nextOnUsage;
  void Function(String sessionId, OxProviderResponseBoundary boundary)?
  _nextOnResponseBoundary;
  void Function(OxRequestParameters?)? _nextOnSent;
  void Function(int sentBytes, int totalBytes)? _nextOnRequestBodyProgress;
  FutureOr<void> Function()? _nextBeforeRequestWrite;
  void Function(String targetSessionId, OxProviderContentBlockDelta delta)?
  _nextOnContentBlock;

  /// 解析单行 SSE `data:` 负载并提取文本增量。
  static String? parseSseDataLine(String line) {
    final event = parseSseEvent(line);
    return event?.text;
  }

  /// 解析单行 SSE `data:` 负载，分出正文、思考、工具调用与流内错误。
  ///
  /// 传入 [protocol] 时按具体 Provider 协议解析；未传时保持通用兼容解析。
  static OxStreamEvent? parseSseEvent(
    String line, {
    OxProviderProtocol? protocol,
  }) {
    final trimmed = line.trim();
    if (!trimmed.startsWith('data:')) return null;
    return _parsePayload(trimmed.substring(5).trim(), protocol: protocol);
  }

  static OxStreamEvent? _parsePayload(
    String payload, {
    OxProviderProtocol? protocol,
  }) {
    if (payload.isEmpty || payload == '[DONE]') return null;

    if (protocol != null) {
      final parsed = protocol.parseStreamEvent(payload);
      return parsed == null ? null : OxStreamEvent.fromProtocolEvent(parsed);
    }

    if (!payload.startsWith('{')) {
      return OxStreamEvent(text: payload);
    }

    Map<String, dynamic>? decoded;
    try {
      final raw = jsonDecode(payload);
      if (raw is Map<String, dynamic>) decoded = raw;
    } catch (_) {
      return OxStreamEvent(text: payload);
    }
    if (decoded == null) return OxStreamEvent(text: payload);

    final topDelta = decoded['delta'] ?? decoded['text'];
    if (topDelta is String && topDelta.isNotEmpty) {
      return OxStreamEvent(text: topDelta);
    }

    final choices = decoded['choices'];
    if (choices is! List || choices.isEmpty) {
      final topContent = decoded['content'];
      if (topContent is String && topContent.isNotEmpty) {
        return OxStreamEvent(text: topContent);
      }
      return null;
    }

    final first = choices.first;
    if (first is! Map) return null;

    final message = first['message'];
    if (message is Map) {
      return _eventFromDelta(Map<String, dynamic>.from(message));
    }

    final deltaObj = first['delta'];
    if (deltaObj is! Map) return null;
    return _eventFromDelta(Map<String, dynamic>.from(deltaObj));
  }

  static String _extractReasoningText(Map<String, dynamic> delta) {
    final direct =
        delta['reasoning_content'] ?? delta['reasoning'] ?? delta['thinking'];
    if (direct is String && direct.isNotEmpty) return direct;
    final details = delta['reasoning_details'];
    if (details is List) {
      final buf = StringBuffer();
      for (final item in details) {
        if (item is Map) {
          final text = item['text'] ?? item['summary'];
          if (text is String && text.isNotEmpty) buf.write(text);
        }
      }
      return buf.toString();
    }
    return '';
  }

  static OxStreamEvent? _eventFromDelta(Map<String, dynamic> delta) {
    final text = delta['content'];
    final reasoning = _extractReasoningText(delta);
    final toolCalls = delta['tool_calls'];

    final event = OxStreamEvent(
      text: text is String ? text : '',
      thinking: reasoning,
      toolCalls: toolCalls is List
          ? <OxStreamToolCallDelta>[
              for (final tc in toolCalls)
                if (tc is Map)
                  OxStreamToolCallDelta.fromJson(Map<String, dynamic>.from(tc)),
            ]
          : const <OxStreamToolCallDelta>[],
    );

    if (event.isEmpty) return null;
    return event;
  }

  static Map<String, dynamic> _requestUsage(
    OxProviderProtocol protocol,
    Uri endpoint,
    Map<String, dynamic> body,
  ) {
    const usageHosts = {'api.openai.com', 'api.deepseek.com'};
    if (protocol.id != 'openai' ||
        endpoint.scheme != 'https' ||
        !usageHosts.contains(endpoint.host) ||
        body['stream'] != true) {
      return body;
    }
    final options = body['stream_options'];
    if (body.containsKey('stream_options') &&
        (options is! Map || options.containsKey('include_usage'))) {
      return body;
    }
    return {
      ...body,
      'stream_options': {if (options is Map) ...options, 'include_usage': true},
    };
  }

  /// 绑定具体 [protocol] 与 [timeoutSec] 后发起流式补全请求。
  ///
  /// [maxRetries] 仅用于尚未进入成功响应的 HTTP 限流或暂不可用拒绝。
  /// 同步绑定后立即委托给 [streamCompletion]，保持子类对 [streamCompletion]
  /// 的覆写签名完全兼容，同时避免跨异步等待共享状态。
  Future<void> streamWithProtocol({
    required OxProviderProtocol protocol,
    int? timeoutSec,
    int maxRetries = 0,
    void Function(OxStreamCompletion result)? onProtocolEnd,
    void Function(OxRequestParameters?)? onRequestSent,
    void Function(int sentBytes, int totalBytes)? onRequestBodyProgress,
    FutureOr<void> Function()? beforeRequestWrite,
    required Uri endpoint,
    required Map<String, String> headers,
    required Map<String, dynamic> body,
    required String sessionId,
    required void Function(String targetSessionId, String tokenDelta) onDelta,
    required FutureOr<void> Function(String targetSessionId) onDone,
    required void Function(String targetSessionId, String errorMessage) onError,
    void Function(String targetSessionId, String thinkingDelta)? onThinking,
    void Function(String targetSessionId, OxStreamToolCallDelta delta)?
    onToolCall,
    void Function(String targetSessionId, OxProviderContentBlockDelta delta)?
    onContentBlock,
    void Function(String sessionId, OxProviderUsage usage)? onUsage,
    void Function(String sessionId, OxProviderResponseBoundary boundary)?
    onResponseBoundary,
  }) {
    _nextOnSent = onRequestSent;
    _nextOnRequestBodyProgress = onRequestBodyProgress;
    _nextBeforeRequestWrite = beforeRequestWrite;
    _nextProtocol = protocol;
    _nextReceipt = onProtocolEnd == null ? null : _CompletionReceipt(protocol.id, onProtocolEnd);
    _nextOnUsage = onUsage;
    _nextOnResponseBoundary = onResponseBoundary;
    _nextTimeoutSec = timeoutSec;
    _nextMaxRetries = maxRetries;
    _nextOnContentBlock = onContentBlock;
    try {
      return streamCompletion(
        endpoint: endpoint,
        headers: headers,
        body: _requestUsage(protocol, endpoint, body),
        sessionId: sessionId,
        onDelta: onDelta,
        onDone: onDone,
        onError: onError,
        onThinking: onThinking,
        onToolCall: onToolCall,
      );
    } finally {
      _nextOnSent = null;
      _nextOnRequestBodyProgress = null;
      _nextBeforeRequestWrite = null;
      _nextProtocol = null;
      _nextReceipt = null;
      _nextOnUsage = null;
      _nextOnResponseBoundary = null;
      _nextTimeoutSec = null;
      _nextMaxRetries = 0;
      _nextOnContentBlock = null;
    }
  }

  Future<void> streamCompletion({
    required Uri endpoint,
    required Map<String, String> headers,
    required Map<String, dynamic> body,
    required String sessionId,
    required void Function(String targetSessionId, String tokenDelta) onDelta,
    required FutureOr<void> Function(String targetSessionId) onDone,
    required void Function(String targetSessionId, String errorMessage) onError,
    void Function(String targetSessionId, String thinkingDelta)? onThinking,
    void Function(String targetSessionId, OxStreamToolCallDelta delta)?
    onToolCall,
  }) async {
    final protocol = _nextProtocol;
    final onSent = _nextOnSent;
    _nextOnSent = null;
    final onRequestBodyProgress = _nextOnRequestBodyProgress;
    _nextOnRequestBodyProgress = null;
    final beforeRequestWrite = _nextBeforeRequestWrite;
    _nextBeforeRequestWrite = null;
    final receipt = _nextReceipt;
    _nextReceipt = null;
    final timeoutSec = _nextTimeoutSec;
    final timeout = timeoutSec != null && timeoutSec > 0
        ? Duration(seconds: timeoutSec)
        : null;
    final maxRetries = _nextMaxRetries.clamp(0, 20);
    final onContentBlock = _nextOnContentBlock;
    final onUsage = _nextOnUsage;
    _nextOnUsage = null;
    final onResponseBoundary = _nextOnResponseBoundary;
    _nextOnResponseBoundary = null;
    _nextProtocol = null;
    _nextTimeoutSec = null;
    _nextMaxRetries = 0;
    _nextOnContentBlock = null;

    final handle = OxStreamRequestHandle(
      onUsage: onUsage,
      onResponseBoundary: onResponseBoundary,
    );
    final client = HttpClient();
    client.connectionTimeout = timeout;
    handle.client = client;
    _activeHandle = handle;

    late final requestHeaders = Map<String, String>.of(headers);
    late final payloadBytes = utf8.encode(jsonEncode(body));
    Future<HttpClientResponse?> startRequest(String? priorRefusal) async {
      bool canSend() {
        if (handle.cancelled) return false;
        if (priorRefusal != null && handle._retriesCancelled) {
          onError(sessionId, priorRefusal);
          return false;
        }
        return true;
      }

      if (!canSend()) return null;
      final req = await client.postUrl(endpoint);
      if (!canSend()) return null;
      try {
        if (beforeRequestWrite != null) await beforeRequestWrite();
      } on FormatException catch (error) {
        if (canSend()) onError(sessionId, error.message);
        return null;
      }
      if (!canSend()) return null;
      requestHeaders.forEach((k, v) => req.headers.set(k, v));
      req.headers.set(HttpHeaders.acceptHeader, 'text/event-stream');
      req.headers.contentType = ContentType.json;
      req.contentLength = payloadBytes.length;
      final initial = priorRefusal == null;
      final parameters = !initial || onSent == null || protocol == null
          ? null
          : OxRequestParameters.capture(protocol.id, body, endpoint);
      if (onRequestBodyProgress == null) {
        req.add(payloadBytes);
      } else {
        req.bufferOutput = false;
        final total = payloadBytes.length;
        const chunkBytes = 128 * 1024;
        if (initial) onRequestBodyProgress(0, total);
        for (var sent = 0; sent < total;) {
          if (handle.cancelled) return null;
          final end = (sent + chunkBytes).clamp(0, total);
          req.add(payloadBytes.sublist(sent, end));
          await req.flush();
          if (handle.cancelled) return null;
          sent = end;
          if (initial) onRequestBodyProgress(sent, total);
        }
      }
      if (handle.cancelled) return null;
      if (initial && onSent != null) {
        if (onRequestBodyProgress == null) await req.flush();
        if (handle.cancelled) return null;
        onSent(parameters);
      }

      final response = req.close();
      return timeout == null ? response : response.timeout(timeout);
    }

    try {
      var resp = await startRequest(null);
      var retries = 0;
      var waitLeft = timeout ?? const Duration(seconds: 30);
      while (resp != null &&
          !handle.cancelled &&
          (resp.statusCode < 200 || resp.statusCode >= 300)) {
        final error = await _readErrorBodySafely(resp, handle, timeout);
        if (handle.cancelled) return;
        final detail = extractProtocolErrorDetail(error.text);
        final message = detail.isEmpty
            ? '请求返回状态码 ${resp.statusCode}，已保留已接收文本。'
            : '请求返回状态码 ${resp.statusCode}（$detail），已保留已接收文本。';
        final delay = retries < maxRetries && error.complete
            ? _httpRetryDelay(resp, error.text, retries, waitLeft)
            : null;
        if (delay == null || !await handle._waitForRetry(delay)) {
          if (!handle.cancelled) onError(sessionId, message);
          return;
        }
        retries++;
        waitLeft -= delay;
        resp = await startRequest(message);
      }
      if (resp == null || handle.cancelled) return;

      await for (final packet in _responsePayloads(resp, timeout)) {
        if (handle.cancelled) break;
        if (packet.format == _ResponseFormat.html) {
          onError(sessionId, '服务商返回了网页。请检查接口地址或网关登录状态。');
          return;
        }
        final isJson = packet.format == _ResponseFormat.json;
        final payload = packet.text.trim();
        receipt?.observe(payload, jsonBody: isJson);
        final parsed = isJson ? protocol?.parseResponseBody(payload) : null;
        final event = parsed != null
            ? OxStreamEvent.fromProtocolEvent(parsed)
            : _parsePayload(payload, protocol: isJson ? null : protocol);
        if (event != null && _dispatchEvent(
          event: event,
          sessionId: sessionId,
          handle: handle,
          onDelta: onDelta,
          onError: onError,
          onThinking: onThinking,
          onToolCall: onToolCall,
          onContentBlock: onContentBlock,
        )) {
          return;
        }
        if (receipt?.lastFrame == true || (!isJson && payload == '[DONE]')) break;
      }
      if (!handle.cancelled) {
        receipt?.finish();
        await onDone(sessionId);
      }
    } on TimeoutException {
      if (!handle.cancelled) onError(sessionId, '服务商响应超时。');
    } catch (e) {
      if (!handle.cancelled) {
        onError(sessionId, '流式连接中断（$e），已保留当前内容。');
      }
    } finally {
      client.close(force: true);
      handle.client = null;
      if (identical(_activeHandle, handle)) {
        _activeHandle = null;
      }
    }
  }

  static bool _dispatchEvent({
    required OxStreamEvent event,
    required String sessionId,
    required OxStreamRequestHandle handle,
    required void Function(String targetSessionId, String tokenDelta) onDelta,
    required void Function(String targetSessionId, String errorMessage) onError,
    void Function(String targetSessionId, String thinkingDelta)? onThinking,
    void Function(String targetSessionId, OxStreamToolCallDelta delta)?
    onToolCall,
    void Function(String targetSessionId, OxProviderContentBlockDelta delta)?
    onContentBlock,
  }) {
    if (handle.cancelled) return true;
    if (event.usage case final usage?) handle.onUsage?.call(sessionId, usage);
    if (event.error.isNotEmpty) {
      onError(sessionId, event.error);
      return true;
    }
    if (event.responseBoundary case final boundary?) {
      handle.onResponseBoundary?.call(sessionId, boundary);
    }
    for (final cb in event.contentBlocks) {
      onContentBlock?.call(sessionId, cb);
    }
    if (event.thinking.isNotEmpty) {
      onThinking?.call(sessionId, event.thinking);
    }
    for (final tc in event.toolCalls) {
      onToolCall?.call(sessionId, tc);
    }
    if (event.text.isNotEmpty) {
      onDelta(sessionId, event.text);
    }
    return false;
  }

  static Duration? _httpRetryDelay(
    HttpClientResponse response,
    String errorBody,
    int retries,
    Duration waitLeft,
  ) {
    if ((response.statusCode != 429 &&
            response.statusCode != HttpStatus.serviceUnavailable) ||
        response.redirects.isNotEmpty ||
        response.headers[HttpHeaders.wwwAuthenticateHeader] != null ||
        !_isHttpRefusal(response, errorBody)) {
      return null;
    }
    final after = response.headers[HttpHeaders.retryAfterHeader];
    if (after == null) {
      final delay = Duration(milliseconds: 250 * (1 << retries.clamp(0, 4)));
      return delay <= waitLeft ? delay : null;
    }
    if (after.length != 1) return null;
    final value = after.single.trim();
    final seconds = int.tryParse(value, radix: 10);
    if (seconds != null) {
      return seconds >= 0 && seconds <= waitLeft.inSeconds
          ? Duration(seconds: seconds)
          : null;
    }
    try {
      final delay = HttpDate.parse(value).difference(DateTime.now());
      if (delay.isNegative) return Duration.zero;
      return delay <= waitLeft ? delay : null;
    } on HttpException {
      return null;
    }
  }

  static bool _isHttpRefusal(HttpClientResponse response, String body) {
    final types = response.headers[HttpHeaders.contentTypeHeader];
    if (types != null && types.length != 1) return false;
    final mime = types?.single.split(';').first.trim().toLowerCase();
    if (mime == 'text/event-stream' ||
        mime == 'text/html' ||
        mime == 'application/xhtml+xml') {
      return false;
    }
    final text = body.trim();
    if (text.isEmpty) return true;
    if (_htmlPrefix.hasMatch(text) || _eventStreamPrefix(text)) return false;
    if (!text.startsWith('{') &&
        !text.startsWith('[') &&
        mime?.endsWith('json') != true) {
      return mime == null || mime == 'text/plain';
    }
    try {
      final decoded = jsonDecode(text);
      if (decoded is! Map<String, dynamic>) return false;
      const resultFields = {
        'choices',
        'candidates',
        'content',
        'delta',
        'text',
        'output',
        'response',
        'tool_calls',
        'usage',
        'usageMetadata',
      };
      final error = decoded['error'];
      return (error is String || error is Map) &&
          (decoded['type'] == null || decoded['type'] == 'error') &&
          !decoded.keys.any(resultFields.contains);
    } on FormatException {
      return false;
    }
  }

  static Future<({String text, bool complete})> _readErrorBodySafely(
    HttpClientResponse resp,
    OxStreamRequestHandle handle,
    Duration? timeout,
  ) async {
    final buf = StringBuffer();
    try {
      final bytes = timeout == null ? resp : resp.timeout(timeout);
      await for (final chunk in bytes.transform(utf8.decoder)) {
        if (handle.cancelled) return (text: buf.toString(), complete: false);
        buf.write(chunk);
        if (buf.length >= 4096) {
          return (text: buf.toString(), complete: false);
        }
      }
      return (text: buf.toString(), complete: true);
    } catch (_) {
      // 忽略读取错误体时的连接异常。
      return (text: buf.toString(), complete: false);
    }
  }

  /// 结束当前请求的自动重试等待，继续接收已经发出的请求。
  void cancelPendingRetries() => _activeHandle?._cancelRetries();

  void stop() {
    _activeHandle?.cancel();
    _activeHandle = null;
  }
}
