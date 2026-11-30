import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/services/harness/harness.dart';
import 'package:orionekox/core/services/harness/harness_transport.dart'
    show OxGuiPermissionUnavailable;
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/cross_platform/remote_conversations.dart';
import 'package:orionekox/features/cross_platform/remote_harness_agents.dart';
import 'package:ox_chat/ox_chat.dart' show OxEditorialMarkdown;

const _alias = 'oxg_0123456789abcdef0123456789abcdef';
const _token = 'fixture-device-token';
const _approvalId = 'aabbccddeeff00112233445566778899';
const _nextApprovalId = 'ffeeddccbbaa99887766554433221100';
const _question = '整理项目便签';
const _answer = '便签已整理。';
const _approvalTitle = '读取项目便签';
const _approvalDetail = '读取项目目录中已有的便签与说明。';
final _receipt = 'r' * 43;

Finder replyText(String text) => find.byWidgetPredicate(
  (widget) => widget is OxEditorialMarkdown && widget.text == text,
);

class _HttpWidgetBinding extends AutomatedTestWidgetsFlutterBinding {
  @override
  bool get overrideHttpClient => false;
}

class _ReplyStream {
  _ReplyStream(this.response, String turnId) {
    response
      ..bufferOutput = false
      ..headers.contentType = ContentType(
        'application',
        'x-ndjson',
        charset: 'utf-8',
      );
    response.headers.set('X-Ox-Turn-Id', turnId);
  }

  final HttpResponse response;
  int _seq = 0;

  void emit(String type, [Map<String, Object> fields = const {}]) {
    response.writeln(
      jsonEncode({
        'type': type,
        'session_id': _alias,
        'event_seq': ++_seq,
        ...fields,
      }),
    );
  }

  void request([String id = _approvalId]) => emit('permission_request', {
    'approval_id': id,
    'title': _approvalTitle,
    'detail': _approvalDetail,
  });
}

class _ApprovalHost {
  _ApprovalHost(this.server) {
    server.listen(_receive);
  }

  final HttpServer server;
  final submissions = <Map<String, dynamic>>[];
  final approvals = <({Map<String, dynamic> body, HttpResponse response})>[];
  final replays = <Map<String, dynamic>>[];
  final paths = <String>[];
  final authorizations = <String?>[];
  final firstStream = Completer<_ReplyStream>();
  final replayStream = Completer<_ReplyStream>();
  final approvalReceived = <int, Completer<void>>{};
  bool supportsApprovals = true, finished = false, holdApprovals = true;
  int permissionStatus = 200;
  String? permissionError;
  void Function(_ReplyStream)? scriptedReply;
  void Function(_ReplyStream)? scriptedReplay;

  String get endpoint => 'http://127.0.0.1:${server.port}/project';
  String get turnId => submissions.single['turn_id'] as String;
  OxHarnessConnectionConfig get config => OxHarnessConnectionConfig(
    harness: 'codex',
    endpoint: endpoint,
    token: _token,
  );

  Future<void> received(int count) =>
      approvalReceived.putIfAbsent(count, Completer<void>.new).future;

  Future<void> end(_ReplyStream stream) async {
    finished = true;
    stream.emit('done', {'text': _answer});
    await stream.response.close();
  }

  Future<void> rejectOrAccept(
    int index, {
    int status = 200,
    String? error,
  }) async {
    final response = approvals[index].response;
    response.statusCode = status;
    response.write(jsonEncode({'ok': status == 200, 'code': ?error}));
    try {
      await response.close();
    } on IOException {
      // 客户端可在收到回执前离开。
    }
  }

