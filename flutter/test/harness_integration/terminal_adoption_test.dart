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

class _ConnectionPersistence extends OxPersistenceService {
  _ConnectionPersistence(String path)
    : super(filePath: path, vaultClient: SyntheticKeyedVault());

  bool failChatWrite = false;

  @override
  void saveCompactedChatSync(Map<String, dynamic> chat) {
    if (failChatWrite) throw const FileSystemException('Fixture write failed');
    super.saveCompactedChatSync(chat);
  }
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
  late _ConnectionPersistence persistence;
  late OxAgentSummary agent;
  late List<String> writes;
  late bool hasHostIdentity;
  late String hostKey;
  Future<bool> Function(HttpRequest)? sourceRequest;
  Completer<void>? entered, release;

  Future<void> open() async {
    persistence = _ConnectionPersistence('${dir.path}/state.json');
    providers = OxAppProviders(
      persistence: persistence,
      harnessService: OxHarnessService.withRoot(dir),
    )..ensureBuiltinTools();
    await providers.restoreFromDiskAsync();
    chat = OxChatRuntimeController(
      appProviders: providers,
      seedInitialDemo: false,
    );
  }

  Future<String> createHostIdentity() async {
    final key = '${dir.path}/identity.pem';
    final generated = await Process.run('openssl', [
      'genpkey', '-algorithm', 'RSA', '-pkeyopt', 'rsa_keygen_bits:2048', '-out', key,
    ]);
    expect(generated.exitCode, 0);
    final public = await Process.run('openssl', ['rsa', '-in', key, '-modulus', '-noout']);
    hostKey = (public.stdout as String).trim().split('=').last.toLowerCase();
    return key;
  }

  Future<String> signed(String key, String message) async {
    final process = await Process.start('openssl', ['dgst', '-sha256', '-sign', key]);
    final result = process.stdout.expand((chunk) => chunk)
        .map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();
    process.stdin.add(utf8.encode(message));
    await process.stdin.close();
    expect(await process.exitCode, 0);
    return result;
  }

  Future<void> waitFor(String description, bool Function() condition) async {
    final watch = Stopwatch()..start();
    while (!condition() && watch.elapsed < const Duration(seconds: 5)) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(condition(), isTrue, reason: description);
  }

