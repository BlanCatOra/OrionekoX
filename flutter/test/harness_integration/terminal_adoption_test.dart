import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/services/harness/harness.dart';
import 'package:orionekox/core/services/memory/ox_harness_memory.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';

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

  const question = 'Read the reference.';
  const draft = 'Draft for the next question.';
  const partialText = 'The reference starts here. ';
  const fullText = 'The reference starts here. The text is complete.';
  final replayTurn = 'e' * 32;
  final replayPath = '/v1/sessions/$bridge/turns/$replayTurn';
  Future<String> parkReply({
    required bool partial,
    required List<String> routes,
    required int Function() replayStatus,
  }) async {
    final preview = await chat.previewTerminalConversation(agent.id, bridge);
    final owner = await chat.acceptTerminalConversation(agent.id, preview);
    chat.switchSession(owner);
    final finishOriginal = Completer<void>();
    addTearDown(() {
      if (!finishOriginal.isCompleted) finishOriginal.complete();
    });
    sourceRequest = (request) async {
      final path = request.uri.path;
      if (path != replayPath && path != '/v1/sessions/$bridge/turns') {
        return false;
      }
      routes.add('${request.method} ${request.uri}');
      final response = request.response;
      final receiving = request.method == 'POST';
      if (!receiving) response.statusCode = replayStatus();
      if (response.statusCode == HttpStatus.ok) {
        response.bufferOutput = false;
        response.headers.contentType = ContentType('application', 'x-ndjson');
        response.headers.set('x-ox-turn-id', replayTurn);
        final events = [
          if (partial) ...[
            {'type': 'text', 'text': partialText},
            {'type': 'tool_call', 'name': 'read', 'id': 'read-1', 'arguments': '{}'},
          ] else
            {'type': 'status', 'state': 'running'},
          if (!receiving) ...[
            if (partial)
              {'type': 'tool_result', 'name': 'read', 'id': 'read-1', 'content': 'Reference'},
            {'type': 'done', 'text': fullText, 'native_session': 'pi-test-session'},
          ],
        ];
        for (final (index, event) in events.indexed) {
          response.writeln(jsonEncode({
            ...event, 'session_id': bridge, 'event_seq': index + 1,
          }));
        }
        await response.flush();
        if (receiving) await finishOriginal.future;
      }
      await response.close();
      return true;
    };
    expect(await chat.sendMessageWithActiveConfig(question), isTrue);
    await waitFor('原轮次收到事件', () =>
      partial ? chat.messages.last.toolChain.isNotEmpty : chat.lastHarnessStatus == 'running');
    chat.saveDraft(draft);
    chat.flushDraftNow();
    finishOriginal.complete();
    await waitFor('原轮次等待续收', () => chat.hasParkedTerminalReply);
    return owner;
  }

  for (final partial in [true, false]) {
    testWidgets(
      partial
          ? '窄屏从有正文的回复核验原地址并续收原轮次'
          : '窄屏从空回复重试，Host 过期后释放输入并保留草稿',
      (tester) async {
        tester.view.physicalSize = const Size(320, 700);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        var status = HttpStatus.unauthorized;
        if (partial) {
          hostKey = 'b' * 512;
          hasHostIdentity = true;
        }
        final routes = <String>[];
        final owner = (await tester.runAsync(() => parkReply(
          partial: partial, routes: routes, replayStatus: () => status,
        )))!;
        final reply = chat.messages.last;
        final tools = reply.toolChain.map((trace) => trace.id).toList();
        await tester.pumpWidget(OxMotionScope(
          config: const OxMotionConfig(reduceMotion: true),
          child: OxThemeScope(
            tokens: OxThemes.paperInk,
            child: MaterialApp(
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(2)),
                child: child!,
              ),
              home: ChatWorkbenchPage(providers: providers, runtime: chat),
            ),
          ),
        ));
        await tester.pumpAndSettle();
        expect(find.text('电脑回复待续收'), findsOneWidget);
        expect(find.text('重新生成'), findsNothing);
        expect(find.text('重生成'), findsNothing);
        expect(tester.widget<EditableText>(find.byType(EditableText)).controller.text, draft);

        Future<void> tap(String label) async {
          final button = find.text(label).last;
          await tester.ensureVisible(button);
          await tester.tap(button);
          await tester.pumpAndSettle();
        }
        await tap('继续接收');
        expect(find.text('更换电脑连接'), findsOneWidget);
        if (partial) {
          final settings = find.text('更换电脑连接');
          await tester.ensureVisible(settings);
          await tester.pump();
          await tester.runAsync(() => tester.tap(settings));
          for (var attempt = 0;
              attempt < 30 && find.text('Harness 连接配置').evaluate().isEmpty;
              attempt++) {
            await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
            await tester.pump(const Duration(milliseconds: 30));
          }
          expect(find.text('Harness 连接配置'), findsOneWidget);
          await tester.binding.handlePopRoute();
          await tester.pumpAndSettle();
          for (var attempt = 0;
              attempt < 30 && find.text('取消本次操作').evaluate().isNotEmpty;
              attempt++) {
            await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
            await tester.pump(const Duration(milliseconds: 30));
          }
          expect(find.text('取消本次操作'), findsNothing);
        }
        await tap('结束本机等待');
        await tap('取消');
        expect(chat.parkedTerminalReplyFor(reply), isNotNull);
        expect(routes, [
          'POST /v1/sessions/$bridge/turns', 'GET $replayPath?after=${partial ? 2 : 1}',
        ]);

        status = partial ? HttpStatus.ok : HttpStatus.notFound;
        final verify = find.text('核验并继续');
        await tester.ensureVisible(verify);
        await tester.pump();
        await tester.runAsync(() async {
          await tester.tap(verify);
          await waitFor('原轮次结束', () => !chat.hasParkedTerminalReply &&
            chat.messages.last.deliveryState == (partial ? 'sent' : 'interrupted'));
        });
        await tester.pumpAndSettle();
        expect(find.text('继续接收'), findsNothing);
        expect(chat.inputBusyReason(owner), isNull);
        expect(chat.currentDraft, draft);
        expect(chat.messages.last.id, reply.id);
        expect(chat.messages.last.turnId, reply.turnId);
        expect(chat.messages.last.text, partial ? fullText : '');
        expect(chat.messages.last.toolChain.map((trace) => trace.id), tools);
        expect(routes.last, 'GET $replayPath?after=0');
        expect(routes.where((route) => route.startsWith('POST')), hasLength(1));
        if (!partial) {
          expect(find.text('远端轮次或早期事件已过期，无法续接。'), findsWidgets);
          expect(chat.retryableFailedMessage, isNull);
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.runAsync(() async {
            await persistence.flush(throwOnError: true);
            chat.dispose();
            providers.dispose();
            await open();
          });
          expect(chat.hasSavedHarnessTurn, isFalse);
          expect(chat.retryableFailedMessage, isNull);
          expect(chat.currentDraft, draft);
        }
        expect(tester.takeException(), isNull);
      },
    );
  }

  test('结束本机等待只清理这条原轮回执，写盘失败和失效操作保留等待', () async {
    final other = chat.activeSessionId;
    final routes = <String>[];
    final owner = await parkReply(
      partial: true, routes: routes, replayStatus: () => HttpStatus.forbidden,
    );
    final reply = chat.messages.last;
    final replyJson = reply.toJson();
    final config = providers.resolveHarnessConfig(agent);
    final service = providers.harnessService;
    final selected = chat.parkedTerminalReplyFor(reply)!;
    final originalRoutes = List.of(routes);
    final original = await service.sessions.read(owner, config);
    expect(original.pending?['replayTurn'], replayTurn);

    chat.stopStream();
    expect(chat.parkedTerminalReplyFor(reply), isNotNull);
    chat.switchSession(other);
    chat.switchSession(owner);
    await expectLater(
      chat.endParkedTerminalReply(selected, call: OxHarnessCall()),
      throwsA(isA<OxHarnessException>()),
    );
    final pending = chat.parkedTerminalReplyFor(reply)!;
    final cancelled = OxHarnessCall()..cancel();
    await expectLater(
      chat.endParkedTerminalReply(pending, call: cancelled),
      throwsA(isA<OxHarnessCancelledException>()),
    );
    persistence.failChatWrite = true;
    await expectLater(
      chat.endParkedTerminalReply(pending, call: OxHarnessCall()),
      throwsA(isA<OxHarnessException>()),
    );
    expect(reply.toJson(), replyJson);
    expect((await service.sessions.read(owner, config)).toJson(), original.toJson());
    persistence.failChatWrite = false;

    final alias = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => alias.close(force: true));
    alias.listen((request) async {
      routes.add('${request.method} ${request.uri}');
      request.response.statusCode = HttpStatus.notFound;
      await request.response.close();
    });
    agent = await providers.saveHarnessConnection(
      agent, agent.copyWith(harnessEndpoint: 'http://127.0.0.1:${alias.port}'),
    );
    expect(chat.terminalReconnectTarget(owner)?.connectionChanged, isTrue);

    const otherBridge = 'oxs_0000000000000033';
    const otherApproval = 'approval-33';
    const otherDraft = 'Draft in the other conversation.';
    final otherRequests = <String>[];
    final finishOther = Completer<void>();
    addTearDown(() {
      if (!finishOther.isCompleted) finishOther.complete();
    });
    final readOriginal = sourceRequest!;
    sourceRequest = (request) async {
      final path = request.uri.path;
      if (path != '/v1/sessions' && !path.startsWith('/v1/sessions/$otherBridge')) {
        return readOriginal(request);
      }
      otherRequests.add('${request.method} $path');
      await request.drain<void>();
      final response = request.response;
      if (request.method == 'POST' && path == '/v1/sessions') {
        response.statusCode = HttpStatus.created;
        response.write(jsonEncode({
          'ok': true, 'session': {'session_id': otherBridge, 'native_session': ''},
        }));
      } else if (request.method == 'POST' && path.endsWith('/turns')) {
        response.bufferOutput = false;
        response.headers.contentType = ContentType('application', 'x-ndjson');
        void event(Map<String, dynamic> fields) => response.writeln(jsonEncode({
          ...fields, 'session_id': otherBridge,
        }));
        event({'type': 'tool_call', 'name': 'search', 'id': 'search-33'});
        event({'type': 'tool_call', 'name': 'read', 'id': 'read-33'});
        event({
          'type': 'permission_request',
          'approval_id': otherApproval, 'title': 'Read',
          'detail': 'Another reference.',
        });
        await response.flush();
        await finishOther.future;
        event({'type': 'permission_answered', 'approval_id': otherApproval, 'allowed': true});
        event({'type': 'tool_result', 'name': 'search', 'id': 'search-33', 'content': 'Found.'});
        event({'type': 'tool_result', 'name': 'read', 'id': 'read-33', 'content': 'Read.'});
        event({'type': 'done', 'text': 'Other reply completed.', 'native_session': 'other-native'});
      } else {
        response.statusCode = HttpStatus.notFound;
      }
      await response.close();
      return true;
    };
    providers.upsertAgent(OxAgentSummary(
      id: 'other-desk', name: 'Other desk', harness: 'pi', harnessModel: 'sample',
      harnessEndpoint: 'http://127.0.0.1:${server.port}', harnessToken: 'other-device',
    ));
    chat.switchSession(other);
    chat.updateActiveSessionBinding(agentId: 'other-desk');
    expect(await chat.sendMessageWithActiveConfig('Search another reference.'), isTrue);
    await waitFor('其他会话出现工具审批', () => chat.hasPendingApproval(other));
    final liveReply = chat.messages.last;
    final liveTools = liveReply.toJson()['toolChain'];
    chat.saveDraft(otherDraft);
    chat.flushDraftNow();
    chat.switchSession(owner);
    await chat.endParkedTerminalReply(chat.parkedTerminalReplyFor(reply)!, call: OxHarnessCall());
    expect(routes, originalRoutes);
    expect(chat.streamingSessionId, other);
    expect(chat.hasPendingApproval(other), isTrue);
    expect(liveReply.toJson()['toolChain'], liveTools);
    expect(otherRequests, ['POST /v1/sessions', 'POST /v1/sessions/$otherBridge/turns']);
    final record = await service.sessions.read(owner, config);
    expect(record.pending, isNull);
    expect(record.retiredTerminalInputs, {reply.turnId});
    expect(record.continuationAfter, original.continuationAfter);
    expect(record.acknowledged, original.acknowledged);
    expect(chat.inputBusyReason(owner), '其他会话有任务正在执行。');
    expect(reply.terminalWaitEnded, isTrue);
    expect(reply.text, partialText);
    expect(reply.toJson()['toolChain'], replyJson['toolChain']);

    chat.switchSession(other);
    expect(chat.harnessApprovalFor(liveReply.id)?.id, otherApproval);
    finishOther.complete();
    await waitFor('其他会话正常完成', () => liveReply.deliveryState == 'sent');
    expect(liveReply.text, 'Other reply completed.');
    chat.switchSession(owner);
    expect(chat.inputBusyReason(owner), isNull);
    await providers.persistence!.flush(throwOnError: true);
    chat.dispose();
    providers.dispose();
    await open();
    expect(chat.activeSessionId, owner);
    expect(chat.hasSavedHarnessTurn, isFalse);
    expect(chat.currentDraft, draft);
    expect(chat.messages.last.terminalWaitEnded, isTrue);
    expect(chat.messages.last.text, partialText);
    chat.switchSession(other);
    expect(chat.currentDraft, otherDraft);
  });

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