  Future<void> _receive(HttpRequest request) async {
    paths.add(request.uri.path);
    authorizations.add(request.headers.value(HttpHeaders.authorizationHeader));
    final response = request.response..headers.contentType = ContentType.json;
    Map<String, dynamic> body = {};
    if (request.method == 'POST') {
      body = jsonDecode(
        await utf8.decoder.bind(request).join(),
      ) as Map<String, dynamic>;
    }
    switch (request.uri.path) {
      case '/project/v1/gui-shares':
        response.write(
          jsonEncode({
            'ok': true,
            'sessions': [
              {
                'session_id': _alias,
                'receipt': _receipt,
                'title': '展品整理',
                'harness': 'codex',
                'model': 'fixture',
                'after': 0,
                'expires_in': 600,
                'supports_turn_replay': true,
                if (supportsApprovals) 'supports_approvals': true,
              },
            ],
          }),
        );
      case '/project/v1/sessions/$_alias/gui-history':
        final after = body['after'] as int;
        response.write(
          jsonEncode({
            'ok': true,
            'session_id': _alias,
            'harness': 'codex',
            'after': submissions.isEmpty ? 0 : 1,
            'retained_after': 0,
            'next_after': finished ? 1 : after,
            'has_more': false,
            'continuations': [
              if (submissions.isNotEmpty && after == 0)
                {
                  'seq': 1,
                  'turn_id': turnId,
                  'status': finished ? 'completed' : 'running',
                  'created_at': 100,
                  'finished_at': finished ? 101 : null,
                  'user_text': _question,
                  'assistant_text': finished ? _answer : '',
                },
            ],
          }),
        );
      case '/project/v1/sessions/$_alias/gui-continuations':
        submissions.add(body);
        final stream = _ReplyStream(response, body['turn_id'] as String);
        if (scriptedReply case final script?) {
          script(stream);
        } else {
          stream.request();
          await response.flush();
          firstStream.complete(stream);
          return;
        }
      case '/project/v1/sessions/$_alias/gui-replay':
        replays.add(body);
        final stream = _ReplyStream(response, body['turn_id'] as String)
          ..request();
        scriptedReplay?.call(stream);
        await response.flush();
        replayStream.complete(stream);
        return;
      case '/project/v1/sessions/$_alias/gui-permission':
        approvals.add((body: body, response: response));
        approvalReceived
            .putIfAbsent(approvals.length, Completer<void>.new)
            .complete();
        if (holdApprovals) return;
        response.statusCode = permissionStatus;
        if (permissionStatus == 307) {
          response.headers.set('Location', '/forbidden-redirect');
        }
        response.write(jsonEncode({'ok': true, 'code': ?permissionError}));
      default:
        response.statusCode = 404;
    }
    await response.close();
  }
}

