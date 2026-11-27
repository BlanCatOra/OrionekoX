import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/harness/harness.dart';
import 'package:orionekox/core/services/memory/ox_harness_memory.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

import '../data_migration/synthetic_keyed_vault.dart';

class _Binding extends AutomatedTestWidgetsFlutterBinding {
  @override
  bool get overrideHttpClient => false;
}

void main() {
  _Binding();
  const bridge = 'oxs_0000000000000032';
  late Directory dir;
  late HttpServer server;
  late OxAppProviders providers;
  late OxChatRuntimeController chat;
  late OxAgentSummary agent;
  late List<String> writes;
  Completer<void>? entered, release;

  Future<void> open() async {
    providers = OxAppProviders(
      persistence: OxPersistenceService(
        filePath: '${dir.path}/state.json',
        vaultClient: SyntheticKeyedVault(),
      ),
      harnessService: OxHarnessService.withRoot(dir),
    )..ensureBuiltinTools();
    await providers.restoreFromDiskAsync();
    chat = OxChatRuntimeController(
      appProviders: providers,
      seedInitialDemo: false,
    );
  }

  setUp(() async {
    entered = release = null;
    dir = await Directory.systemTemp.createTemp('ox_adopt_');
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    writes = [];
    server.listen((req) async {
      final response = req.response;
      response.headers.contentType = ContentType.json;
      if (req.method != 'GET') {
        writes.add('${req.method} ${req.uri.path}');
        response.statusCode = 405;
      } else if (req.uri.path == '/v1/sessions/$bridge') {
        response.write(
          jsonEncode({
            'ok': true,
            'session': {
              'session_id': bridge,
              'native_session': 'pi-test-session',
              'harness': 'pi',
              'cwd': '/project',
              'model': 'sample',
              'agent': '',
              'turn_count': 1,
              'terminal_sync': true,
              'terminal_settings': {
                'ready': true,
                'system_empty': true,
                'default_cwd': true,
                'busy': false,
                'transport': 'pi-json',
                'interactive_permissions': false,
                'receipt': 'a' * 64,
              },
            },
          }),
        );
      } else if (req.uri.path == '/v1/sessions/$bridge/continuations') {
        if (entered != null && !entered!.isCompleted) entered!.complete();
        await release?.future;
        final after = int.parse(req.uri.queryParameters['after']!);
        response.write(
          jsonEncode({
            'ok': true,
            'session_id': bridge,
            'harness': 'pi',
            'retained_after': 0,
            'next_after': 1,
            'has_more': false,
            'continuations': [
              if (after == 0)
                {
                  'seq': 1,
                  'turn_id': 'b' * 32,
                  'status': 'completed',
                  'created_at': 1700000000,
                  'finished_at': 1700000001,
                  'user_text': 'Terminal history',
                  'assistant_text': 'Original reply',
                },
            ],
          }),
        );
      } else {
        response.statusCode = 404;
      }
      await response.close();
    });
    await open();
    agent = OxAgentSummary(
      id: 'desk',
      name: 'Desk',
      harness: 'pi',
      harnessModel: 'sample',
      harnessEndpoint: 'http://127.0.0.1:${server.port}',
      harnessToken: 'fixture-connection',
    );
    providers.upsertAgent(agent);
    chat.saveDraft('Unsent mobile draft');
  });
  tearDown(() async {
    if (release != null && !release!.isCompleted) release!.complete();
    chat.dispose();
    providers.dispose();
    await server.close(force: true);
    await dir.delete(recursive: true);
  });

  test('预览与接入保留当前聊天、Agent 和草稿，冷启接回同一条电脑会话', () async {
    final original = chat.activeSessionId,
        originalAgent = providers.currentAgentId;
    final before = chat.sessions.length;
    final preview = await chat.previewTerminalConversation(agent.id, bridge);
    expect(chat.sessions.length, before);
    final owner = await chat.acceptTerminalConversation(agent.id, preview);
    expect(chat.activeSessionId, original);
    expect(providers.currentAgentId, originalAgent);
    expect(chat.currentDraft, 'Unsent mobile draft');
    expect(chat.sessions.length, before + 1);
    expect(chat.messagesOf(owner).map((m) => m.text), [
      'Terminal history',
      'Original reply',
    ]);
    await expectLater(
      chat.acceptTerminalConversation(agent.id, preview),
      throwsA(
        isA<OxHarnessTerminalConflict>().having(
          (e) => e.existingOwner,
          'owner',
          owner,
        ),
      ),
    );
    await expectLater(
      chat.previewTerminalConversation(agent.id, bridge),
      throwsA(
        isA<OxHarnessTerminalConflict>().having(
          (e) => e.existingOwner,
          'owner',
          owner,
        ),
      ),
    );
    chat.switchSession(owner);
    expect(chat.desktopTarget?.native, 'pi-test-session');
    expect(chat.desktopAutoReceiveConfigured, isTrue);
    expect(chat.activeEffectiveModel, 'sample');
    await providers.persistence!.flush(throwOnError: true);
    chat.dispose();
    providers.dispose();
    await open();
    expect(chat.desktopTarget?.native, 'pi-test-session');
    expect(chat.activeSession.desktopDirectory, '/project');
    chat.updateActiveSessionBinding(agentId: 'other', modelOverride: 'other');
    expect(chat.activeSession.agentId, agent.id);
    expect(
      chat.updateSessionMemoryScope(owner, OxHarnessMemoryScope.agent),
      isFalse,
    );
    chat.saveDraft('New mobile question');
    providers.upsertAgent(agent.copyWith(harness: 'api'));
    expect(chat.desktopTarget, isNull);
    expect(
      await chat.sendMessageWithActiveConfig('New mobile question'),
      isFalse,
    );
    expect(chat.currentDraft, 'New mobile question');
    expect(chat.messagesOf(owner), hasLength(2));
    expect(writes, isEmpty);
  });

  test('确认期间离开再回到原聊天，迟到结果不创建任何会话', () async {
    final original = chat.activeSessionId;
    final preview = await chat.previewTerminalConversation(agent.id, bridge);
    entered = Completer<void>();
    release = Completer<void>();
    final accept = chat.acceptTerminalConversation(agent.id, preview);
    await entered!.future.timeout(const Duration(seconds: 3));
    chat.createSession('Other chat', agentId: agent.id);
    chat.switchSession(original);
    release!.complete();
    await expectLater(accept, throwsA(isA<OxHarnessException>()));
    expect(chat.sessions.any((s) => s.id == preview.suggestedOwner), isFalse);
    expect(chat.currentDraft, 'Unsent mobile draft');
    expect(writes, isEmpty);
  });

  test('删除本地副本后再次接入，只恢复主机留存的轮次', () async {
    final preview = await chat.previewTerminalConversation(agent.id, bridge);
    final owner = await chat.acceptTerminalConversation(agent.id, preview);
    chat.deleteSession(owner);
    final again = await chat.previewTerminalConversation(agent.id, bridge);
    expect(await chat.acceptTerminalConversation(agent.id, again), owner);
    expect(chat.messagesOf(owner).map((r) => r.text), [
      'Terminal history',
      'Original reply',
    ]);
    expect(writes, isEmpty);
  });
}
