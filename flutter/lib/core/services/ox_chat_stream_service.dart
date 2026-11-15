import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// SSE / HTTP 流式聊天客户端，支持按会话 ID 归档增量文本、主动停止与异常保留。
class OxChatStreamService {
  HttpClient? _activeClient;
  bool _cancelled = false;

  /// 解析单行 SSE `data:` 负载并提取文本增量。
  static String? parseSseDataLine(String line) {
    final trimmed = line.trim();
    if (!trimmed.startsWith('data:')) return null;
    final payload = trimmed.substring(5).trim();
    if (payload.isEmpty || payload == '[DONE]') return null;
    if (payload.startsWith('{')) {
      try {
        final decoded = jsonDecode(payload);
        if (decoded is Map<String, dynamic>) {
          final delta = decoded['delta'] ?? decoded['text'] ?? decoded['content'];
          if (delta is String) return delta;
          final choices = decoded['choices'];
          if (choices is List && choices.isNotEmpty) {
            final first = choices.first;
            if (first is Map<String, dynamic>) {
              final deltaObj = first['delta'];
              if (deltaObj is Map<String, dynamic> &&
                  deltaObj['content'] is String) {
                return deltaObj['content'] as String;
              }
            }
          }
        }
      } catch (_) {
        return payload;
      }
    }
    return payload;
  }

  Future<void> streamCompletion({
    required Uri endpoint,
    required Map<String, String> headers,
    required Map<String, dynamic> body,
    required String sessionId,
    required void Function(String targetSessionId, String tokenDelta) onDelta,
    required void Function(String targetSessionId) onDone,
    required void Function(String targetSessionId, String errorMessage) onError,
  }) async {
    _cancelled = false;
    final client = HttpClient();
    _activeClient = client;

    try {
      final req = await client.postUrl(endpoint);
      headers.forEach((k, v) => req.headers.set(k, v));
      req.headers.set(HttpHeaders.acceptHeader, 'text/event-stream');
      req.headers.contentType = ContentType.json;
      req.write(jsonEncode(body));

      final resp = await req.close();
      if (resp.statusCode < 200 || resp.statusCode >= 300) {
        onError(sessionId, '请求返回状态码 ${resp.statusCode}，已保留已接收文本。');
        return;
      }

      final lineStream =
          resp.transform(utf8.decoder).transform(const LineSplitter());
      await for (final line in lineStream) {
        if (_cancelled) break;
        final delta = parseSseDataLine(line);
        if (delta != null && delta.isNotEmpty) {
          onDelta(sessionId, delta);
        }
      }
      if (!_cancelled) {
        onDone(sessionId);
      }
    } catch (e) {
      if (!_cancelled) {
        onError(sessionId, '流式连接中断（$e），已保留当前内容。');
      }
    } finally {
      client.close(force: true);
      if (identical(_activeClient, client)) {
        _activeClient = null;
      }
    }
  }

  void stop() {
    _cancelled = true;
    _activeClient?.close(force: true);
    _activeClient = null;
  }
}
