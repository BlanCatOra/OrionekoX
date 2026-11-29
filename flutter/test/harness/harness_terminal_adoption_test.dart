import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/harness/harness.dart';

const bridge = 'oxs_1234567890abcdef', native = 'pi-notebook', agent = 'reader';
const first = OxHarnessHistoryRow(
  id: 'u-first',
  role: 'user',
  content: '电脑第一条',
);
const answer = OxHarnessHistoryRow(
  id: 'a-first',
  role: 'assistant',
  content: '电脑回复',
);
const next = OxHarnessHistoryRow(id: 'phone', role: 'user', content: '手机当前输入');

void main() {
  late HttpServer host;
  late Directory root;
  late OxHarnessService service;
  late OxHarnessConnectionConfig config;
  late Map<String, dynamic> session, settings, page;
  late List<Map<String, dynamic>> posted;
  late List<String> methods;
  late List<String?> guiOwnerTurnHeaders;
  late int turnStatus, sessionStatus;
  const previous = {
    'seq': 1,
    'turn_id': '0123456789abcdef0123456789abcdef',
    'status': 'completed',
    'created_at': 100,
    'finished_at': 101,
    'user_text': '电脑第一条',
    'assistant_text': '电脑回复',
  };

  setUp(() async {
    root = await Directory.systemTemp.createTemp('ox-terminal-owner-');
    host = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    config = OxHarnessConnectionConfig(
      endpoint: 'http://127.0.0.1:${host.port}',
      token: 'fixture-key',
      harness: 'pi',
    );
    service = OxHarnessService.withRoot(root);
    settings = {
      'ready': true,
      'busy': false,
      'default_cwd': true,
      'system_empty': true,
      'interactive_permissions': false,
      'transport': 'pi-json',
      'receipt': '1' * 64,
    };
    session = {
      'session_id': bridge,
      'native_session': native,
      'harness': 'pi',
      'cwd': '/work',
      'model': '',
      'agent': '',
      'terminal_sync': true,
      'terminal_settings': settings,
    };
    page = {
      'ok': true,
      'session_id': bridge,
      'harness': 'pi',
      'retained_after': 0,
      'next_after': 1,
      'has_more': false,
      'continuations': [previous],
    };
    posted = [];
    methods = [];
    guiOwnerTurnHeaders = [];
    turnStatus = 200;
    sessionStatus = 200;
    host.listen((request) async {
      methods.add('${request.method} ${request.uri.path}');
      final response = request.response;
      if (request.headers.value(HttpHeaders.authorizationHeader) !=
          'Bearer fixture-key') {
        response.statusCode = 401;
      } else if (request.method == 'GET' &&
          request.uri.path == '/v1/sessions/$bridge') {
        response.statusCode = sessionStatus;
        response.write(
          jsonEncode({'ok': sessionStatus == 200, 'session': session}),
        );
      } else if (request.method == 'GET' &&
          request.uri.path.endsWith('/continuations')) {
        response.write(jsonEncode(page));
      } else if (request.method == 'POST' &&
          request.uri.path.endsWith('/turns')) {
        guiOwnerTurnHeaders.add(request.headers.value('x-ox-gui-owner-turn'));
        posted.add(
          jsonDecode(await utf8.decoder.bind(request).join())
              as Map<String, dynamic>,
        );
        response.statusCode = turnStatus;
        if (turnStatus == 200) {
          response.writeln(
            jsonEncode({
              'type': 'done',
              'text': '收到手机输入',
              'native_session': native,
            }),
          );
        }
      } else {
        response.statusCode = 404;
      }
      await response.close();
    });
  });
  tearDown(() async {
    await host.close(force: true);
    await root.delete(recursive: true);
  });

  Future<OxHarnessTerminalPreview> preview() =>
      service.previewTerminalSession(config, bridge, agentId: agent);
  Future<OxHarnessContinuationPage> bind(
    OxHarnessTerminalPreview p, {
    bool Function()? empty,
  }) => service.bindTerminalSession(
    config,
    owner: p.suggestedOwner,
    agentId: agent,
    preview: p,
    isTargetEmptyAndCurrent: empty ?? () => true,
  );
  Future<String> send(
    String owner, {
    String? actor = agent,
    List<OxHarnessHistoryRow> rows = const [first, answer, next],
  }) async {
    var error = '';
    final handle = service.turn(
      config: config,
      owner: owner,
      userId: next.id,
      rows: rows,
      system: 'phone-private-persona',
      systemTemplate: 'phone-template',
      callbacks: OxHarnessTurnCallbacks(
        terminalAgentId: () => actor,
        onDone: (_, _) {},
        onError: (s) => error = s,
        provideMemory: () => throw StateError('读取了手机记忆'),
      ),
    );
    await handle.done;
    return error;
  }

  test(
    'preview and bind are read-only; a cold owner sends only the current input',
    () async {
      final p = await preview();
      expect(p.page.belongsTo(p.suggestedOwner, config.memoryBinding), isTrue);
      expect(p.belongsTo(agent, config), isTrue);
      expect(p.interactivePermissions, isFalse);
      expect(await service.bridgeOf(p.suggestedOwner, config), isEmpty);
      final accepted = await bind(p);
      await service.acknowledgeContinuations(
        config,
        p.suggestedOwner,
        page: accepted,
        rows: {first.id: first.digest, answer.id: answer.digest},
      );
      expect(methods.every((path) => path.startsWith('GET ')), isTrue);
      service = OxHarnessService.withRoot(root);
      expect(await send(p.suggestedOwner), isEmpty);
      expect(posted.single, {
        'text': next.content,
        'timeout': 600,
        'resume_event_stream': true,
        'terminal_receipt': '1' * 64,
      });
      expect(methods, isNot(contains('POST /v1/sessions')));
      expect(await service.nativeSessionOf(p.suggestedOwner, config), native);
      expect(await send(p.suggestedOwner), isNotEmpty);
      expect(posted, hasLength(1));
    },
  );

  test('电脑 Host 续聊接入的终端会话时只发送终端回执', () async {
    config = config.copyWith(endpoint: oxDesktopHarnessEndpoint);
    service = OxHarnessService.withRoot(
      root,
      transport: OxHarnessTransport(
        resolveDesktop: (_) async => (
          endpoint: 'http://127.0.0.1:${host.port}',
          token: 'fixture-key',
        ),
      ),
    );
    final p = await preview();
    final accepted = await bind(p);
    await service.acknowledgeContinuations(
      config,
      p.suggestedOwner,
      page: accepted,
      rows: {first.id: first.digest, answer.id: answer.digest},
    );

    expect(await send(p.suggestedOwner), isEmpty);
    expect(posted.single['terminal_receipt'], '1' * 64);
    expect(guiOwnerTurnHeaders, [null]);
  });

  test('requires explicit terminal provenance, verified identity and a retained turn', () async {
    session.remove('terminal_sync');
    await expectLater(
      preview(),
      throwsA(
        isA<OxHarnessException>().having(
          (e) => e.message,
          '旧来源',
          contains('新版'),
        ),
      ),
    );
    session['terminal_sync'] = false;
    await expectLater(preview(), throwsA(isA<OxHarnessException>()));
    session['terminal_sync'] = true;
    for (final field in ['harness', 'model', 'agent', 'native_session']) {
      final old = session[field];
      session[field] = field == 'native_session' ? '' : 'other';
      await expectLater(preview(), throwsA(isA<OxHarnessException>()));
      session[field] = old;
    }
    settings['default_cwd'] = false;
    await expectLater(preview(), throwsA(isA<OxHarnessException>()));
    config = config.copyWith(cwd: '/work');
    expect((await preview()).cwd, '/work');
    page['continuations'] = [];
    page['next_after'] = 0;
    await expectLater(
      preview(),
      throwsA(
        isA<OxHarnessException>().having(
          (e) => e.message,
          '无轮次',
          contains('尚无'),
        ),
      ),
    );
    page['retained_after'] = 1;
    page['next_after'] = 1;
    await expectLater(
      preview(),
      throwsA(
        isA<OxHarnessException>().having(
          (e) => e.message,
          '过期',
          contains('过期'),
        ),
      ),
    );
    expect(posted, isEmpty);
  });

  test('cancellation, changed preview and a conflicting owner leave the receiver untouched', () async {
    final p = await preview();
    await expectLater(
      bind(p, empty: () => false),
      throwsA(isA<OxHarnessException>()),
    );
    page['continuations'] = [
      {...previous, 'assistant_text': '已修改'},
    ];
    await expectLater(bind(p), throwsA(isA<OxHarnessException>()));
    page['continuations'] = [previous];
    settings['receipt'] = '2' * 64;
    await expectLater(bind(p), throwsA(isA<OxHarnessException>()));
    settings['receipt'] = '1' * 64;
    await service.store.write(
      OxHarnessConversation(
          owner: 'another-local-chat',
          binding: config.binding,
        )
        ..bridge = bridge
        ..nativeSession = native,
    );
    await expectLater(
      bind(p),
      throwsA(
        isA<OxHarnessTerminalConflict>().having(
          (e) => e.existingOwner,
          'owner',
          'another-local-chat',
        ),
      ),
    );
    expect(await service.bridgeOf(p.suggestedOwner, config), isEmpty);
    expect(methods.every((path) => path.startsWith('GET ')), isTrue);
  });

  test('retry after interrupted local creation or deletion; changed credentials or Agent cannot inherit', () async {
    final p = await preview();
    await bind(p);
    final page = await bind(p);
    await service.acknowledgeContinuations(
      config,
      p.suggestedOwner,
      page: page,
      rows: {first.id: first.digest},
    );
    final reset = await bind(p);
    expect(reset.after, 0);
    expect(
      (await service.sessions.read(p.suggestedOwner, config)).continuationAfter,
      0,
    );
    final other = await service.previewTerminalSession(
      config,
      bridge,
      agentId: 'other',
    );
    await expectLater(
      service.bindTerminalSession(
        config,
        owner: other.suggestedOwner,
        agentId: 'other',
        preview: other,
        isTargetEmptyAndCurrent: () => true,
      ),
      throwsA(isA<OxHarnessTerminalConflict>()),
    );
    expect(await send(p.suggestedOwner, actor: 'other'), isNotEmpty);
    config = config.copyWith(token: 'rotated');
    expect(OxHarnessTerminalPreview.ownerFor(config, bridge), p.suggestedOwner);
    expect(await send(p.suggestedOwner), isNotEmpty);
    expect(posted, isEmpty);
  });

  test('modified history, missing native, HTTP 404 and a missing local receipt never create a remote session', () async {
    final p = await preview();
    expect(await send(p.suggestedOwner), isNotEmpty);
    final accepted = await bind(p);
    await service.acknowledgeContinuations(
      config,
      p.suggestedOwner,
      page: accepted,
      rows: {first.id: first.digest},
    );
    expect(await send(p.suggestedOwner, rows: [next]), isNotEmpty);
    session['native_session'] = 'other-native';
    expect(await send(p.suggestedOwner), isNotEmpty);
    session['native_session'] = native;
    sessionStatus = 404;
    expect(await send(p.suggestedOwner), contains('404'));
    sessionStatus = 200;
    expect(posted, isEmpty);
    turnStatus = 404;
    expect(await send(p.suggestedOwner), contains('404'));
    expect(posted, hasLength(1));
    expect(methods, isNot(contains('POST /v1/sessions')));
    expect(await service.bridgeOf(p.suggestedOwner, config), bridge);
  });
}
