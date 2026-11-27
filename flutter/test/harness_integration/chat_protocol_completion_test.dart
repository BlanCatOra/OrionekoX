import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/ox_chat_stream_service.dart';
import 'package:orionekox/core/services/providers/ox_provider_protocol.dart';
import 'package:orionekox/core/services/providers/ox_provider_registry.dart';

void main() {
  test('通过本地 HTTP 分别识别四种协议终帧、截断、限制和拒绝', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    var mime = 'text/event-stream';
    var payload = '';
    var requests = 0;
    server.listen((request) async {
      await request.drain<void>();
      requests++;
      request.response.headers.set('Content-Type', '$mime; charset=utf-8');
      request.response.write(payload);
      await request.response.close();
    });
    final client = OxChatStreamService();
    Future<void> check(
      OxProviderProtocol protocol,
      String body,
      OxStreamCompletion result, {
      bool json = false,
    }) async {
      final calls = <Object>[];
      mime = json ? 'application/json' : 'text/event-stream';
      payload = body;
      await client.streamWithProtocol(
        protocol: protocol,
        endpoint: Uri.parse('http://127.0.0.1:${server.port}'),
        headers: {},
        body: {},
        sessionId: 's',
        onDelta: (_, _) {},
        onProtocolEnd: calls.add,
        onDone: (_) => calls.add('eof'),
        onError: (_, e) => fail(e),
      );
      expect(calls, [result, 'eof'], reason: body);
    }

    const complete = OxStreamCompletion.completed;
    const limited = OxStreamCompletion.limited;
    const interrupted = OxStreamCompletion.interrupted;
    const rejected = OxStreamCompletion.rejected;
    const open = OxProviderRegistry.openAi;
    const responses = OxProviderRegistry.openAiResponses;
    const anthropic = OxProviderRegistry.anthropic;
    const gemini = OxProviderRegistry.gemini;
    await check(open, 'data: [DONE]\n\n', complete);
    await check(
      open,
      'data: {"choices":[{"delta":{"content":"finish_reason"}}]}\n\n',
      interrupted,
    );
    await check(
      open,
      'data: {"choices":[{"finish_reason":"length"}]}\n\ndata: [DONE]\n\n',
      limited,
    );
    await check(
      open,
      'data: {"choices":[{"finish_reason":"content_filter"}]}\n\ndata: [DONE]\n\n',
      rejected,
    );
    await check(
      open,
      'data: {"choices":[{"finish_reason":"tool_calls"}]}\n\n',
      OxStreamCompletion.toolCall,
    );
    await check(
      open,
      '{"choices":[{"message":{"content":"正文"}}]}',
      complete,
      json: true,
    );
    await check(
      open,
      'data: {"choices":[{"delta":{"content":"尾部中断"}}]}\n\n',
      interrupted,
      json: true,
    );
    await check(
      responses,
      'data: {"type":"response.completed","response":{"status":"completed"}}\n\n',
      complete,
    );
    await check(
      responses,
      'data: {"type":"response.incomplete","response":{"incomplete_details":{"reason":"max_output_tokens"}}}\n\n',
      limited,
    );
    await check(responses, 'data: [DONE]\n\n', interrupted);
    await check(
      anthropic,
      'data: {"type":"message_delta","delta":{"stop_reason":"end_turn"}}\n\n',
      interrupted,
    );
    await check(anthropic, 'data: {"type":"message_stop"}\n\n', complete);
    await check(
      anthropic,
      'data: {"type":"message_delta","delta":{"stop_reason":"max_tokens"}}\n\ndata: {"type":"message_stop"}\n\n',
      limited,
    );
    await check(
      gemini,
      'data: {"candidates":[{"finishReason":"STOP"}]}\n\n',
      complete,
    );
    await check(
      gemini,
      'data: {"candidates":[{"finishReason":"MAX_TOKENS"}]}\n\n',
      limited,
    );
    await check(
      gemini,
      'data: {"candidates":[{"finishReason":"SAFETY"}]}\n\n',
      rejected,
    );
    expect(requests, 16);
  });
  test('收到官方终帧并交付末次用量后完成，服务器可以保持连接', () async {
    for (final protocol in [
      OxProviderRegistry.openAi,
      OxProviderRegistry.openAiResponses,
      OxProviderRegistry.anthropic,
    ]) {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final client = OxChatStreamService();
      final got = <OxStreamCompletion>[];
      var output = 0;
      final accepted = Completer<HttpRequest>();
      server.listen(accepted.complete);
      final response = client.streamWithProtocol(
        protocol: protocol,
        endpoint: Uri.parse('http://127.0.0.1:${server.port}/turn'),
        headers: const {},
        body: const {},
        sessionId: 'one',
        onDelta: (_, _) {},
        onDone: (_) {},
        onError: (_, error) => fail(error),
        onUsage: (_, value) => output = value.outputTokens ?? output,
        onProtocolEnd: got.add,
      );
      final conn = await accepted.future;
      await conn.drain<void>();
      conn.response.headers.set('Content-Type', 'text/event-stream');
      conn.response.bufferOutput = false;
      const frames = {
        'openai': [
          '{"choices":[{"finish_reason":"stop","delta":{}}]}',
          '{"choices":[],"usage":{"completion_tokens":5}}',
          '[DONE]',
        ],
        'anthropic': [
          '{"type":"message_delta","delta":{"stop_reason":"end_turn"},"usage":{"output_tokens":5}}',
          '{"type":"message_stop"}',
        ],
        'openai-responses': [
          '{"type":"response.completed","response":{"output":[],"usage":{"output_tokens":5}}}',
        ],
      };
      for (final frame in frames[protocol.id]!) {
        conn.response.write('data: $frame\n\n');
      }
      await conn.response.flush();
      try {
        await response.timeout(const Duration(seconds: 3));
        expect(got, [OxStreamCompletion.completed]);
        expect(output, 5);
      } finally {
        await conn.response.close();
      }
    }
  });
}
