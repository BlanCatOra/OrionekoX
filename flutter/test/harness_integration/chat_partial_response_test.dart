import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/providers/ox_provider_registry.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

void main() {
  for (final (finish, state, label) in [
    (null, 'interrupted', '连接中断'),
    ('length', 'interrupted', '达到输出上限'),
    ('content_filter', 'failed', '服务端已停止回复'),
    ('stop', 'sent', null),
  ]) {
    test('普通聊天保留原始正文和结束原因（$finish），可继续发送', () async {
      final root = await Directory.systemTemp.createTemp('ox-partial-');
      addTearDown(() => root.delete(recursive: true));
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      var count = 0;
      server.listen((request) async {
        await request.drain<void>();
        count++;
        final reason = count == 1 ? finish : 'stop';
        request.response.headers.set(
          'Content-Type',
          'text/event-stream; charset=utf-8',
        );
        final frame = {
          'choices': [
            {
              'delta': {'content': count == 1 ? '已收到的正文' : '第二轮'},
              'finish_reason': reason,
            },
          ],
        };
        request.response.write('data: ${jsonEncode(frame)}\n\n');
        await request.response.close();
      });
      final disk = OxPersistenceService(filePath: '${root.path}/state.json');
      final app = OxAppProviders(persistence: disk)..restoreFromDisk();
      addTearDown(app.dispose);
      final chat = OxChatRuntimeController(
        appProviders: app,
        seedInitialDemo: false,
      );
      addTearDown(chat.dispose);
      Future<void> send() async {
        final done = Completer<void>();
        void observe() {
          final reply = chat.messages.lastOrNull;
          if (!done.isCompleted &&
              reply != null &&
              !reply.isUser &&
              reply.deliveryState != 'streaming') {
            done.complete();
          }
        }

        chat.addListener(observe);
        await chat.sendLiveSse(
          endpoint: Uri.parse('http://127.0.0.1:${server.port}/chat'),
          headers: const {},
          prompt: '读一段',
          protocol: OxProviderRegistry.openAi,
        );
        await done.future.timeout(const Duration(seconds: 5));
        chat.removeListener(observe);
      }

      await send();
      final cold = OxChatRuntimeController(
        persistence: disk,
        seedInitialDemo: false,
      );
      addTearDown(cold.dispose);
      for (final reply in [chat.messages.last, cold.messages.last]) {
        expect(reply.text, '已收到的正文');
        expect(reply.deliveryState, state);
        expect(reply.providerEndLabel, label);
      }
      await send();
      expect(count, 2);
      expect(chat.messages.last.text, '第二轮');
      expect(chat.messages.last.deliveryState, 'sent');
    });
  }

  test('读到工具名和完整参数后连接提前关闭，工具不会执行或进入下一轮', () async {
    final root = await Directory.systemTemp.createTemp('ox-partial-tool-');
    addTearDown(() => root.delete(recursive: true));
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    var requests = 0;
    server.listen((request) async {
      await request.drain<void>();
      requests++;
      request.response.headers.set(
        'Content-Type',
        'text/event-stream; charset=utf-8',
      );
      final delta = requests == 1
          ? {
              'tool_calls': [
                {
                  'index': 0,
                  'id': 'local-read',
                  'type': 'function',
                  'function': {
                    'name': 'memory_recall',
                    'arguments': '{"query":"米色"}',
                  },
                },
              ],
            }
          : {'content': '不应出现的下一轮'};
      request.response.write(
        'data: ${jsonEncode({
          'choices': [
            {'delta': delta},
          ],
        })}\n\n',
      );
      if (requests > 1) request.response.write('data: [DONE]\n\n');
      await request.response.close();
    });
    final app = OxAppProviders(
      persistence: OxPersistenceService(filePath: '${root.path}/state.json'),
    )..restoreFromDisk();
    addTearDown(app.dispose);
    final chat = OxChatRuntimeController(
      appProviders: app,
      seedInitialDemo: false,
    );
    addTearDown(chat.dispose);
    final done = Completer<void>();
    chat.addListener(() {
      final reply = chat.messages.lastOrNull;
      if (!done.isCompleted &&
          reply != null &&
          !reply.isUser &&
          reply.deliveryState != 'streaming') {
        done.complete();
      }
    });
    await chat.sendLiveSse(
      endpoint: Uri.parse('http://127.0.0.1:${server.port}/chat'),
      headers: const {},
      prompt: '读取记忆',
      protocol: OxProviderRegistry.openAi,
    );
    await done.future.timeout(const Duration(seconds: 5));
    expect(requests, 1);
    final reply = chat.messages.last;
    expect(reply.deliveryState, 'interrupted');
    expect(
      reply.toolChain.single.resolvedOutcome,
      OxToolCallOutcome.unconfirmed,
    );
  });
}
