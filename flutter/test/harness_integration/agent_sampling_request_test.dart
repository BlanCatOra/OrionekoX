import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

class _Loopback extends HttpOverrides {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    '普通聊天按 Agent 合并显式采样，四种协议保持各自的字段和默认行为',
    () => HttpOverrides.runWithHttpOverrides(() async {
      final root = Directory.systemTemp.createTempSync('agent-sampling-');
      final store = OxPersistenceService(filePath: '${root.path}/state.json');
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final requests = <Map<String, dynamic>>[];
      server.listen((req) async {
        requests.add(
          jsonDecode(await utf8.decoder.bind(req).join())
              as Map<String, dynamic>,
        );
        final path = req.uri.path;
        req.response.headers.contentType = ContentType('text', 'event-stream');
        if (path.endsWith('/messages')) {
          req.response.write(
            'event: content_block_delta\ndata: {"type":"content_block_delta","delta":{"type":"text_delta","text":"ok"}}\n\nevent: message_delta\ndata: {"type":"message_delta","delta":{"stop_reason":"end_turn"}}\n\nevent: message_stop\ndata: {"type":"message_stop"}\n\n',
          );
        } else if (path.endsWith('/responses')) {
          req.response.write(
            'event: response.output_text.delta\ndata: {"type":"response.output_text.delta","delta":"ok"}\n\nevent: response.completed\ndata: {"type":"response.completed","response":{"status":"completed"}}\n\n',
          );
        } else if (path.contains(':streamGenerateContent')) {
          req.response.write(
            'data: {"candidates":[{"content":{"parts":[{"text":"ok"}]},"finishReason":"STOP"}]}\n\n',
          );
        } else {
          req.response.write(
            'data: {"choices":[{"delta":{"content":"ok"},"finish_reason":"stop"}]}\n\ndata: [DONE]\n\n',
          );
        }
        await req.response.close();
      });
      var app = OxAppProviders(persistence: store);
      void configure(
        String protocol,
        String model, {
        int budget = 0,
        String extra = '',
      }) {
        app.upsertProvider(
          OxProviderConfig(
            id: 'studio',
            name: 'Studio',
            endpoint: 'http://127.0.0.1:${server.port}/v1',
            protocol: protocol,
            selectedModel: model,
            models: [model],
            authType: 'none',
            temperature: .9,
            maxTokens: 2048,
            topP: .88,
            topK: 17,
            reasoningBudget: budget,
            extraBody: extra,
            supportsTools: false,
          ),
        );
      }

      configure('openai', 'studio-text');
      app.upsertAgent(
        const OxAgentSummary(
          id: 'editor',
          name: '校对',
          providerId: 'studio',
          temperature: .7,
          maxTokens: 4096,
          toolPolicy: 'never',
        ),
      );
      app.upsertAgent(
        const OxAgentSummary(
          id: 'index',
          name: '索引',
          providerId: 'studio',
          toolPolicy: 'never',
        ),
      );
      app.setAgent('editor');
      OxChatRuntimeController runtime() => OxChatRuntimeController(
        appProviders: app,
        persistence: store,
        seedInitialDemo: false,
        resumeHarness: false,
      );
      var chat = runtime();
      addTearDown(() async {
        chat.dispose();
        app.dispose();
        await server.close(force: true);
        root.deleteSync(recursive: true);
      });
      Future<Map<String, dynamic>> send() async {
        final before = requests.length;
        expect(await chat.sendMessageWithActiveConfig('校对'), isTrue);
        expect(requests, hasLength(before + 1));
        expect(chat.messages.last.text, 'ok');
        return requests.last;
      }

      chat.createSession('校对', agentId: 'editor');
      var body = await send();
      expect(
        [body['temperature'], body['max_tokens'], body['top_p'], body['top_k']],
        [.7, 4096, .88, 17],
      );
      chat.updateActiveSessionBinding(agentId: 'index');
      body = await send();
      expect([body['temperature'], body['max_tokens']], [.9, 2048]);
      chat.updateActiveSessionBinding(agentId: 'editor');
      await app.flushPersistence(throwOnError: true);
      chat.dispose();
      app.dispose();
      app = OxAppProviders(persistence: store)..restoreFromDisk();
      chat = runtime();
      body = await send();
      expect([body['temperature'], body['max_tokens']], [.7, 4096]);
      app.upsertAgent(app.currentAgent.copyWith(inheritTemperature: true));
      body = await send();
      expect([body['temperature'], body['max_tokens']], [.9, 4096]);
      app.upsertAgent(app.currentAgent.copyWith(inheritMaxTokens: true));
      app.upsertProvider(
        app
            .resolveProviderForAgent(app.currentAgent)!
            .copyWith(clearTemperature: true, maxTokens: 0),
      );
      body = await send();
      expect(body.containsKey('temperature'), isFalse);
      expect(body.containsKey('max_tokens'), isFalse);

      app.upsertAgent(
        app.currentAgent.copyWith(temperature: 1.15, maxTokens: 1024),
      );
      configure('openai', 'o3-mini');
      body = await send();
      expect(body.containsKey('temperature'), isFalse);
      expect(body['max_completion_tokens'], 1024);
      expect(body.containsKey('max_tokens'), isFalse);
      configure('openai-responses', 'gpt-4.1');
      body = await send();
      expect(
        [body['temperature'], body['max_output_tokens'], body['top_p']],
        [1.15, 1024, .88],
      );
      expect(body.containsKey('top_k'), isFalse);
      configure('anthropic', 'claude-sonnet-4');
      body = await send();
      expect(
        [body['temperature'], body['max_tokens'], body['top_k']],
        [1.0, 1024, 17],
      );
      expect(body.containsKey('top_p'), isFalse);
      configure('anthropic', 'claude-sonnet-4', budget: 4096);
      body = await send();
      expect(body.containsKey('temperature'), isFalse);
      expect(body['max_tokens'], 5120);
      configure('gemini', 'gemini-2.5-flash');
      body = await send();
      expect(body['generationConfig'], containsPair('temperature', 1.15));
      expect(body['generationConfig'], containsPair('maxOutputTokens', 1024));
      expect(body['generationConfig'], containsPair('topK', 17));

      configure(
        'openai',
        'studio-text',
        extra: '{"temperature":0.4,"max_tokens":3072}',
      );
      body = await send();
      expect([body['temperature'], body['max_tokens']], [.4, 3072]);
      expect(app.currentAgent.maxTokensOverride, 1024);
      expect(app.currentAgent.temperatureOverride, 1.15);

      configure('anthropic', 'claude-sonnet-4-6');
      app.upsertAgent(
        app.currentAgent.copyWith(
          inheritTemperature: true,
          topPOverride: .72,
          topKOverride: 31,
        ),
      );
      List<Object?> filters(Map<String, dynamic> request) {
        final fields = request['generationConfig'] as Map? ?? request;
        for (final key in ['temperature', 'top_p', 'topP', 'top_k', 'topK']) {
          if (fields.containsKey(key)) expect(fields[key], isA<num>());
        }
        return [
          fields['temperature'],
          fields['top_p'] ?? fields['topP'],
          fields['top_k'] ?? fields['topK'],
        ];
      }

      expect(filters(await send()), [null, .72, 31]);
      chat.updateActiveSessionBinding(agentId: 'index');
      expect(filters(await send()), [.9, null, 17]);
      chat.updateActiveSessionBinding(agentId: 'editor');
      await app.flushPersistence(throwOnError: true);
      chat.dispose();
      app.dispose();
      app = OxAppProviders(persistence: store)..restoreFromDisk();
      chat = runtime();
      expect(filters(await send()), [null, .72, 31]);
      app.upsertAgent(app.currentAgent.copyWith(inheritTopP: true));
      expect(filters(await send()), [.9, null, 31]);
      app.upsertAgent(app.currentAgent.copyWith(inheritTopK: true));
      expect(filters(await send()), [.9, null, 17]);
      app.upsertAgent(
        app.currentAgent.copyWith(
          temperature: .65,
          topPOverride: .72,
          topKOverride: 31,
        ),
      );
      expect(filters(await send()), [.65, null, 31]);
      app.upsertAgent(app.currentAgent.copyWith(inheritTemperature: true));
      configure('anthropic', 'claude-3-5-sonnet-20241022');
      expect(filters(await send()), [.9, .72, 31]);
      configure('anthropic', 'claude-sonnet-4-6', budget: 4096);
      expect(filters(await send()), [null, null, null]);
      app.upsertAgent(app.currentAgent.copyWith(topPOverride: .97));
      expect(filters(await send()), [null, .97, null]);
      configure('anthropic', 'claude-opus-4-7');
      expect(filters(await send()), [null, null, null]);
      configure(
        'anthropic',
        'claude-sonnet-4-6',
        extra: '{"temperature":0.42}',
      );
      app.upsertProvider(
        app
            .resolveProviderForAgent(app.currentAgent)!
            .copyWith(clearTemperature: true),
      );
      expect(filters(await send()), [.42, null, 31]);
      configure('anthropic', 'claude-sonnet-4-6', extra: '{"top_p":0.91}');
      expect(filters(await send()), [null, .91, 31]);

      for (final protocol in ['openai', 'openai-responses']) {
        configure(protocol, 'gpt-4.1-2025-04-14');
        expect(filters(await send()), [.9, .97, null]);
        chat.updateActiveSessionBinding(modelOverride: 'o3-mini');
        expect(filters(await send()), [null, null, null]);
        chat.updateActiveSessionBinding(modelOverride: '');
      }
      configure('openai', 'gpt-4.1-2099-01-01');
      expect(filters(await send()), [.9, .88, null]);
      configure('openai', 'studio-text');
      expect(filters(await send()), [.9, .88, 17]);
      configure('gemini', 'gemini-2.5-flash');
      expect(filters(await send()), [.9, .97, 17]);
      configure('gemini', 'gemini-3.6-flash');
      expect(filters(await send()), [.9, .88, 17]);
      expect(app.currentAgent.topPOverride, .97);
      expect(app.currentAgent.topKOverride, 31);
      expect(app.resolveProviderForAgent(app.currentAgent)!.topP, .88);
      expect(app.resolveProviderForAgent(app.currentAgent)!.topK, 17);
    }, _Loopback()),
  );
}
