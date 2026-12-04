import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/app/ox_router.dart';
import 'package:orionekox/app/ox_shell.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/services/agents/ox_agent_presence.dart';
import 'package:orionekox/core/services/harness/harness.dart';
import 'package:orionekox/core/services/harness/harness_connection_code.dart';
import 'package:orionekox/core/services/memory/ox_harness_memory.dart';
import 'package:orionekox/core/services/ox_notification_sync_service.dart'
    show OxChatTaskRef;
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/workflows/ox_workflow_store.dart';
import 'package:orionekox/core/widgets/ox_button.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_text_field.dart';
import 'package:orionekox/core/widgets/ox_v4_effects.dart' show OxOtpCapsuleInput;
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';
import 'package:orionekox/features/cross_platform/remote_conversations.dart';
import 'package:orionekox/features/integrations/workflow_runtime.dart';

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
  late Map<String, String> projectDirectories;
  late bool hasHostIdentity, interactivePermissions, chatOwnedByShell;
  late String hostKey;
  Future<bool> Function(HttpRequest)? sourceRequest;
  Completer<void>? entered, release;

  String nativeSessionFor(String id) =>
      id == bridge ? 'pi-test-session' : 'pi-$id';

  Future<void> open() async {
    persistence = _ConnectionPersistence('${dir.path}/state.json');
    providers = OxAppProviders(
      persistence: persistence,
      harnessService: OxHarnessService.withRoot(dir, routeVault: SyntheticKeyedVault()),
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

  Future<void> waitFor(
    String description,
    FutureOr<bool> Function() condition, {
    Duration timeout = const Duration(seconds: 5),
  }) async {
    final watch = Stopwatch()..start();
    var reached = await condition();
    while (!reached && watch.elapsed < timeout) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
      reached = await condition();
    }
    expect(reached, isTrue, reason: description);
  }

  Widget remoteConversationsPage({
    ValueChanged<OxChatTaskRef>? onOpen,
    ValueChanged<String>? onOpenSession,
  }) => OxMotionScope(
    config: const OxMotionConfig(reduceMotion: true),
    child: OxThemeScope(
      tokens: OxThemes.paperInk,
      child: MaterialApp(
        home: OxPageScaffold(
          title: '远程会话',
          children: [
            OxRemoteConversations(
              providers: providers,
              runtime: chat,
              onOpen: onOpen,
              onOpenSession: onOpenSession,
            ),
          ],
        ),
      ),
    ),
  );

  setUp(() async {
    entered = release = null;
    sourceRequest = null;
    hasHostIdentity = false;
    interactivePermissions = false;
    chatOwnedByShell = false;
    dir = await Directory.systemTemp.createTemp('ox_adopt_');
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    writes = [];
    projectDirectories = {bridge: '/project'};
    server.listen((req) async {
      if (await sourceRequest?.call(req) == true) return;
      final response = req.response;
      response.headers.contentType = ContentType.json;
      final segments = req.uri.pathSegments;
      final id = segments.length >= 3 ? segments[2] : '';
      final directory = projectDirectories[id];
      if (req.method != 'GET') {
        writes.add('${req.method} ${req.uri.path}');
        response.statusCode = 405;
      } else if (directory != null && req.uri.path == '/v1/sessions/$id') {
        response.write(
          jsonEncode({
            'ok': true,
            'session': {
              'session_id': id,
              'native_session': nativeSessionFor(id),
              'harness': 'pi',
              'cwd': directory,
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
                'interactive_permissions': interactivePermissions,
                'receipt': 'a' * 64,
              },
            },
          }),
        );
      } else if (directory != null &&
          req.uri.path == '/v1/sessions/$id/continuations') {
        if (entered != null && !entered!.isCompleted) entered!.complete();
        await release?.future;
        final after = int.parse(req.uri.queryParameters['after']!);
        response.write(
          jsonEncode({
            'ok': true,
            'session_id': id,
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
    if (!chatOwnedByShell) chat.dispose();
    providers.dispose();
    await server.close(force: true);
    for (var i = 0; i < 5; i++) {
      try {
        if (await dir.exists()) await dir.delete(recursive: true);
        break;
      } on FileSystemException {
        if (i == 4) break;
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    }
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

  testWidgets('窄屏远程列表在续聊前后区分同名项目', (tester) async {
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const westBridge = 'oxs_0000000000000033';
    projectDirectories = {
      bridge: '/work/east/team/app',
      westBridge: '/work/west/team/app',
    };
    final owners = <String, String>{};
    await tester.runAsync(() async {
      for (final (id, branch) in [(bridge, 'east'), (westBridge, 'west')]) {
        final receiver = OxAgentSummary(
          id: 'desk-$branch',
          name: 'Workspace',
          harness: agent.harness,
          harnessEndpoint: agent.harnessEndpoint,
          harnessToken: agent.harnessToken,
          harnessCwd: projectDirectories[id]!,
          harnessModel: agent.harnessModel,
        );
        providers.upsertAgent(receiver);
        final preview = await chat.previewTerminalConversation(receiver.id, id);
        owners[branch] = await chat.acceptTerminalConversation(receiver.id, preview);
      }
    });

    OxChatTaskRef? task;
    await tester.pumpWidget(remoteConversationsPage(
      onOpenSession: chat.switchSession,
      onOpen: (reply) => task = reply,
    ));
    await tester.pumpAndSettle();
    final cli = oxHarnessLabel('pi');
    Finder project(String branch) =>
        find.textContaining('$branch/team/app\n$cli · sample');

    Future<void> expectVisibleProject(String branch) async {
      final label = project(branch);
      expect(label, findsOneWidget);
      await tester.ensureVisible(label);
      final text = tester.widget<Text>(label).data!;
      final offset = text.indexOf(branch);
      expect(
        tester.renderObject<RenderParagraph>(label).getBoxesForSelection(
          TextSelection(baseOffset: offset, extentOffset: offset + branch.length),
        ),
        isNotEmpty,
      );
    }

    expect(find.text('Terminal history'), findsNWidgets(2));
    expect(find.text('已完成'), findsNWidgets(2));
    for (final branch in owners.keys) {
      await expectVisibleProject(branch);
      await tester.tap(project(branch));
      expect(task?.session, owners[branch]);
      final history = chat.messagesOf(owners[branch]!).last;
      expect(history.fromTranscript, isTrue);
      expect(task?.message, history.id);
    }

    await tester.runAsync(() async {
      sourceRequest = (request) async {
        final segments = request.uri.pathSegments;
        if (request.method != 'POST' ||
            segments.length != 4 ||
            segments.last != 'turns' ||
            !projectDirectories.containsKey(segments[2])) {
          return false;
        }
        final id = segments[2];
        await request.drain<void>();
        request.response.headers.set('x-ox-turn-id', 'c' * 32);
        request.response.writeln(jsonEncode({
          'type': 'done',
          'session_id': id,
          'native_session': nativeSessionFor(id),
          'text': 'Work continued',
          'event_seq': 1,
        }));
        await request.response.close();
        return true;
      };
      for (final owner in owners.values) {
        chat.switchSession(owner);
        expect(await chat.sendMessageWithActiveConfig('Continue review'), isTrue);
        await waitFor(
          '手机回复已完成',
          () => chat.messages.last.deliveryState == 'sent',
        );
      }
    });
    await tester.pumpAndSettle();

    expect(find.text('Terminal history'), findsNWidgets(2));
    expect(find.text('已完成'), findsNWidgets(2));
    for (final branch in owners.keys) {
      await expectVisibleProject(branch);
      await tester.tap(project(branch));
      expect(task?.session, owners[branch]);
      final reply = chat.messagesOf(owners[branch]!).last;
      expect(reply.fromTranscript, isFalse);
      expect(task?.message, reply.id);
    }
    expect(tester.takeException(), isNull);
  });

  test('终端接入的失败回复在冷启后重新发送，保留电脑会话和草稿', () async {
    final preview = await chat.previewTerminalConversation(agent.id, bridge);
    final owner = await chat.acceptTerminalConversation(agent.id, preview);
    chat.switchSession(owner);
    final count = chat.sessions.length;
    const input = 'Read the linked project';
    const error = '模型暂时不可用。';
    final submitted = <String>[];
    sourceRequest = (request) async {
      if (request.uri.path != '/v1/sessions/$bridge/turns') return false;
      expect(request.method, 'POST');
      final body = jsonDecode(await utf8.decoder.bind(request).join()) as Map;
      submitted.add(body['text'] as String);
      request.response.headers.set(
        'x-ox-turn-id', (submitted.length == 1 ? 'c' : 'd') * 32,
      );
      request.response.writeln(jsonEncode(
        submitted.length == 1
            ? {'type': 'error', 'session_id': bridge, 'message': error,
                'terminal_retry': true, 'event_seq': 1}
            : {'type': 'done', 'session_id': bridge, 'text': 'Original work continued',
                'native_session': 'pi-test-session', 'event_seq': 1},
      ));
      await request.response.close();
      return true;
    };

    expect(await chat.sendMessageWithActiveConfig(input), isTrue);
    await waitFor('Host 原轮次已结束', () => chat.messages.last.deliveryState != 'streaming');
    expect(chat.messages.last.deliveryState, 'failed');
    expect(chat.messages.last.harnessError, error);
    expect(chat.hasParkedTerminalReply, isFalse);
    final failedReplyId = chat.messages.last.id;
    final questionId = chat.messages.last.turnId;
    chat.saveDraft('Next question draft');
    chat.flushDraftNow();
    await persistence.flush(throwOnError: true);
    chat.dispose();
    providers.dispose();
    await open();

    expect(chat.activeSessionId, owner);
    expect(chat.canResendTerminalReply(chat.messages.last), isTrue);
    expect(await chat.regenerateMessage(failedReplyId), isTrue);
    await waitFor('原会话的重试已经结束', () => chat.messages.last.deliveryState != 'streaming');
    expect(
      chat.messages.last.deliveryState,
      'sent',
      reason: '${chat.messages.last.harnessError} ${chat.messages.last.text}; '
          'submitted: $submitted; other writes: $writes',
    );
    expect(chat.activeSessionId, owner);
    expect(chat.sessions, hasLength(count));
    expect(chat.messages, hasLength(4));
    expect(chat.messages.last.text, 'Original work continued');
    expect(chat.desktopTarget?.native, 'pi-test-session');
    expect(chat.messages.last.turnId, questionId);
    expect(chat.messages.where((row) => row.isUser && row.text == input), hasLength(1));
    expect(chat.currentDraft, 'Next question draft');
    expect(submitted, [input, input]);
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

  group('备用电脑连接', () {
    const sessionPath = '/v1/sessions/$bridge';
    const alternatePrefix = '/project-share';
    final primaryToken = 'oxdt_${'A' * 43}';
    final backupToken = 'oxdt_${'B' * 43}';
    final approvalId = '9' * 32;
    final events = [
      {'type': 'text', 'text': partialText},
      {'type': 'tool_call', 'name': 'read', 'id': 'read-1', 'arguments': '{}'},
      {'type': 'permission_request', 'approval_id': approvalId, 'title': 'Read file', 'detail': 'Read the reference'},
      {'type': 'permission_answered', 'approval_id': approvalId, 'allowed': true},
      {'type': 'tool_result', 'name': 'read', 'id': 'read-1', 'content': 'Reference'},
      {'type': 'done', 'text': fullText, 'native_session': 'pi-test-session'},
    ];
    late String endpoint, alternateOrigin, owner, requestId;
    late List<String> alternateCalls, submissions;
    late List<({String requestId, Map<String, dynamic> body})> backupSubmissions;
    late Completer<void> received, approved, closePrimaryStream;
    Future<void> Function()? beforeBackupSession;
    late bool revoked, sameHost, sameProject, sameNative, hideBackupHeaders, backupDisconnected;
    late int? backupTurnStatus;
    late int backupStopStatus;

    void writeEvent(HttpResponse response, int index) {
      response.writeln(jsonEncode({
        ...events[index], 'event_seq': index + 1, 'session_id': bridge,
      }));
    }

    void startStream(HttpResponse response) {
      response.bufferOutput = false;
      response.headers.contentType = ContentType('application', 'x-ndjson');
      response.headers.set('X-Ox-Turn-Id', replayTurn);
    }

    Future<void> streamTurn(HttpResponse response, int after) async {
      startStream(response);
      for (var index = after; index < 3; index++) {
        writeEvent(response, index);
      }
      response.writeln();
      await response.flush();
      await approved.future;
      for (var index = 3; index < events.length; index++) {
        writeEvent(response, index);
      }
    }

    setUp(() async {
      final original = providers.activeAgentById(agent.id)!;
      agent = await providers.saveHarnessConnection(original, original.copyWith(harnessToken: primaryToken));
      final key = await createHostIdentity();
      hasHostIdentity = interactivePermissions = true;
      final preview = await chat.previewTerminalConversation(agent.id, bridge);
      owner = await chat.acceptTerminalConversation(agent.id, preview);
      chat.switchSession(owner);
      final alternate = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      alternateOrigin = 'http://127.0.0.1:${alternate.port}';
      endpoint = '$alternateOrigin$alternatePrefix';
      alternateCalls = [];
      submissions = [];
      backupSubmissions = [];
      requestId = '';
      received = Completer<void>();
      approved = Completer<void>();
      closePrimaryStream = Completer<void>();
      addTearDown(() async {
        if (!closePrimaryStream.isCompleted) closePrimaryStream.complete();
        if (!approved.isCompleted) approved.complete();
        await alternate.close(force: true);
      });
      revoked = hideBackupHeaders = backupDisconnected = false;
      sameHost = sameProject = sameNative = true;
      backupTurnStatus = null;
      backupStopStatus = HttpStatus.ok;
      beforeBackupSession = null;
      alternate.listen((req) async {
        final response = req.response;
        expect(req.uri.path, startsWith('$alternatePrefix/'));
        final path = req.uri.path.substring(alternatePrefix.length);
        alternateCalls.add('${req.method} ${req.uri.replace(path: path)}');
        if (backupDisconnected) {
          final socket = await response.detachSocket(writeHeaders: false);
          socket.destroy();
          return;
        }
        final auth = req.headers.value(HttpHeaders.authorizationHeader);
        if (path == '/v1/pairing/redeem') {
          expect(req.method, 'POST');
          expect(auth, isNull);
          expect(jsonDecode(await utf8.decoder.bind(req).join()), {'code': '372615', 'name': 'Test receiver'});
          response.statusCode = HttpStatus.created;
          response.write(jsonEncode({
            'ok': true,
            'device': {'id': 'oxd_1234567890abcdef', 'name': 'Test receiver'},
            'token': backupToken,
          }));
        } else {
          expect(auth, 'Bearer $backupToken');
          if (revoked) {
            response.statusCode = HttpStatus.unauthorized;
          } else if (path == '/v1/host-identity') {
            final nonce = req.uri.queryParameters['nonce']!;
            final signedEndpoint = sameHost ? endpoint : '$endpoint/wrong';
            final proof = await signed(key, 'ox-host-continuity-v1:$nonce:$backupToken:$signedEndpoint');
            response.write(jsonEncode({'ok': true, 'proof': proof}));
          } else if (path == sessionPath) {
            await beforeBackupSession?.call();
            response.write(jsonEncode({
              'ok': true,
              'session': {
                'session_id': bridge, 'native_session': sameNative ? 'pi-test-session' : 'another-session', 'harness': 'pi',
                'cwd': sameProject ? '/project' : '/different-project', 'model': 'sample', 'agent': '',
                'terminal_sync': true, 'continuity_public_key': hostKey,
                'terminal_settings': {
                  'ready': true, 'system_empty': true, 'default_cwd': true,
                  'interactive_permissions': true, 'transport': 'pi-json', 'receipt': 'a' * 64,
                },
              },
            }));
          } else if (path == '$sessionPath/turns') {
            expect(req.method, 'POST');
            requestId = req.headers.value('X-Ox-Turn-Request-Id')!;
            backupSubmissions.add((
              requestId: requestId,
              body: jsonDecode(await utf8.decoder.bind(req).join()) as Map<String, dynamic>,
            ));
            if (backupTurnStatus case final status?) {
              response.statusCode = status;
            } else if (hideBackupHeaders) {
              final socket = await response.detachSocket(writeHeaders: false);
              socket.destroy();
              return;
            } else {
              await streamTurn(response, 0);
            }
          } else if (path == '$sessionPath/turn-requests/$requestId' || path == replayPath) {
            expect(requestId, isNotEmpty);
            if (req.method == 'DELETE') {
              expect(req.uri.hasQuery, isFalse);
              response.statusCode = backupStopStatus;
              response.write(jsonEncode({'ok': backupStopStatus == HttpStatus.ok}));
            } else {
              expect(req.method, 'GET');
              await streamTurn(response, int.parse(req.uri.queryParameters['after']!));
            }
          } else if (path == '$sessionPath/permissions/$approvalId') {
            expect(req.method, 'POST');
            expect(jsonDecode(await utf8.decoder.bind(req).join()), {'decision': 'allow_once'});
            response.write(jsonEncode({'ok': true}));
            approved.complete();
          } else {
            response.statusCode = HttpStatus.notFound;
          }
        }
        await response.close();
      });
    });

    Future<void> pair() async {
      final target = chat.terminalReconnectTarget(owner)!;
      await chat.pairTerminalReplayRoute(target,
        endpoint: endpoint, code: '372615', name: 'Test receiver', call: OxHarnessCall(),
      );
      expect(await chat.terminalReplayRouteEndpoint(target), endpoint);
      expect(target.endpoint, agent.harnessEndpoint);
      final config = providers.resolveHarnessConfig(agent);
      final record = await providers.harnessService.sessions.read(owner, config);
      final route = record.toJson()['terminal_settings']['replay_route'] as Map;
      expect(route['sealed'], startsWith('ox1:'));
      expect(jsonEncode(record.toJson()), isNot(contains(backupToken)));
      alternateCalls.clear();
    }

    void expectReplyOrigin(String origin) {
      final entry = chat.remoteConversations.single;
      final saved = persistence.loadSync()['chatMessages'][owner] as List;
      expect(entry.session.id, owner);
      expect(entry.reply.id, chat.messages.last.id);
      expect(entry.reply.remoteOrigin, origin);
      expect(saved.last['remoteOrigin'], origin);
    }

    Future<void> setLifecycle(AppLifecycleState state) async {
      const channel = SystemChannels.lifecycle;
      await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .handlePlatformMessage(
            channel.name, channel.codec.encodeMessage(state.toString()), null,
          );
    }

    Future<OxChatMessage> submit({required bool headers, bool denyReplay = false}) async {
      sourceRequest = (req) async {
        final path = req.uri.path;
        if (req.method == 'GET' && path == replayPath && denyReplay) {
          req.response.statusCode = HttpStatus.unauthorized;
          await req.response.close();
          return true;
        }
        if (path != '$sessionPath/turns') return false;
        expect(req.method, 'POST');
        expect(req.headers.value(HttpHeaders.authorizationHeader), 'Bearer $primaryToken');
        requestId = req.headers.value('X-Ox-Turn-Request-Id')!;
        submissions.add(jsonDecode(await utf8.decoder.bind(req).join())['text'] as String);
        if (headers) {
          startStream(req.response);
          for (var index = 0; index < 3; index++) {
            writeEvent(req.response, index);
          }
          await req.response.flush();
        }
        received.complete();
        await closePrimaryStream.future;
        if (denyReplay) await req.response.close();
        return true;
      };
      expect(await chat.sendMessageWithActiveConfig(question), isTrue);
      await received.future.timeout(const Duration(seconds: 5));
      if (headers) {
        await waitFor('主连接已收到审批', () => chat.messages.last.approvalStatus == OxApprovalStatus.pending);
      }
      chat.saveDraft(draft);
      chat.flushDraftNow();
      return chat.messages.last;
    }

    test('主连接断开时在已核验的备用地址发送新消息', () async {
      await pair();
      await server.close(force: true);

      expect(await chat.sendMessageWithActiveConfig(question), isTrue);
      final reply = chat.messages.last;
      chat.saveDraft(draft);
      chat.flushDraftNow();
      await waitFor('备用连接已收到新轮次的审批', () => reply.approvalStatus == OxApprovalStatus.pending);
      expectReplyOrigin(alternateOrigin);

      final primary = providers.resolveHarnessConfig(providers.activeAgentById(agent.id)!);
      final replay = persistence.loadSync()['chatHarnessReplay'] as Map;
      expect(replay['connection'], primary.memoryBinding);
      expect(replay['owner'], owner);
      expect(replay['bridge'], bridge);
      expect(backupSubmissions.single.body, {
        'text': question, 'terminal_receipt': 'a' * 64, 'timeout': 600,
        'interactive_permissions': true, 'resume_event_stream': true,
      });
      chat.resolveApproval(reply.id, OxApprovalStatus.approved);
      await waitFor('新轮次已完成', () => reply.deliveryState == 'sent');
      expectReplyOrigin(alternateOrigin);
      expect(alternateCalls.map((entry) => entry.split('?').first), [
        'GET /v1/host-identity', 'GET $sessionPath', 'POST $sessionPath/turns',
        'POST $sessionPath/permissions/$approvalId',
      ]);
      expect(writes, isEmpty);
      expect(chat.activeSessionId, owner);
      expect(chat.messages.where((message) => message.isUser && message.text == question), hasLength(1));
      expect(chat.messages.last.id, reply.id);
      expect(reply.text, fullText);
      expect(reply.nativeSession, 'pi-test-session');
      expect(reply.approvalStatus, OxApprovalStatus.approved);
      expect(chat.currentDraft, draft);
      expect(chat.desktopTarget?.endpoint, agent.harnessEndpoint);
      expect(primary.token, primaryToken);
    }, skip: !opensslAvailable());

    test('主连接暂时不可用，备用提交首个响应丢失后按原编号续收', () async {
      await pair();
      hideBackupHeaders = true;
      var primaryChecks = 0;
      sourceRequest = (req) async {
        if (req.uri.path != sessionPath) return false;
        expect(req.method, 'GET');
        primaryChecks++;
        req.response.statusCode = HttpStatus.serviceUnavailable;
        await req.response.close();
        return true;
      };

      expect(await chat.sendMessageWithActiveConfig(question), isTrue);
      final reply = chat.messages.last;
      await waitFor('按备用提交编号接回审批', () => reply.approvalStatus == OxApprovalStatus.pending);
      expectReplyOrigin(alternateOrigin);
      final backupRequest = backupSubmissions.single;
      expect(backupRequest.requestId, matches(r'^[a-f0-9]{32}$'));
      expect(backupRequest.body['text'], question);
      expect(primaryChecks, 1);
      expect(alternateCalls, contains('GET $sessionPath/turn-requests/${backupRequest.requestId}?after=0'));
      chat.resolveApproval(reply.id, OxApprovalStatus.approved);
      await waitFor('原备用轮次已完成', () => reply.deliveryState == 'sent');
      expect(backupSubmissions, hasLength(1));
      expect(writes, isEmpty);
      expect(reply.text, fullText);

      const followup = 'Read the next section.';
      sourceRequest = (req) async {
        if (req.uri.path != '$sessionPath/turns') return false;
        expect(req.method, 'POST');
        submissions.add(jsonDecode(await utf8.decoder.bind(req).join())['text'] as String);
        req.response.writeln(jsonEncode({
          'type': 'done', 'text': 'Next section', 'native_session': 'pi-test-session',
        }));
        await req.response.close();
        return true;
      };
      expect(await chat.sendMessageWithActiveConfig(followup), isTrue);
      await waitFor('主连接恢复后的新轮已完成', () => chat.messages.last.deliveryState == 'sent');
      expect(chat.messages.last.text, 'Next section');
      expectReplyOrigin(agent.harnessEndpoint);
      expect(chat.messages.last.remoteReceivedViaBackup, isFalse);
      expect(reply.remoteOrigin, alternateOrigin);
      expect(reply.remoteReceivedViaBackup, isTrue);
      expect(submissions, [followup]);
      expect(backupSubmissions, hasLength(1));
    }, skip: !opensslAvailable());

    for (final (status, submitFirst) in [
      (HttpStatus.unauthorized, false),
      (HttpStatus.forbidden, false),
      (HttpStatus.conflict, false),
      (HttpStatus.conflict, true),
    ]) {
      test('主连接${submitFirst ? '拒绝提交' : '拒绝核验'}（HTTP $status）时保留原错误', () async {
        await pair();
        sourceRequest = (req) async {
          final path = submitFirst ? '$sessionPath/turns' : sessionPath;
          if (req.uri.path != path) return false;
          expect(req.method, submitFirst ? 'POST' : 'GET');
          req.response.statusCode = status;
          if (submitFirst) {
            submissions.add(jsonDecode(await utf8.decoder.bind(req).join())['text'] as String);
            req.response.write(jsonEncode({'code': 'session_busy'}));
          }
          await req.response.close();
          return true;
        };
        expect(await chat.sendMessageWithActiveConfig(question), isTrue);
        final reply = chat.messages.last;
        await waitFor('主连接错误已显示', () => chat.activeOperationToken == null);
        final error = reply.harnessError.isEmpty ? reply.text : reply.harnessError;
        expect(error, contains(submitFirst ? '正在执行另一项操作' : 'HTTP $status'));
        expect(reply.remoteOrigin, isEmpty);
        expect(chat.remoteConversations.single.reply, same(reply));
        expect(chat.hasParkedTerminalReply, isFalse);
        expect(alternateCalls, isEmpty);
        expect(submissions, submitFirst ? equals([question]) : isEmpty);
      }, skip: !opensslAvailable());
    }

    for (final (failure, message) in [
      ('撤销设备', '重新配对'),
      ('Host 签名改变', 'Host 身份'),
      ('项目改变', '原项目'),
      ('原生会话改变', '原生会话'),
    ]) {
      test('主连接断开且备用地址$failure 时保留失败原因和草稿', () async {
        await pair();
        revoked = failure == '撤销设备';
        sameHost = failure != 'Host 签名改变';
        sameProject = failure != '项目改变';
        sameNative = failure != '原生会话改变';
        await server.close(force: true);

        expect(await chat.sendMessageWithActiveConfig(question), isTrue);
        final reply = chat.messages.last;
        chat.saveDraft(draft);
        chat.flushDraftNow();
        await waitFor('备用连接核验错误已显示', () => reply.deliveryState == 'failed');
        expect(reply.text, contains('备用连接核验失败'));
        expect(reply.text, contains(message));
        expect(alternateCalls, isNot(contains('POST $sessionPath/turns')));
        expect(chat.hasParkedTerminalReply, isFalse);
        expect(chat.currentDraft, draft);
        expect(chat.desktopTarget?.endpoint, agent.harnessEndpoint);
      }, skip: !opensslAvailable());
    }

    test('备用授权在提交时被撤销，拒绝本轮并结束等待', () async {
      await pair();
      backupTurnStatus = HttpStatus.unauthorized;
      await server.close(force: true);

      expect(await chat.sendMessageWithActiveConfig(question), isTrue);
      final reply = chat.messages.last;
      await waitFor('收到明确的授权拒绝', () => chat.activeOperationToken == null);
      expect(reply.harnessError, contains('备用连接的设备授权已失效'));
      expect(reply.harnessError, contains('重新配对'));
      expect(chat.hasParkedTerminalReply, isFalse);
      expect(alternateCalls.map((entry) => entry.split('?').first), [
        'GET /v1/host-identity', 'GET $sessionPath', 'POST $sessionPath/turns',
      ]);
      expect(backupSubmissions, hasLength(1));
    }, skip: !opensslAvailable());

    test('备用核验期间修改 Agent 连接会终止发送', () async {
      await pair();
      final verifying = Completer<void>();
      final continueVerification = Completer<void>();
      beforeBackupSession = () async {
        verifying.complete();
        await continueVerification.future;
      };
      addTearDown(() {
        if (!continueVerification.isCompleted) continueVerification.complete();
      });
      await server.close(force: true);
      expect(await chat.sendMessageWithActiveConfig(question), isTrue);
      final reply = chat.messages.last;
      await verifying.future.timeout(const Duration(seconds: 5));
      await providers.saveHarnessConnection(agent, agent.copyWith(harnessModel: 'new-model'));
      continueVerification.complete();

      await waitFor('连接变更已经结束本轮', () => reply.deliveryState == 'failed');
      expect(reply.text, contains('Agent 归属已改变'));
      expect(backupSubmissions, isEmpty);
      expect(chat.hasParkedTerminalReply, isFalse);
    }, skip: !opensslAvailable());

    test('发送前移除已保存的备用地址，释放尚未提交的本地记录', () async {
      await pair();
      final target = chat.terminalReconnectTarget(owner)!;
      final path = '${dir.path}/item.txt';
      await File(path).writeAsString('Reference');
      chat.addPendingAttachment(OxChatAttachment(
        id: 'item', name: 'item.txt', kind: OxAttachmentKind.file, sizeLabel: '9 B', path: path,
      ));
      sourceRequest = (req) async {
        if (!req.uri.path.startsWith('$sessionPath/attachments/')) return false;
        expect(req.method, 'GET');
        await chat.removeTerminalReplayRoute(target, call: OxHarnessCall());
        req.response.statusCode = HttpStatus.serviceUnavailable;
        await req.response.close();
        return true;
      };
      expect(await chat.sendMessageWithActiveConfig(question), isTrue);
      final reply = chat.messages.last;
      await waitFor('备用设置移除后发送失败', () => reply.deliveryState == 'failed');
      expect(reply.text, contains('备用连接设置已改变'));
      final config = providers.resolveHarnessConfig(agent);
      final record = await providers.harnessService.sessions.read(owner, config);
      expect(record.pending, isNull);
      expect(chat.retryableFailedMessage?.text, question);
      expect(alternateCalls, isEmpty);
      expect(writes, isEmpty);
    }, skip: !opensslAvailable());

    for (final (headers, cold) in [(true, false), (false, false), (false, true)]) {
      test(switch ((headers, cold)) {
        (true, _) => '断流后用备用凭据续接游标和原审批',
        (false, false) => '首响应头丢失时按原提交编号续收',
        (false, true) => '首响应头丢失并冷启后按原提交编号续收',
      }, () async {
        await pair();
        final reply = await submit(headers: headers);
        if (headers) {
          expectReplyOrigin(agent.harnessEndpoint);
        } else {
          expect(reply.remoteOrigin, isEmpty);
          expect(chat.remoteConversations.single.reply, same(reply));
        }
        final tools = reply.toolChain.map((trace) => trace.id).toList();
        if (cold) {
          await persistence.flush(throwOnError: true);
          chat.dispose();
          providers.dispose();
        }
        await server.close(force: true);
        if (cold) await open();
        final replayGet = headers
            ? 'GET $replayPath?after=3'
            : 'GET $sessionPath/turn-requests/$requestId?after=0';
        await waitFor('备用连接已恢复该审批', () => alternateCalls.contains(replayGet) &&
            chat.messages.last.approvalStatus == OxApprovalStatus.pending);
        expectReplyOrigin(alternateOrigin);
        chat.resolveApproval(reply.id, OxApprovalStatus.approved);
        await waitFor('原轮次已完成', () => chat.messages.last.deliveryState == 'sent');
        expectReplyOrigin(alternateOrigin);
        expect(submissions, [question]);
        expect(alternateCalls.map((entry) => entry.split('?').first), [
          'GET /v1/host-identity', 'GET $sessionPath', replayGet.split('?').first,
          'POST $sessionPath/permissions/$approvalId',
        ]);
        expect(chat.currentDraft, draft);
        expect(chat.messages.last.id, reply.id);
        expect(chat.messages.last.turnId, reply.turnId);
        expect(chat.messages.last.text, fullText);
        expect(chat.messages.last.toolChain, hasLength(1));
        if (headers) expect(chat.messages.last.toolChain.single.id, tools.single);
        expect(chat.messages.last.approvalStatus, OxApprovalStatus.approved);
        expect(chat.desktopTarget?.endpoint, agent.harnessEndpoint);
      }, skip: !opensslAvailable());
    }

    test('首响应头收到前更换连接，列表继续指向待续收原轮', () async {
      final reply = await submit(headers: false);
      expect(reply.remoteOrigin, isEmpty);
      expect(chat.remoteConversations.single.reply, same(reply));

      await providers.saveHarnessConnection(
        agent,
        agent.copyWith(harnessEndpoint: endpoint, harnessToken: primaryToken),
      );
      await waitFor('连接变更后保留原轮', () => chat.hasParkedTerminalReply);
      expect(reply.deliveryState, 'interrupted');
      expect(reply.remoteOrigin, isEmpty);
      final entry = chat.remoteConversations.single;
      expect(chat.terminalReplyNeedsResume(entry.session, reply), isTrue);
      expect(entry.reply, same(reply));
      expect(chat.currentDraft, draft);
    }, skip: !opensslAvailable());

    for (final wasBackgrounded in [true, false]) {
      testWidgets(
        wasBackgrounded ? '返回前台后从备用连接接回等待中的电脑回复' : '停在聊天时从恢复的备用连接接回原电脑回复',
        (tester) async {
          final router = OxRouter();
          addTearDown(router.dispose);
          final workflows = OxWorkflowRuntime(OxWorkflowStore.open(null), chat);
          chatOwnedByShell = true;
          await setLifecycle(AppLifecycleState.resumed);
          try {
            await tester.pumpWidget(
              MaterialApp(
                home: OxShell(
                  router: router,
                  providers: providers,
                  workflows: workflows,
                ),
              ),
            );
            final reply = (await tester.runAsync(() async {
              await pair();
              return submit(headers: true);
            }))!;
            final userId = reply.turnId;
            final toolId = reply.toolChain.single.id;
            final initial = providers.agentPresence
                .remoteTasksFor(agent.id)
                .single;
            expect(initial.task, (
              agent: agent.id,
              session: owner,
              message: reply.id,
              turn: userId,
            ));
            expect(initial.sessionTitle, chat.activeSession.title);
            expect(initial.phase, OxAgentRemotePhase.awaitingApproval);
            expect(initial.lastSyncedAtMs, greaterThan(0));
            expect(chat.harnessApprovalFor(reply.id)?.id, approvalId);

            if (wasBackgrounded) await setLifecycle(AppLifecycleState.paused);
            await tester.runAsync(() async {
              backupDisconnected = true;
              await server.close(force: true);
              await waitFor(
                '两个地址暂不可用后保留原轮次',
                () => chat.hasParkedTerminalReply,
                timeout: const Duration(seconds: 40),
              );
            });
            expect(reply.deliveryState, 'interrupted');
            expect(reply.text, partialText);
            expect(chat.currentDraft, draft);
            final parked = providers.agentPresence
                .remoteTasksFor(agent.id)
                .single;
            expect(parked.task, initial.task);
            expect(parked.phase, OxAgentRemotePhase.waitingToResume);
            expect(parked.lastSyncedAtMs, initial.lastSyncedAtMs);
            expect(chat.harnessApprovalFor(reply.id), isNull);
            expect(providers.agentPresence.requestsFor(agent.id), isEmpty);
            final otherSession = chat.sessions.firstWhere(
              (session) => session.id != owner && session.agentId != agent.id,
            );
            expect(
              providers.agentPresence.remoteTasksFor(otherSession.agentId),
              isEmpty,
            );
            chat.switchSession(otherSession.id);
            final otherDraft = chat.currentDraft;

            alternateCalls.clear();
            backupDisconnected = false;
            await tester.runAsync(() async {
              if (wasBackgrounded) {
                await Future<void>.delayed(const Duration(seconds: 4));
                expect(alternateCalls, isEmpty);
                await setLifecycle(AppLifecycleState.resumed);
              }
              await waitFor(
                '备用连接读回原审批',
                () =>
                    chat.messagesOf(owner).last.approvalStatus ==
                    OxApprovalStatus.pending,
                timeout: const Duration(seconds: 8),
              );
              final recovered = providers.agentPresence
                  .remoteTasksFor(agent.id)
                  .single;
              expect(recovered.task, initial.task);
              expect(recovered.phase, OxAgentRemotePhase.awaitingApproval);
              expect(
                recovered.lastSyncedAtMs,
                greaterThanOrEqualTo(initial.lastSyncedAtMs!),
              );
              expect(
                providers.agentPresence.remoteTasksFor(otherSession.agentId),
                isEmpty,
              );
              expect(chat.activeSessionId, otherSession.id);
              expect(chat.currentDraft, otherDraft);
              chat.switchSession(owner);
              chat.resolveApproval(reply.id, OxApprovalStatus.approved);
              await waitFor(
                '原回复完成',
                () => chat.messagesOf(owner).last.deliveryState == 'sent',
              );
            });
            expect(alternateCalls.map((entry) => entry.split('?').first), [
              'GET /v1/host-identity',
              'GET $sessionPath',
              'GET $replayPath',
              'POST $sessionPath/permissions/$approvalId',
            ]);
            expect(alternateCalls, contains('GET $replayPath?after=0'));
            expect(submissions, [question]);
            expect(backupSubmissions, isEmpty);
            final restored = chat.messagesOf(owner).last;
            expect(restored.id, reply.id);
            expect(restored.turnId, userId);
            expect(restored.remoteOrigin, alternateOrigin);
            expect(restored.text, fullText);
            expect(restored.toolChain.single.id, toolId);
            expect(restored.approvalStatus, OxApprovalStatus.approved);
            expect(chat.activeSessionId, owner);
            expect(chat.currentDraft, draft);
            expect(chat.desktopTarget?.endpoint, agent.harnessEndpoint);
            expect(chat.hasSavedHarnessTurn, isFalse);
            expect(providers.agentPresence.remoteTasksFor(agent.id), isEmpty);
          } finally {
            await tester.pumpWidget(const SizedBox.shrink());
          }
        },
        skip: !opensslAvailable(),
        timeout: const Timeout(Duration(seconds: 80)),
      );
    }

    for (final headers in [true, false]) {
      test(headers ? '轮次断流时通过备用连接停止' : '首响应头丢失时通过备用连接停止', () async {
        await pair();
        final reply = await submit(headers: headers);
        final checking = Completer<void>();
        final continueChecking = Completer<void>();
        beforeBackupSession = () async {
          if (checking.isCompleted) return;
          checking.complete();
          await continueChecking.future;
        };
        addTearDown(() {
          if (!continueChecking.isCompleted) continueChecking.complete();
        });
        await server.close(force: true);
        await checking.future.timeout(const Duration(seconds: 5));
        expect(chat.isHarnessReconnecting, isTrue);

        chat.stopStream();
        continueChecking.complete();

        final stopPath = headers ? replayPath : '$sessionPath/turn-requests/$requestId';
        await waitFor('备用地址收到原轮次的停止请求', () => alternateCalls.contains('DELETE $stopPath'));
        expect(alternateCalls.map((entry) => entry.split('?').first), [
          'GET /v1/host-identity', 'GET $sessionPath',
          'GET /v1/host-identity', 'GET $sessionPath', 'DELETE $stopPath',
        ]);
        expect(submissions, [question]);
        expect(backupSubmissions, isEmpty);
        expect(reply.deliveryState, 'interrupted');
        expect(reply.text, headers ? partialText : '');
        expect(chat.currentDraft, draft);
        await waitFor('电脑确认收到停止请求', () => reply.terminalStopLabel == '电脑已收到停止请求');
        expect(chat.hasSavedHarnessTurn, isFalse);
        expect(persistence.loadSync()['chatHarnessReplay'], isNull);
      }, skip: !opensslAvailable());
    }

    test('备用连接暂时无法停止时核验已恢复的主地址', () async {
      await pair();
      final primaryCalls = <String>[];
      var primaryAvailable = false;
      sourceRequest = (req) async {
        final path = req.uri.path;
        primaryCalls.add('${req.method} $path');
        if (path == sessionPath && !primaryAvailable) {
          req.response.statusCode = HttpStatus.serviceUnavailable;
        } else if (path == replayPath && req.method == 'DELETE') {
          expect(req.headers.value(HttpHeaders.authorizationHeader), 'Bearer $primaryToken');
          expect(req.uri.hasQuery, isFalse);
          req.response.write(jsonEncode({'ok': true}));
        } else {
          return false;
        }
        await req.response.close();
        return true;
      };
      expect(await chat.sendMessageWithActiveConfig(question), isTrue);
      final reply = chat.messages.last;
      await waitFor('备用连接已接到正文和审批', () => reply.approvalStatus == OxApprovalStatus.pending);
      expectReplyOrigin(alternateOrigin);

      primaryAvailable = true;
      backupStopStatus = HttpStatus.badGateway;
      chat.stopStream();

      await waitFor('主地址收到原轮次的停止请求', () => primaryCalls.contains('DELETE $replayPath'));
      expect(primaryCalls, ['GET $sessionPath', 'GET $sessionPath', 'DELETE $replayPath']);
      expect(alternateCalls.last, 'DELETE $replayPath');
      expect(backupSubmissions.single.body['text'], question);
      expect(submissions, isEmpty);
      expect(reply.deliveryState, 'interrupted');
      expect(reply.text, partialText);
      await waitFor('电脑确认收到停止请求', () => reply.terminalStopLabel == '电脑已收到停止请求');
      expect(chat.hasSavedHarnessTurn, isFalse);
    }, skip: !opensslAvailable());

    test('两条连接中断时停止保留原提交，恢复后续收', () async {
      await pair();
      final reply = await submit(headers: false);
      backupDisconnected = true;
      await server.close(force: true);
      await waitFor('已进入原提交的重连阶段', () => chat.isHarnessReconnecting);

      chat.stopStream();

      expect(reply.deliveryState, 'interrupted');
      expect(reply.waitingForTerminalStop, isTrue);
      expect(chat.parkedTerminalReplyFor(reply), isNotNull);
      await waitFor('本机停收且没有电脑回执', () => !reply.waitingForTerminalStop);
      expect(reply.terminalStopLabel, '本机已停止接收，电脑未确认停止');
      final original = providers.resolveHarnessConfig(agent);
      expect((await providers.harnessService.sessions.read(owner, original))
          .pending?['replayRequest'], requestId);
      expect(chat.currentDraft, draft);
      expect(await chat.sendMessageWithActiveConfig('Another question'), isFalse);

      backupDisconnected = false;
      alternateCalls.clear();
      await chat.resumeTerminalReplyOnForeground();
      expect(reply.deliveryState, 'interrupted');
      expect(reply.terminalStopLabel, '本机已停止接收，电脑未确认停止');
      expect(alternateCalls, isEmpty);

      await persistence.flush(throwOnError: true);
      chat.dispose();
      providers.dispose();
      await open();
      final restored = chat.messages.last;
      expect(restored.id, reply.id);
      expect(restored.terminalStopLabel, reply.terminalStopLabel);
      approved.complete();
      await chat.resumeParkedTerminalReply(chat.parkedTerminalReplyFor(restored)!,
        chat.terminalReconnectTarget(owner)!, call: OxHarnessCall());
      await waitFor('原提交对应的回复已完成', () => chat.messages.last.deliveryState == 'sent');
      expect(alternateCalls, contains('GET $sessionPath/turn-requests/$requestId?after=0'));
      expect(alternateCalls.where((request) => request.startsWith('DELETE ')), isEmpty);
      expect(submissions, [question]);
      expect(backupSubmissions, isEmpty);
      expect(chat.messages.last.id, reply.id);
      expect(chat.messages.last.turnId, reply.turnId);
      expect(chat.messages.last.text, fullText);
      expect(chat.currentDraft, draft);
    }, skip: !opensslAvailable());

    testWidgets('电脑拒绝停止后仍可续收原轮次与草稿', (tester) async {
      final routes = <String>[];
      late Completer<void> stopResponse;
      final reply = (await tester.runAsync(() async {
        stopResponse = Completer<void>();
        addTearDown(() {
          if (!stopResponse.isCompleted) stopResponse.complete();
        });
        await pair();
        final reply = await submit(headers: true);
        final post = sourceRequest!;
        sourceRequest = (req) async {
          if (req.uri.path != replayPath) return post(req);
          routes.add('${req.method} ${req.uri}');
          if (req.method == 'DELETE') {
            await stopResponse.future;
            req.response.statusCode = HttpStatus.forbidden;
            req.response.write(jsonEncode({'ok': false}));
          } else {
            expect(req.method, 'GET');
            await streamTurn(req.response, int.parse(req.uri.queryParameters['after']!));
          }
          await req.response.close();
          return true;
        };
        return reply;
      }))!;
      await tester.pumpWidget(OxMotionScope(
        config: const OxMotionConfig(reduceMotion: true),
        child: OxThemeScope(
          tokens: OxThemes.paperInk,
          child: MaterialApp(home: ChatWorkbenchPage(providers: providers, runtime: chat)),
        ),
      ));
      await tester.pump();

      await tester.runAsync(() => tester.tap(find.bySemanticsLabel('停止生成')));
      await tester.pumpAndSettle();
      expect(find.text('本机已停止接收，正在确认电脑是否收到停止请求'), findsOneWidget);
      expect(find.text('已停止生成'), findsNothing);
      expect(find.text('继续接收'), findsNothing);
      await tester.runAsync(() async {
        await waitFor('电脑收到原轮次的停止请求', () => routes.contains('DELETE $replayPath'));
        stopResponse.complete();
        await waitFor('原轮次的停止请求未获确认', () => !reply.waitingForTerminalStop);
      });
      expect(tester.takeException(), isNull);
      expect(reply.terminalStopLabel, '本机已停止接收，电脑未确认停止',
        reason: '主连接请求 $routes，备用连接请求 $alternateCalls');
      await tester.pumpAndSettle();
      expect(find.text('本机已停止接收，电脑未确认停止'), findsOneWidget);
      expect(find.text('已停止生成'), findsNothing);

      expect(chat.parkedTerminalReplyFor(reply), isNotNull);
      expect(alternateCalls, isEmpty);
      expect(reply.text, partialText);
      final resume = find.text('继续接收');
      await tester.ensureVisible(resume);
      await tester.tap(resume);
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        approved.complete();
        await tester.tap(find.text('核验并继续'));
        await waitFor('原轮次的回复已完成', () => chat.messages.last.deliveryState == 'sent');
      });
      await tester.pumpAndSettle();
      expect(find.text('继续接收'), findsNothing);
      expect(routes, ['DELETE $replayPath', 'GET $replayPath?after=0']);
      expect(submissions, [question]);
      expect(backupSubmissions, isEmpty);
      expect(chat.messages.last.id, reply.id);
      expect(chat.messages.last.turnId, reply.turnId);
      expect(chat.messages.last.text, fullText);
      expect(chat.messages.last.toolChain, hasLength(1));
      expect(chat.currentDraft, draft);
      expect(tester.takeException(), isNull);
    }, skip: !opensslAvailable());

    test('电脑已结束原回复时保留提交编号，冷启后接收原结果', () async {
      await pair();
      final reply = await submit(headers: false);
      final lookup = '$sessionPath/turn-requests/$requestId';
      final post = sourceRequest!;
      final routes = <String>[];
      sourceRequest = (req) async {
        if (req.uri.path != lookup) return post(req);
        routes.add('${req.method} ${req.uri}');
        expect(req.headers.value(HttpHeaders.authorizationHeader), 'Bearer $primaryToken');
        if (req.method == 'DELETE') {
          req.response.statusCode = HttpStatus.conflict;
          req.response.write(jsonEncode({'ok': false, 'code': 'turn_already_finished'}));
        } else {
          expect(req.method, 'GET');
          await streamTurn(req.response, int.parse(req.uri.queryParameters['after']!));
        }
        await req.response.close();
        return true;
      };
      approved.complete();

      chat.stopStream();

      await waitFor('收到原轮次已结束回执', () => !reply.waitingForTerminalStop);
      expect(reply.terminalStopLabel, '电脑上的原回复已结束');
      expect(chat.parkedTerminalReplyFor(reply), isNotNull);
      expect(alternateCalls, isEmpty);
      expect(await chat.sendMessageWithActiveConfig('A new question'), isFalse);
      expect(chat.currentDraft, draft);
      await persistence.flush(throwOnError: true);
      chat.dispose();
      providers.dispose();
      await open();

      final restored = chat.messages.last;
      expect(restored.id, reply.id);
      expect(restored.terminalStopLabel, reply.terminalStopLabel);
      await chat.resumeParkedTerminalReply(chat.parkedTerminalReplyFor(restored)!,
        chat.terminalReconnectTarget(owner)!, call: OxHarnessCall());
      await waitFor('已收到原提交的最终回复', () => chat.messages.last.deliveryState == 'sent');
      expect(routes, ['DELETE $lookup', 'GET $lookup?after=0']);
      expect(alternateCalls, isEmpty);
      expect(submissions, [question]);
      expect(backupSubmissions, isEmpty);
      expect(chat.messages.last.id, reply.id);
      expect(chat.messages.last.turnId, reply.turnId);
      expect(chat.messages.last.text, fullText);
      expect(chat.messages.last.toolChain.single.callId, 'read-1');
      expect(chat.messages.last.terminalStopLabel, isNull);
      expect(chat.hasParkedTerminalReply, isFalse);
      expect(chat.errorForSession(owner), isNull);
      expect(chat.currentDraft, draft);
    }, skip: !opensslAvailable());

    for (final headers in [true, false]) {
      test('停止时 Host 确认原${headers ? '轮次' : '提交'}已中断，允许发送新消息', () async {
        await pair();
        final reply = await submit(headers: headers);
        final stopPath = headers ? replayPath : '$sessionPath/turn-requests/$requestId';
        final post = sourceRequest!;
        final methods = <String>[];
        sourceRequest = (req) async {
          if (req.uri.path != stopPath) return post(req);
          methods.add(req.method);
          expect(req.headers.value(HttpHeaders.authorizationHeader), 'Bearer $primaryToken');
          req.response.statusCode = HttpStatus.gone;
          req.response.write(jsonEncode({'ok': false, 'code': 'turn_interrupted'}));
          await req.response.close();
          return true;
        };

        chat.stopStream();
        await waitFor('确认原回复已中断', () => reply.hostTurnInterrupted);
        expect(methods, ['DELETE']);
        expect(submissions, [question]);
        expect(alternateCalls, isEmpty);
        expect(backupSubmissions, isEmpty);
        expect(chat.messages.last, same(reply));
        expect(reply.deliveryState, 'interrupted');
        expect(reply.text, headers ? partialText : '');
        expect(chat.hasParkedTerminalReply, isFalse);
        expect(chat.hasSavedHarnessTurn, isFalse);
        expect(chat.harnessApprovalFor(reply.id), isNull);
        expect(chat.currentDraft, draft);
        expect(persistence.loadSync()['chatHarnessReplay'], isNull);

        sourceRequest = (req) async {
          if (req.uri.path != '$sessionPath/turns') return false;
          expect(req.method, 'POST');
          expect(req.headers.value(HttpHeaders.authorizationHeader), 'Bearer $primaryToken');
          final body = jsonDecode(await utf8.decoder.bind(req).join()) as Map;
          submissions.add(body['text'] as String);
          expect(body['terminal_receipt'], 'a' * 64);
          req.response.writeln(jsonEncode({
            'type': 'done', 'text': 'Next section', 'native_session': 'pi-test-session',
          }));
          await req.response.close();
          return true;
        };
        expect(await chat.sendMessageWithActiveConfig(chat.currentDraft), isTrue);
        await waitFor('新轮次已完成', () => chat.messages.last.deliveryState == 'sent');
        expect(submissions, [question, draft]);
        expect(chat.activeSessionId, owner);
        expect(chat.messages.last.nativeSession, 'pi-test-session');
        expect(reply.hostTurnInterrupted, isTrue);
        expect(chat.currentDraft, isEmpty);
      }, skip: !opensslAvailable());
    }

    test('地址签名或项目错配时保留原备用设置', () async {
      final target = chat.terminalReconnectTarget(owner)!;
      Future<void> save() => chat.pairTerminalReplayRoute(target,
        endpoint: endpoint, code: '372615', name: 'Test receiver', call: OxHarnessCall(),
      );
      sameHost = false;
      await expectLater(save(), throwsA(isA<OxHarnessException>().having((e) => e.message, '状态', contains('身份'))));
      expect(alternateCalls.map((request) => request.split('?').first), ['POST /v1/pairing/redeem', 'GET /v1/host-identity']);
      expect(await chat.terminalReplayRouteEndpoint(target), isNull);
      sameHost = true;
      sameProject = false;
      await expectLater(save(), throwsA(isA<OxHarnessException>().having((e) => e.message, '状态', contains('原项目'))));
      expect(await chat.terminalReplayRouteEndpoint(target), isNull);
      expect(submissions, isEmpty);
    }, skip: !opensslAvailable());

    test('撤销备用凭据后等待原轮并保留草稿', () async {
      await pair();
      final reply = await submit(headers: true);
      revoked = true;
      await server.close(force: true);
      await waitFor('已保留原轮次回执', () => chat.hasParkedTerminalReply);
      expect(alternateCalls.map((entry) => entry.split('?').first), ['GET /v1/host-identity']);
      expect(reply.harnessError, contains('重新配对'));
      expect(chat.currentDraft, draft);
      expect(submissions, [question]);

      revoked = false;
      await chat.resumeTerminalReplyOnForeground();
      expect(reply.deliveryState, 'interrupted');
      expect(reply.harnessError, contains('重新配对'));
      expect(alternateCalls.map((entry) => entry.split('?').first), ['GET /v1/host-identity']);
    }, skip: !opensslAvailable());

    test('主地址拒绝续收授权时等待原轮', () async {
      await pair();
      await submit(headers: true, denyReplay: true);
      closePrimaryStream.complete();
      await waitFor('主连接的拒绝已显示', () => chat.hasParkedTerminalReply);
      expect(alternateCalls, isEmpty);
      expect(submissions, [question]);
    }, skip: !opensslAvailable());

    testWidgets('远程会话在收到备用回复后显示接收地址', (tester) async {
      late Completer<void> finishVerification;
      await tester.runAsync(() async {
        final verifying = Completer<void>();
        finishVerification = Completer<void>();
        addTearDown(() {
          if (!finishVerification.isCompleted) finishVerification.complete();
        });
        await pair();
        beforeBackupSession = () async {
          verifying.complete();
          await finishVerification.future;
        };
        sourceRequest = (req) async {
          if (req.uri.path != sessionPath) return false;
          req.response.statusCode = HttpStatus.serviceUnavailable;
          await req.response.close();
          return true;
        };
        expect(await chat.sendMessageWithActiveConfig(question), isTrue);
        await verifying.future.timeout(const Duration(seconds: 5));
      });

      await tester.pumpWidget(remoteConversationsPage());
      final cli = oxHarnessLabel('pi');
      final project = '/project\n$cli · sample';
      final primary = find.textContaining(Uri.parse(agent.harnessEndpoint).authority);
      expect(find.text(project), findsOneWidget);
      expect(primary, findsNothing);

      await tester.runAsync(() async {
        finishVerification.complete();
        final reply = chat.messages.last;
        await waitFor('备用连接已经返回审批', () => reply.approvalStatus == OxApprovalStatus.pending);
        chat.resolveApproval(reply.id, OxApprovalStatus.approved);
        await waitFor('备用回复已完成', () => reply.deliveryState == 'sent');
      });
      await tester.pumpAndSettle();
      expect(find.text(project), findsOneWidget);
      expect(
        find.text('备用接收地址 ${Uri.parse(alternateOrigin).authority}'),
        findsOneWidget,
      );
      expect(primary, findsNothing);
    }, skip: !opensslAvailable());

    testWidgets('从远程会话保存配对邀请并移除备用连接', (tester) async {
      tester.view.physicalSize = const Size(320, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(remoteConversationsPage());
      await tester.pumpAndSettle();

      Future<void> tap(String label) async {
        final target = find.text(label).last;
        final button = find.byWidgetPredicate((widget) => widget is OxButton && widget.label == label).last;
        for (var retry = 0; retry < 50 && tester.widget<OxButton>(button).onPressed == null; retry++) {
          await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
          await tester.pump(const Duration(milliseconds: 30));
        }
        expect(tester.widget<OxButton>(button).onPressed, isNotNull);
        await tester.ensureVisible(target);
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      Future<void> waitForText(String text) async {
        for (var retry = 0; retry < 50 && find.text(text).evaluate().isEmpty; retry++) {
          await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
          await tester.pump(const Duration(milliseconds: 30));
        }
        expect(find.text(text), findsOneWidget);
      }

      await tap('更换电脑连接');
      await tap('添加备用连接');
      final invite = encodeOxHarnessPairingInvite((endpoint: endpoint, code: '372615'));
      Finder field(String label) => find.descendant(
        of: find.byWidgetPredicate((widget) => widget is OxTextField && widget.label == label),
        matching: find.byType(EditableText),
      );
      await tester.enterText(field('备用地址或配对邀请'), invite);
      await tap('继续配对');
      expect(find.byType(OxOtpCapsuleInput), findsOneWidget);
      await tester.enterText(field('设备名称'), 'Test receiver');
      await tester.runAsync(() => tester.tap(find.text('配对并保存')));
      await waitForText('备用地址 $endpoint');
      expect(alternateCalls.map((entry) => entry.split('?').first), [
        'POST /v1/pairing/redeem', 'GET /v1/host-identity', 'GET $sessionPath',
      ]);
      await tester.runAsync(() => tester.tap(find.text('移除备用连接')));
      await waitForText('已移除本机保存的备用连接。');
      final target = chat.terminalReconnectTarget(owner)!;
      expect(await tester.runAsync(() => chat.terminalReplayRouteEndpoint(target)), isNull);
      expect(target.endpoint, agent.harnessEndpoint);
      expect(submissions, isEmpty);
      expect(tester.takeException(), isNull);
    }, skip: !opensslAvailable());
  });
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
        final original = chat.activeSessionId;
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
        chat.switchSession(original);
        OxChatTaskRef? pendingTask;
        await tester.pumpWidget(remoteConversationsPage(
          onOpen: (task) => pendingTask = task,
        ));
        await tester.pumpAndSettle();
        expect(find.text('待续收'), findsOneWidget);
        expect(find.text('已中断'), findsNothing);
        await tester.tap(find.text('Terminal history'));
        expect(pendingTask?.session, owner);
        expect(pendingTask?.message, reply.id);
        chat.switchSession(owner);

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
              attempt < 30 && find.text('Harness 连接').evaluate().isEmpty;
              attempt++) {
            await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
            await tester.pump(const Duration(milliseconds: 30));
          }
          expect(find.text('Harness 连接'), findsOneWidget);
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
          if (!partial) {
            final config = providers.resolveHarnessConfig(agent);
            final sessions = providers.harnessService.sessions;
            await waitFor('已保存过期轮次的游标变更', () async {
              final record = await sessions.read(owner, config);
              return record.pending?['replayTurn'] == null &&
                  record.pending?['replayRequest'] == null;
            });
          }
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
        }
        await tester.pumpWidget(remoteConversationsPage());
        await tester.pumpAndSettle();
        expect(find.text('待续收'), findsNothing);
        expect(find.text(partial ? '已完成' : '已中断'), findsOneWidget);
        if (!partial) {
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
        final destinationRequested = Completer<void>();
        final sendDestinationHeaders = Completer<void>();
        final destinationEntered = Completer<void>();
        final destinationEnded = Completer<void>();
        void unblock(Completer<void> signal) {
          if (!signal.isCompleted) signal.complete();
        }
        addTearDown(() {
          unblock(sourceEnded);
          unblock(sendDestinationHeaders);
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
              destinationRequested.complete();
              await sendDestinationHeaders.future;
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
            } else if (request.method == 'DELETE') {
              response.write(jsonEncode({'ok': true}));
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
        await destinationRequested.future.timeout(const Duration(seconds: 5));
        expect(chat.messages.last.remoteOrigin, source.endpoint);
        unblock(sendDestinationHeaders);
        await destinationEntered.future.timeout(const Duration(seconds: 5));
        await waitFor('新地址已接回原回复', () => chat.messages.last.remoteOrigin == address);
        expect(await chat.sendMessageWithActiveConfig('Stop duplicate input.'), isFalse);
        final rebound = await service.sessions.read(owner, newConfig);
        expect(rebound.pending?['replayTurn'], turn);
        expect(rebound.continuationAfter, 1);
        if (stopAfterRebind) {
          chat.stopStream();
          await waitFor('新地址收到停止请求', () => routes.contains('DELETE /v1/sessions/$bridge/turns/$turn'));
          await waitFor('电脑确认收到停止请求', () => chat.messages.last.terminalStopLabel == '电脑已收到停止请求');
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
        expect(chat.messages.last.remoteOrigin, address);
        expect(chat.messages.where((row) => row.isUser).map((row) => row.text), ['Terminal history', question]);
        expect(routes.where((route) => route == 'GET /v1/sessions/$bridge/turns/$turn'), hasLength(1));
        expect(submissions, [question]);
      },
      skip: !opensslAvailable(),
    );
  }
}