  setUp(() async {
    entered = release = null;
    sourceRequest = null;
    hasHostIdentity = false;
    dir = await Directory.systemTemp.createTemp('ox_adopt_');
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    writes = [];
    server.listen((req) async {
      if (await sourceRequest?.call(req) == true) return;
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

  test('读取电脑身份期间替换同名会话，迟到结果不再打开旧设置', () async {
    await createHostIdentity();
    final preview = await chat.previewTerminalConversation(agent.id, bridge);
    final owner = await chat.acceptTerminalConversation(agent.id, preview);
    final target = chat.terminalReconnectTarget(owner)!;
    expect(target.connectionChanged, isFalse);

    hasHostIdentity = true;
    final identityRead = Completer<void>(), finishIdentityRead = Completer<void>();
    addTearDown(() {
      if (!finishIdentityRead.isCompleted) finishIdentityRead.complete();
    });
    sourceRequest = (request) async {
      if (request.uri.path == '/v1/sessions/$bridge' && !identityRead.isCompleted) {
        identityRead.complete();
        await finishIdentityRead.future;
      }
      return false;
    };
    final confirmation = chat.confirmTerminalConnection(target, call: OxHarnessCall());
    final rejected = expectLater(
      confirmation,
      throwsA(isA<OxHarnessException>().having(
        (error) => error.message, 'message', '所选连接已改变，请重新核验。',
      )),
    );
    await identityRead.future.timeout(const Duration(seconds: 5));
    chat.deleteSession(owner);
    final replacement = await chat.previewTerminalConversation(agent.id, bridge);
    expect(await chat.acceptTerminalConversation(agent.id, replacement), owner);
    expect(chat.terminalReconnectTarget(owner), target);
    finishIdentityRead.complete();
    await rejected;
  }, skip: !opensslAvailable());

  test('新地址核验原 Host 和项目后保留同一聊天，旧请求不会续发', () async {
    final key = await createHostIdentity();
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
            ? await signed(key, 'ox-host-continuity-v1:$nonce:$newToken:$endpoint')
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

  for (final stopAfterRebind in [false, true]) {
    test(
      stopAfterRebind
          ? '续收后停止使用新地址撤销原轮次，重启后保留中断'
          : '核验失败和保存失败都保留原轮次，重新核验后续收正文和工具',
      () async {
        final key = await createHostIdentity();
        hasHostIdentity = true;
        final oldToken = 'oxdt_${'a' * 43}', newToken = 'oxdt_${'b' * 43}';
        agent = await providers.saveHarnessConnection(
          agent, agent.copyWith(harnessToken: oldToken),
        );
        final oldConfig = providers.resolveHarnessConfig(agent);
        final preview = await chat.previewTerminalConversation(agent.id, bridge);
        final owner = await chat.acceptTerminalConversation(agent.id, preview);
        chat.switchSession(owner);

        final turn = 'e' * 32;
        final submissions = <String>[];
        final sourceEnded = Completer<void>();
        final destinationEntered = Completer<void>();
        final destinationEnded = Completer<void>();
        void unblock(Completer<void> signal) {
          if (!signal.isCompleted) signal.complete();
        }
        addTearDown(() {
          unblock(sourceEnded);
          unblock(destinationEnded);
        });

        final initial = [
          {'type': 'text', 'text': 'Existing part. '},
          {'type': 'tool_call', 'name': 'read', 'id': 'read-1', 'arguments': '{}'},
        ];
        void event(HttpResponse response, int sequence, Map<String, Object> data) {
          response.writeln(jsonEncode({
            ...data, 'session_id': bridge, 'event_seq': sequence,
          }));
        }
        void startTurn(HttpResponse response) {
          response.bufferOutput = false;
          response.headers.contentType =
              ContentType('application', 'x-ndjson', charset: 'utf-8');
          response.headers.set('x-ox-turn-id', turn);
          for (final (i, item) in initial.indexed) {
            event(response, i + 1, item);
          }
        }

        sourceRequest = (req) async {
          if (req.method == 'POST' && req.uri.path.endsWith('/turns')) {
            final body = jsonDecode(await utf8.decoder.bind(req).join()) as Map;
            submissions.add(body['text'] as String);
            startTurn(req.response);
            await req.response.flush();
            await sourceEnded.future;
          } else if (req.uri.path.endsWith('/turns/$turn')) {
            req.response.statusCode = HttpStatus.unauthorized;
          } else {
            return false;
          }
          await req.response.close();
          return true;
        };

        const question = 'Read the example.';
        expect(await chat.sendMessageWithActiveConfig(question), isTrue);
        await waitFor('收到原始工具事件', () => chat.messages.lastOrNull?.toolChain.isNotEmpty == true);
        final replyId = chat.messages.last.id;
        final traceId = chat.messages.last.toolChain.single.id;
        chat.saveDraft('A separate local draft.');
        chat.flushDraftNow();
        final source = chat.terminalReconnectTarget(owner)!;
        expect(source.connectionChanged, isFalse);
        await chat.confirmTerminalConnection(source, call: OxHarnessCall());
        expect(chat.messages.last.deliveryState, 'streaming');
        sourceEnded.complete();
        await waitFor('原地址停挂', () => chat.messages.last.deliveryState == 'interrupted');
        expect(chat.messages.last.text, 'Existing part. ');
        expect(chat.messages.last.toolChain.single.id, traceId);
        expect(await chat.sendMessageWithActiveConfig('Another question.'), isFalse);

        final alias = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => alias.close(force: true));
        final address = 'http://127.0.0.1:${alias.port}';
        final routes = <String>[];
        var validProof = stopAfterRebind;
        alias.listen((request) async {
          expect(request.headers.value(HttpHeaders.authorizationHeader), 'Bearer $newToken');
          final response = request.response;
          final path = request.uri.path;
          routes.add('${request.method} $path');
          if (path == '/v1/host-identity') {
            final nonce = request.uri.queryParameters['nonce']!;
            final proof = validProof
                ? await signed(key, 'ox-host-continuity-v1:$nonce:$newToken:$address')
                : '0' * 512;
            response.write(jsonEncode({'ok': true, 'proof': proof}));
          } else if (path == '/v1/sessions/$bridge') {
            response.write(jsonEncode({
              'ok': true,
              'session': {
                'session_id': bridge, 'native_session': 'pi-test-session',
                'harness': 'pi', 'cwd': '/project', 'model': 'sample', 'agent': '',
                'terminal_sync': true, 'continuity_public_key': hostKey,
                'terminal_settings': {
                  'ready': true, 'system_empty': true, 'default_cwd': true,
                  'busy': true, 'transport': 'pi-json',
                  'interactive_permissions': false, 'receipt': 'a' * 64,
                },
              },
            }));
          } else if (path == '/v1/sessions/$bridge/turns/$turn') {
            if (request.method == 'GET') {
              expect(request.uri.queryParameters['after'], '0');
              startTurn(response);
              await response.flush();
              destinationEntered.complete();
              await destinationEnded.future;
              if (!stopAfterRebind) {
                event(response, 3, {
                  'type': 'tool_result', 'name': 'read', 'id': 'read-1',
                  'content': 'fixture read',
                });
                event(response, 4, {
                  'type': 'done', 'native_session': 'pi-test-session',
                  'text': 'Existing part. Finished.',
                });
              }
            }
          } else {
            response.statusCode = HttpStatus.notFound;
          }
          await response.close();
        });

        agent = await providers.saveHarnessConnection(
          agent, agent.copyWith(harnessEndpoint: address, harnessToken: newToken),
        );
        final newConfig = providers.resolveHarnessConfig(agent);
        final service = providers.harnessService;
        Future<void> confirm() => chat.confirmTerminalConnection(
          chat.terminalReconnectTarget(owner)!, call: OxHarnessCall(),
        );
        if (!stopAfterRebind) {
          await expectLater(confirm(), throwsA(isA<OxHarnessException>()));
          expect(routes, ['GET /v1/host-identity']);
          validProof = true;
          persistence.failChatWrite = true;
          await expectLater(
            confirm(),
            throwsA(isA<OxHarnessException>().having(
              (e) => e.message, 'message', '无法保存电脑连接，请重试。',
            )),
          );
          expect((await service.sessions.read(owner, oldConfig)).pending?['replayTurn'], turn);
          expect((await service.sessions.read(owner, newConfig)).pending, isNull);
          expect(chat.desktopTarget, isNull);
          expect(chat.messages.last.text, 'Existing part. ');
          expect(destinationEntered.isCompleted, isFalse);
          persistence.failChatWrite = false;
        }

        await confirm();
        await destinationEntered.future.timeout(const Duration(seconds: 5));
        expect(await chat.sendMessageWithActiveConfig('Stop duplicate input.'), isFalse);
        final rebound = await service.sessions.read(owner, newConfig);
        expect(rebound.pending?['replayTurn'], turn);
        expect(rebound.continuationAfter, 1);
        if (stopAfterRebind) {
          chat.stopStream();
          await waitFor('新地址收到停止请求', () => routes.contains('DELETE /v1/sessions/$bridge/turns/$turn'));
        }
        destinationEnded.complete();
        final finalState = stopAfterRebind ? 'interrupted' : 'sent';
        await waitFor('原回复达到终态', () => chat.messages.last.deliveryState == finalState);
        expect(chat.messages.last.id, replyId);
        expect(chat.messages.last.toolChain.single.id, traceId);
        expect(chat.messages.last.toolChain.single.callId, 'read-1');
        expect(chat.messages.last.text, stopAfterRebind ? 'Existing part. ' : 'Existing part. Finished.');
        await providers.persistence!.flush(throwOnError: true);
        chat.dispose();
        providers.dispose();
        await open();
        expect(chat.activeSessionId, owner);
        expect(chat.currentDraft, 'A separate local draft.');
        expect(chat.messages.last.deliveryState, finalState);
        expect(chat.messages.where((row) => row.isUser).map((row) => row.text), ['Terminal history', question]);
        expect(routes.where((route) => route == 'GET /v1/sessions/$bridge/turns/$turn'), hasLength(1));
        expect(submissions, [question]);
      },
      skip: !opensslAvailable(),
    );
  }
}