void main() {
  _HttpWidgetBinding();
  late _ApprovalHost host;
  final service = OxHarnessService();

  setUp(() async {
    host = _ApprovalHost(
      await HttpServer.bind(InternetAddress.loopbackIPv4, 0),
    );
  });
  tearDown(() async => host.server.close(force: true));

  test('审批 wire 限定请求、已鉴权作用域和可发布事件字段', () async {
    host.holdApprovals = false;
    final share = (await service.listGuiShares(
      host.config,
      call: OxHarnessCall(),
    )).single;
    expect(share.supportsApprovals, isTrue);
    final title = '${'🔴' * 240}…';
    final detail = '测' * 4000;
    host.scriptedReply = (stream) {
      stream.emit('permission_request', {
        'approval_id': '不合法',
        'title': _approvalTitle,
        'detail': _approvalDetail,
      });
      stream.emit('permission_request', {
        'approval_id': _approvalId,
        'title': '长' * 242,
        'detail': _approvalDetail,
      });
      stream.emit('permission_request', {
        'approval_id': _approvalId,
        'title': title,
        'detail': '$detail字',
      });
      stream.emit('permission_request', {
        'approval_id': _approvalId,
        'title': title,
        'detail': detail,
        'raw_parameters': '私有参数',
      });
      stream.emit('permission_answered', {
        'approval_id': _approvalId,
        'allowed': 'true',
      });
      stream.emit('permission_answered', {
        'approval_id': _approvalId,
        'allowed': true,
        'private': '内部信息',
      });
      stream.emit('permission_expired', {'approval_id': _nextApprovalId});
      stream.emit('permission_resolved', {
        'approval_id': _approvalId,
        'title': _approvalTitle,
      });
      stream.emit('done', {'text': _answer});
    };
    final turn = '1' * 32;
    final events = <OxHarnessEvent>[];
    expect(
      await service.continueGuiShare(
        host.config,
        share,
        after: 0,
        turnId: turn,
        text: _question,
        call: OxHarnessCall(),
        onText: (_) {},
        onEvent: events.add,
      ),
      _answer,
    );
    expect(host.submissions.single['interactive_permissions'], true);
    expect(events.map((event) => event.type), [
      'permission_request',
      'permission_answered',
      'permission_expired',
      'permission_resolved',
    ]);
    expect(events.first.raw, {
      'type': 'permission_request',
      'session_id': _alias,
      'event_seq': 4,
      'approval_id': _approvalId,
      'title': title,
      'detail': detail,
    });
    expect(
      events[1].raw.keys,
      unorderedEquals([
        'type',
        'session_id',
        'event_seq',
        'approval_id',
        'allowed',
      ]),
    );
    expect(
      events.last.raw.keys,
      unorderedEquals(['type', 'session_id', 'event_seq']),
    );

    Future<void> decide([String approval = _approvalId]) =>
        service.decideGuiPermission(
          host.config,
          share,
          turnId: turn,
          approvalId: approval,
          allow: true,
          call: OxHarnessCall(),
        );
    await decide();
    expect(host.approvals.single.body, {
      'receipt': _receipt,
      'turn_id': turn,
      'approval_id': _approvalId,
      'decision': 'allow_once',
    });
    await expectLater(
      decide('$_approvalId\n'),
      throwsA(isA<OxHarnessException>()),
    );
    expect(host.approvals, hasLength(1));
    host.permissionStatus = 307;
    await expectLater(decide(), throwsA(isA<OxHarnessException>()));
    expect(host.paths, isNot(contains('/forbidden-redirect')));
    host.permissionStatus = 409;
    host.permissionError = 'gui_permission_unavailable';
    await expectLater(decide(), throwsA(isA<OxGuiPermissionUnavailable>()));
    expect(host.authorizations, everyElement('Bearer $_token'));

    host.supportsApprovals = false;
    final old = (await service.listGuiShares(
      host.config,
      call: OxHarnessCall(),
    )).single;
    expect(old.supportsApprovals, isFalse);
    host.scriptedReply = (stream) {
      stream.request();
      stream.emit('permission_resolved');
      stream.emit('done', {'text': _answer});
    };
    events.clear();
    await service.continueGuiShare(
      host.config,
      old,
      after: 0,
      turnId: '2' * 32,
      text: _question,
      call: OxHarnessCall(),
      onText: (_) {},
      onEvent: events.add,
    );
    expect(
      host.submissions.last.containsKey('interactive_permissions'),
      isFalse,
    );
    expect(events.map((event) => event.type), [
      'permission',
      'permission_resolved',
    ]);
    expect(
      events.first.raw.keys,
      unorderedEquals(['type', 'session_id', 'event_seq']),
    );
  });

  group('续聊审批界面', () {
    late OxAppProviders providers;
    late OxChatRuntimeController chat;

    setUp(() {
      providers = OxAppProviders(harnessService: service)
        ..upsertAgent(
          OxAgentSummary(
            id: 'remote',
            name: '书房电脑',
            harness: 'codex',
            harnessEndpoint: host.endpoint,
            harnessToken: _token,
          ),
        );
      chat = OxChatRuntimeController(
        appProviders: providers,
        seedInitialDemo: false,
        resumeHarness: false,
      );
    });
    tearDown(() {
      chat.dispose();
      providers.dispose();
    });

    Finder button(String label) => find.widgetWithText(OxButton, label);
    OxButton buttonWidget(WidgetTester tester, String label) =>
        tester.widget<OxButton>(button(label));
    Finder iconButton(String label) => find.byWidgetPredicate(
      (widget) => widget is OxIconButton && widget.semanticLabel == label,
    );

    Future<void> waitFor(WidgetTester tester, bool Function() ready) async {
      for (var count = 0; !ready() && count < 60; count++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 15)),
        );
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(ready(), isTrue);
    }

    Future<void> openShare(WidgetTester tester) async {
      await tester.tap(find.text('从电脑聊天继续'));
      await tester.pumpAndSettle();
      final agent = tester.widget<OxRemoteHarnessAgentTile>(
        find.byType(OxRemoteHarnessAgentTile),
      );
      await tester.runAsync(agent.onTap as Future<void> Function());
      await tester.pumpAndSettle();
      final tile = tester.widget<OxListTile>(
        find.byKey(const ValueKey(_alias)),
      );
      await tester.runAsync(tile.onTap! as Future<void> Function());
      await tester.pumpAndSettle();
    }

    Future<_ReplyStream> send(WidgetTester tester) async {
      await tester.pumpWidget(
        OxThemeScope(
          tokens: OxThemes.paperInk,
          child: MaterialApp(
            home: Scaffold(
              body: OxRemoteConversations(
                runtime: chat,
                onOpen: null,
                providers: providers,
              ),
            ),
          ),
        ),
      );
      await openShare(tester);
      await tester.enterText(find.byType(EditableText), _question);
      await tester.pump();
      final submit =
          tester.widget<OxIconButton>(iconButton('发送')).onPressed!
              as Future<void> Function();
      final stream = (await tester.runAsync(() async {
        unawaited(submit());
        return await host.firstStream.future.timeout(
          const Duration(seconds: 3),
        );
      }))!;
      await waitFor(tester, () => button('允许一次').evaluate().isNotEmpty);
      return stream;
    }

    testWidgets('窄屏审批可读，提交不重复，失败重试和终态沿原回复流处理', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 700);
      addTearDown(tester.view.reset);
      final dispatcher = tester.binding.platformDispatcher;
      dispatcher.textScaleFactorTestValue = 1.55;
      addTearDown(dispatcher.clearTextScaleFactorTestValue);
      final stream = await send(tester);
      expect(find.text(_approvalTitle), findsOneWidget);
      expect(find.text(_approvalDetail), findsOneWidget);
      expect(buttonWidget(tester, '拒绝').tone, OxButtonTone.danger);
      final allow = buttonWidget(tester, '允许一次').onPressed!;
      await tester.runAsync(() async {
        allow();
        allow();
        await host.received(1).timeout(const Duration(seconds: 3));
      });
      await tester.pumpAndSettle();
      expect(host.approvals, hasLength(1));
      expect(buttonWidget(tester, '允许一次').onPressed, isNull);
      expect(buttonWidget(tester, '拒绝').onPressed, isNull);
      await tester.runAsync(() => host.rejectOrAccept(0, status: 422));
      await waitFor(tester, () => buttonWidget(tester, '拒绝').onPressed != null);
      expect(find.text('主机未确认接续（HTTP 422）。'), findsOneWidget);

      await tester.runAsync(() async {
        buttonWidget(tester, '拒绝').onPressed!();
        await host.received(2).timeout(const Duration(seconds: 3));
        await host.rejectOrAccept(1);
      });
      await waitFor(
        tester,
        () => find.text('已提交，等待电脑确认。').evaluate().isNotEmpty,
      );
      expect(host.approvals.last.body['decision'], 'reject');
      expect(buttonWidget(tester, '拒绝').onPressed, isNull);
      await tester.runAsync(() async {
        stream
          ..emit('permission_resolved')
          ..emit('permission_expired', {'approval_id': _nextApprovalId});
        await stream.response.flush();
      });
      await tester.pumpAndSettle();
      expect(button('允许一次'), findsOneWidget);
      await tester.runAsync(() async {
        stream.emit('permission_answered', {
          'approval_id': _approvalId,
          'allowed': false,
        });
        stream.emit('text', {'text': '正在整理其余便签。'});
        await stream.response.flush();
      });
      await waitFor(tester, () =>
          find.text('已拒绝。').evaluate().isNotEmpty &&
          replyText('正在整理其余便签。').evaluate().isNotEmpty);
      expect(button('允许一次'), findsNothing);
      expect(replyText('正在整理其余便签。'), findsOneWidget);

      await tester.runAsync(() async {
        stream.request(_nextApprovalId);
        stream.emit('permission_expired', {'approval_id': _nextApprovalId});
        await stream.response.flush();
      });
      await waitFor(tester, () => find.text('审批已过期。').evaluate().isNotEmpty);
      expect(button('拒绝'), findsNothing);
      await tester.runAsync(() => host.end(stream));
      await waitFor(tester, () => replyText(_answer).evaluate().isNotEmpty);
      expect(find.text('审批已过期。'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('审批回执中断后读取原轮，回放正文不重复且动作不重发', (tester) async {
      const initial = '已读一条。';
      const resumed = '已读一条。还有两条。';
      host.scriptedReplay = (stream) => stream
        ..emit('text', {'text': '已读'})
        ..emit('text', {'text': '一条。还有两条。'});
      final stream = await send(tester);
      await tester.runAsync(() async {
        stream.emit('text', {'text': initial});
        await stream.response.flush();
      });
      await waitFor(tester, () => replyText(initial).evaluate().isNotEmpty);
      await tester.runAsync(() async {
        buttonWidget(tester, '允许一次').onPressed!();
        await host.received(1).timeout(const Duration(seconds: 3));
        await host.rejectOrAccept(0, status: 503);
      });
      await tester.pump();
      expect(buttonWidget(tester, '允许一次').onPressed, isNull);
      await waitFor(tester, () => replyText(resumed).evaluate().isNotEmpty);
      final replay = (await tester.runAsync(
        () => host.replayStream.future.timeout(const Duration(seconds: 3)),
      ))!;
      expect(replyText(initial), findsNothing);
      expect(replyText(resumed), findsOneWidget);
      expect(host.replays, [{'receipt': _receipt, 'turn_id': host.turnId}]);
      expect(host.submissions, hasLength(1));
      expect(host.approvals, hasLength(1));
      expect(buttonWidget(tester, '拒绝').onPressed, isNotNull);
      await tester.runAsync(() => host.end(replay));
      await waitFor(tester, () => replyText(_answer).evaluate().isNotEmpty);
      expect(replyText(resumed), findsNothing);
      expect(button('允许一次'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('关面板后同轮重连，迟到回执不更改新审批并处理别处决定', (tester) async {
      await send(tester);
      await tester.runAsync(() async {
        buttonWidget(tester, '允许一次').onPressed!();
        await host.received(1).timeout(const Duration(seconds: 3));
      });
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel('关闭面板'));
      await tester.pumpAndSettle();
      expect(button('允许一次'), findsNothing);
      await openShare(tester);
      final stream = (await tester.runAsync(
        () => host.replayStream.future.timeout(const Duration(seconds: 3)),
      ))!;
      await waitFor(tester, () => button('允许一次').evaluate().isNotEmpty);
      final turn = host.turnId;
      expect(host.replays, [
        {'receipt': _receipt, 'turn_id': turn},
      ]);
      await tester.runAsync(() => host.rejectOrAccept(0));
      await tester.pumpAndSettle();
      expect(buttonWidget(tester, '拒绝').onPressed, isNotNull);
      await tester.runAsync(() async {
        buttonWidget(tester, '拒绝').onPressed!();
        await host.received(2).timeout(const Duration(seconds: 3));
        await host.rejectOrAccept(
          1,
          status: 409,
          error: 'gui_permission_unavailable',
        );
      });
      await waitFor(
        tester,
        () => find.text('审批已过期或已在别处处理。').evaluate().isNotEmpty,
      );
      expect(button('拒绝'), findsNothing);
      expect(host.approvals.last.body, {
        'receipt': _receipt,
        'turn_id': turn,
        'approval_id': _approvalId,
        'decision': 'reject',
      });
      await tester.runAsync(() async {
        stream.emit('permission_answered', {
          'approval_id': _approvalId,
          'allowed': true,
        });
        await stream.response.flush();
      });
      await waitFor(tester, () => find.text('已允许一次。').evaluate().isNotEmpty);
      expect(button('允许一次'), findsNothing);
      await tester.runAsync(() => host.end(stream));
      await waitFor(tester, () => replyText(_answer).evaluate().isNotEmpty);
      expect(host.submissions, hasLength(1));
      expect(tester.takeException(), isNull);
    });
  });
}
