import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/desktop/ox_desktop_window_control.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

void main() {
  final helper = Platform.environment['OX_TEST_WINDOW_CONTROL'];
  final fixture = Platform.environment['OX_TEST_WINDOW_FIXTURE'];

  test(
    '聊天操作选中的窗口，同一 Agent 的另一会话和接管后的会话没有该工具',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final app = await Process.start(fixture!, []);
      final lines = StreamIterator(
        app.stdout.transform(utf8.decoder).transform(const LineSplitter()),
      );
      addTearDown(() async {
        app.kill();
        await app.exitCode;
        await lines.cancel();
      });
      Future<String> readFixture() async {
        expect(
          await lines.moveNext().timeout(const Duration(seconds: 5)),
          isTrue,
        );
        return lines.current;
      }

      expect(await readFixture(), 'ready');

      final root = await Directory.systemTemp.createTemp('ox-window-chat-');
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final control = OxDesktopWindowControl(executable: helper!);
      final providers = OxAppProviders(
        persistence: OxPersistenceService(filePath: '${root.path}/state.json'),
        desktopWindowControl: control,
      )..ensureBuiltinTools();
      final chat = OxChatRuntimeController(
        appProviders: providers,
        seedInitialDemo: false,
      );
      addTearDown(() async {
        chat.dispose();
        providers.dispose();
        await server.close(force: true);
        await root.delete(recursive: true);
      });
      providers.upsertProvider(
        OxProviderConfig(
          id: 'form',
          name: 'Form',
          endpoint: 'http://127.0.0.1:${server.port}/v1',
          models: const ['form'],
          selectedModel: 'form',
        ),
      );
      const agent = OxAgentSummary(
        id: 'editor',
        name: '编辑',
        providerId: 'form',
        model: 'form',
      );
      providers.upsertAgent(agent);
      chat.createSession('写便签', agentId: agent.id);
      final owner = (agentId: agent.id, sessionId: chat.activeSessionId);
      final deadline = Stopwatch()..start();
      List<OxSharedWindow> windows = [];
      do {
        windows = await control.browse(owner);
        if (windows.any((w) => w.title == 'Ox AT-SPI Fixture A')) break;
        await Future<void>.delayed(const Duration(milliseconds: 120));
      } while (deadline.elapsed < const Duration(seconds: 7));
      await control.select(
        owner,
        windows.firstWhere((w) => w.title == 'Ox AT-SPI Fixture A'),
      );

      final offered = <bool>[];
      Object? serviceError;
      var step = 0;
      server.listen((request) async {
        try {
          final body =
              jsonDecode(await utf8.decoder.bind(request).join()) as Map;
          offered.add(
            (body['tools'] as List? ?? []).any(
              (t) => t['function']['name'] == 'desktop_control',
            ),
          );
          final message = (body['messages'] as List).last;
          Map<String, dynamic>? args;
          if (step == 0 || step == 2) {
            args = {'action': 'snapshot'};
          } else if (step == 1 || step == 3) {
            final snap = jsonDecode(message['content'] as String);
            final nodes = snap['elements'] as List;
            expect(nodes.any((n) => n['name'] == 'Input B'), isFalse);
            final edit = step == 1;
            final target = nodes.singleWhere(
              (n) => n['name'] == (edit ? 'Input A' : 'Action A'),
            );
            args = {
              'action': edit ? 'type' : 'click',
              'snapshot': snap['snapshot'],
              'element': target['id'],
              if (edit) 'text': '窗边的风',
            };
          }
          step++;
          final delta = args == null
              ? {'content': '已保存'}
              : {
                  'tool_calls': [
                    {
                      'index': 0,
                      'id': 'window_$step',
                      'type': 'function',
                      'function': {
                        'name': 'desktop_control',
                        'arguments': jsonEncode(args),
                      },
                    },
                  ],
                };
          request.response.headers.contentType = ContentType(
            'text',
            'event-stream',
            charset: 'utf-8',
          );
          request.response.write(
            'data: ${jsonEncode({
              'choices': [
                {'delta': delta, 'finish_reason': args == null ? 'stop' : 'tool_calls'},
              ],
            })}\n\ndata: [DONE]\n\n',
          );
        } catch (error) {
          serviceError = error;
          request.response.statusCode = 500;
        } finally {
          await request.response.close();
        }
      });

      expect(await chat.sendMessageWithActiveConfig('把短句填写到共享的便签'), isTrue);
      expect(serviceError, isNull);
      expect(chat.messages.last.text, '已保存');
      expect(await readFixture(), 'changed A 窗边的风');
      expect(await readFixture(), 'clicked A');
      expect(offered.take(5), everyElement(isTrue));
      chat.createSession('另一份便签', agentId: agent.id);
      expect(await chat.sendMessageWithActiveConfig('继续'), isTrue);
      expect(offered.last, isFalse);
      chat.switchSession(owner.sessionId);
      control.release();
      expect(await chat.sendMessageWithActiveConfig('继续'), isTrue);
      expect(offered.last, isFalse);
    },
    skip: helper == null || fixture == null
        ? 'Requires the bundled Linux helper and the isolated GTK fixture.'
        : false,
  );
}
