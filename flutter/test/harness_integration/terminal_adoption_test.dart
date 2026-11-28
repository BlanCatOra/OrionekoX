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

bool opensslAvailable() {
  try {
    return Process.runSync('openssl', ['version']).exitCode == 0;
  } on ProcessException {
    return false;
  }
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
  late bool hasHostIdentity;
  late String hostKey;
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
    hasHostIdentity = false;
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
              if (hasHostIdentity) 'continuity_public_key': hostKey,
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

  test('新地址核验原 Host 和项目后保留同一聊天，旧请求不会续发', () async {
    final key = '${dir.path}/identity.pem';
    final generated = await Process.run('openssl', [
      'genpkey', '-algorithm', 'RSA', '-pkeyopt', 'rsa_keygen_bits:2048', '-out', key,
    ]);
    expect(generated.exitCode, 0);
    final public = await Process.run('openssl', ['rsa', '-in', key, '-modulus', '-noout']);
    expect(public.exitCode, 0);
    hostKey = (public.stdout as String).trim().split('=').last.toLowerCase();

    Future<String> signed(String message) async {
      final process = await Process.start('openssl', ['dgst', '-sha256', '-sign', key]);
      final result = process.stdout.expand((chunk) => chunk)
          .map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();
      process.stdin.add(utf8.encode(message));
      await process.stdin.close();
      expect(await process.exitCode, 0);
      return result;
    }

    final oldToken = 'oxdt_${'a' * 43}', newToken = 'oxdt_${'b' * 43}';
    agent = await providers.saveHarnessConnection(
      agent,
      agent.copyWith(harnessToken: oldToken),
    );
    final preview = await chat.previewTerminalConversation(agent.id, bridge);
    final owner = await chat.acceptTerminalConversation(agent.id, preview);
    chat.switchSession(owner);
    chat.saveDraft('Notes for later');
    final oldConfig = providers.resolveHarnessConfig(agent);
    final previous = await providers.harnessService.sessions.read(owner, oldConfig);
    previous.pending = {
      'attempt': 'previous-attempt',
      'user': 'interrupted-user',
      'replayTurn': 'e' * 32,
      'rows': previous.acknowledged,
    };
    await OxHarnessFileConversationStore(
      Directory('${dir.path}/oxharness'),
    ).write(previous);

    final alias = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => alias.close(force: true));
    final endpoint = 'http://127.0.0.1:${alias.port}';
    final requests = <String>[], posts = <Map<String, dynamic>>[];
    var sameHost = false, cwd = '/project';
    alias.listen((req) async {
      final response = req.response;
      response.headers.contentType = ContentType.json;
      final path = req.uri.path;
      requests.add('${req.method} $path');
      expect(req.headers.value(HttpHeaders.authorizationHeader), 'Bearer $newToken');
      if (path == '/v1/host-identity') {
        final nonce = req.uri.queryParameters['nonce']!;
        final proof = sameHost
            ? await signed('ox-host-continuity-v1:$nonce:$newToken:$endpoint')
            : '0' * 512;
        response.write(jsonEncode({'ok': true, 'proof': proof}));
      } else if (path == '/v1/sessions/$bridge') {
        response.write(jsonEncode({
          'ok': true,
          'session': {
            'session_id': bridge, 'native_session': 'pi-test-session',
            'harness': 'pi', 'cwd': cwd, 'model': 'sample', 'agent': '',
            'terminal_sync': true, 'continuity_public_key': hostKey,
            'terminal_settings': {
              'ready': true, 'system_empty': true, 'default_cwd': true,
              'busy': false, 'transport': 'pi-json',
              'interactive_permissions': false, 'receipt': 'a' * 64,
            },
          },
        }));
      } else if (path == '/v1/sessions/$bridge/continuations') {
        expect(req.uri.queryParameters['after'], '1');
        response.write(jsonEncode({
          'ok': true, 'session_id': bridge, 'harness': 'pi',
          'retained_after': 0, 'next_after': 1, 'has_more': false, 'continuations': [],
        }));
      } else if (req.method == 'POST' && path == '/v1/sessions/$bridge/turns') {
        posts.add(jsonDecode(await utf8.decoder.bind(req).join()) as Map<String, dynamic>);
        response.writeln(jsonEncode({
          'type': 'done', 'session_id': bridge,
          'native_session': 'pi-test-session', 'text': 'Next reply',
        }));
      } else {
        response.statusCode = 404;
      }
      await response.close();
    });

    Future<void> saveEndpoint(String address, String token) async {
      final current = providers.activeAgentById(agent.id)!;
      await providers.saveHarnessConnection(
        current,
        current.copyWith(harnessEndpoint: address, harnessToken: token),
      );
    }

    Future<void> confirm() => chat.confirmTerminalConnection(
      chat.terminalReconnectTarget(owner)!,
      call: OxHarnessCall(),
    );

    await saveEndpoint(endpoint, newToken);
    await expectLater(confirm(), throwsA(isA<OxHarnessException>()));
    expect(requests, isEmpty);
    await saveEndpoint(agent.harnessEndpoint, oldToken);
    hasHostIdentity = true;
    await confirm();

    final source = chat.terminalReconnectTarget(owner)!;
    await expectLater(
      chat.verifyTerminalEndpoint(source, oldConfig.copyWith(endpoint: endpoint), call: OxHarnessCall()),
      throwsA(isA<OxHarnessException>()),
    );
    expect(requests, isEmpty);
    await saveEndpoint(endpoint, newToken);
    expect(await chat.sendMessageWithActiveConfig('Wait for verification'), isFalse);
    await expectLater(confirm(), throwsA(isA<OxHarnessException>()));
    expect(requests, ['GET /v1/host-identity']);
    sameHost = true;
    cwd = '/another-project';
    await expectLater(confirm(), throwsA(isA<OxHarnessException>()));
    expect(chat.desktopTarget, isNull);
    expect(requests, ['GET /v1/host-identity', 'GET /v1/host-identity', 'GET /v1/sessions/$bridge']);
    cwd = '/project';
    await confirm();
    final config = providers.resolveHarnessConfig(providers.activeAgentById(agent.id)!);
    final saved = await providers.harnessService.sessions.read(owner, config);
    expect(saved.continuationAfter, 1);
    expect(saved.nativeSession, 'pi-test-session');
    expect(saved.pending, isNull);
    expect(saved.retiredTerminalInputs, {'interrupted-user'});
    expect(posts, isEmpty);
    expect(writes, isEmpty);

    await providers.persistence!.flush(throwOnError: true);
    chat.dispose();
    providers.dispose();
    await open();
    expect(chat.activeSessionId, owner);
    expect(chat.currentDraft, 'Notes for later');
    expect(chat.messages.map((m) => m.text), ['Terminal history', 'Original reply']);
    final target = chat.desktopTarget!;
    expect(target.endpoint, endpoint);
    expect(chat.desktopSyncEnabled(target), isTrue);
    expect((await chat.readDesktopContinuation(target)).page.after, 1);
    final done = Completer<void>();
    void completed() {
      if (chat.messages.lastOrNull?.deliveryState == 'sent' &&
          chat.messages.lastOrNull?.text == 'Next reply' && !done.isCompleted) {
        done.complete();
      }
    }
    chat.addListener(completed);
    try {
      expect(await chat.sendMessageWithActiveConfig('New question'), isTrue);
      await done.future.timeout(const Duration(seconds: 5));
    } finally {
      chat.removeListener(completed);
    }
    expect(posts.single, {
      'text': 'New question',
      'terminal_receipt': 'a' * 64,
      'timeout': 600,
      'resume_event_stream': true,
    });
    expect(chat.activeSessionId, owner);
  }, skip: !opensslAvailable());
}
