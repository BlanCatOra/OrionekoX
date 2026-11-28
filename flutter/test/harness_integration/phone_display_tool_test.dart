import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/phone_display/ox_phone_display_service.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

class _Loopback extends HttpOverrides {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel(OxPhoneDisplayService.channelName);
  const agent = 'display-reader';
  const screen = 'display-fixture';
  final pixels = Uint8List.fromList([255, 216, 7, 16, 96, 255, 217]);

  for (final takeBack in [false, true]) {
    test(takeBack ? '接管后已拍摄的画面在请求写出前撤回' : '副屏工具结果携带当前帧且聊天记录只保留摘要', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      var controlled = true;
      final captures = <Map<Object?, Object?>>[];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        switch (call.method) {
          case 'status':
            return {
              'supported': true,
              'connection': 'ready',
              'session': {
                'id': screen,
                'displayId': 9,
                'width': 576,
                'height': 1024,
                'label': '副屏样本',
                'owner': controlled ? 'agent' : 'user',
                'controlEpoch': controlled ? 4 : 5,
                if (controlled) 'agentId': agent,
              },
            };
          case 'capture':
            captures.add(Map<Object?, Object?>.from(call.arguments as Map));
            if (takeBack) controlled = false;
            return pixels;
          default:
            fail('未预期的副屏调用 ${call.method}');
        }
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

      await HttpOverrides.runWithHttpOverrides(() async {
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => server.close(force: true));
        final received = <Map<String, dynamic>>[];
        server.listen((request) async {
          received.add(
            jsonDecode(await utf8.decoder.bind(request).join())
                as Map<String, dynamic>,
          );
          final delta = received.length == 1
              ? {
                  'tool_calls': [
                    {
                      'index': 0,
                      'id': 'screen-view',
                      'type': 'function',
                      'function': {
                        'name': 'phone_display',
                        'arguments': '{"action":"view"}',
                      },
                    },
                  ],
                }
              : {'content': '已看到副屏画面。'};
          request.response.headers.contentType = ContentType(
            'text',
            'event-stream',
            charset: 'utf-8',
          );
          final frame = jsonEncode({
            'choices': [
              {'delta': delta},
            ],
          });
          request.response.write('data: $frame\n\ndata: [DONE]\n\n');
          await request.response.close();
        });
        final app = OxAppProviders()..ensureBuiltinTools();
        addTearDown(app.dispose);
        app.upsertProvider(
          OxProviderConfig(
            id: 'screen-provider',
            name: '回环 Provider',
            endpoint: 'http://127.0.0.1:${server.port}/v1',
            selectedModel: 'screen-model',
            models: const ['screen-model'],
            supportsVision: true,
          ),
        );
        app.upsertAgent(
          const OxAgentSummary(
            id: agent,
            name: '副屏读者',
            providerId: 'screen-provider',
          ),
        );
        final chat = OxChatRuntimeController(
          appProviders: app,
          seedInitialDemo: false,
        );
        addTearDown(chat.dispose);
        chat.createSession('副屏查看', agentId: agent);
        await chat.sendMessageWithActiveConfig('看看副屏');
        expect(captures.single, {
          'sessionId': screen,
          'agentId': agent,
          'controlEpoch': 4,
        });
        final reply = chat.messages.last;
        final encoded = base64Encode(pixels);
        expect(jsonEncode(reply.toJson()), isNot(contains(encoded)));
        if (takeBack) {
          expect(received, hasLength(1));
          expect(reply.deliveryState, 'failed');
          expect(chat.lastErrorMessage, contains('画面未发送'));
        } else {
          expect(received, hasLength(2));
          expect(reply.text, '已看到副屏画面。');
          final messages = received.last['messages'] as List;
          final result = messages[messages.length - 2] as Map;
          expect(result['role'], 'tool');
          expect(result['tool_call_id'], 'screen-view');
          expect(
            jsonEncode(messages.last),
            contains('data:image/jpeg;base64,$encoded'),
          );
        }
      }, _Loopback());
    });
  }
}
