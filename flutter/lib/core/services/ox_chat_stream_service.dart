import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// 单次流式请求的独立取消句柄，避免跨请求共享布尔状态产生竞态。
class OxStreamRequestHandle {
  HttpClient? client;
  bool cancelled = false;

  void cancel() {
    if (cancelled) return;
    cancelled = true;
    client?.close(force: true);
    client = null;
  }
}

/// SSE / HTTP 流式聊天客户端，支持独立请求句柄取消、按会话 ID 归档增量文本与异常保留。
class OxChatStreamService {
  OxStreamRequestHandle? _activeHandle;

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
    final handle = OxStreamRequestHandle();
    final client = HttpClient();
    handle.client = client;
    _activeHandle = handle;

    try {
      final req = await client.postUrl(endpoint);
      if (handle.cancelled) return;
      headers.forEach((k, v) => req.headers.set(k, v));
      req.headers.set(HttpHeaders.acceptHeader, 'text/event-stream');
      req.headers.contentType = ContentType.json;
      req.write(jsonEncode(body));

      final resp = await req.close();
      if (handle.cancelled) return;
      if (resp.statusCode < 200 || resp.statusCode >= 300) {
        if (!handle.cancelled) {
          onError(sessionId, '请求返回状态码 ${resp.statusCode}，已保留已接收文本。');
        }
        return;
      }

      final lineStream =
          resp.transform(utf8.decoder).transform(const LineSplitter());
      await for (final line in lineStream) {
        if (handle.cancelled) break;
        final delta = parseSseDataLine(line);
        if (!handle.cancelled && delta != null && delta.isNotEmpty) {
          onDelta(sessionId, delta);
        }
      }
      if (!handle.cancelled) {
        onDone(sessionId);
      }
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

  void stop() {
    _activeHandle?.cancel();
    _activeHandle = null;
  }
}
