import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/services/harness/harness.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/cross_platform/remote_conversations.dart';
import 'package:orionekox/features/cross_platform/remote_harness_agents.dart';

class _RealHttpBinding extends AutomatedTestWidgetsFlutterBinding {
  @override
  bool get overrideHttpClient => false;
}

class _LateReplyService extends OxHarnessService {
  late OxHarnessCall call;
  late void Function(String) onText;
  late Completer<String> reply;

  @override
  Future<String> continueGuiShare(
    OxHarnessConnectionConfig config,
    OxGuiShare share, {
    required int after,
    required String turnId,
    required String text,
    required OxHarnessCall call,
    required void Function(String) onText,
  }) {
    this.call = call;
    this.onText = onText;
    reply = Completer<String>();
    return reply.future;
  }
}

void main() {
  _RealHttpBinding();
  const share = 'oxg_0123456789abcdef0123456789abcdef';
  const title = '日程整理';
  const input = '补充下周的日程';
  const answer = '下周日程已整理。';
  const token = 'test-device-credential';
  final receipt = 'R' * 43;
  late HttpServer host;
  late OxAppProviders providers;
  late OxChatRuntimeController chat;
  late OxAgentSummary agent;
  late List<String> auth;
  late List<int> cursors;
  late List<Map<String, dynamic>> submissions;
  late Completer<void> streamStarted, releaseStream;
  bool completed = false, running = false;

  Map<String, dynamic> turn(int seq, String id, String user, String reply) => {
    'seq': seq,
    'turn_id': id,
    'status': 'completed',
    'created_at': 100,
    'finished_at': 101,
    'user_text': user,
    'assistant_text': reply,
  };

  setUp(() async {
    auth = [];
    cursors = [];
    submissions = [];
    streamStarted = Completer<void>();
    releaseStream = Completer<void>();
    completed = false;
    running = false;
    host = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    agent = OxAgentSummary(
      id: 'remote',
      name: '书房电脑',
      harness: 'codex',
      harnessEndpoint: 'http://127.0.0.1:${host.port}/project',
      harnessToken: token,
    );
    host.listen((request) async {
      auth.add(request.headers.value(HttpHeaders.authorizationHeader) ?? '');
      final response = request.response..headers.contentType = ContentType.json;
      switch (request.uri.path) {
        case '/project/v1/gui-shares':
          response.write(
            jsonEncode({
              'ok': true,
              'sessions': [
                {
                  'session_id': share,
                  'title': title,
                  'harness': 'codex',
                  'model': 'fixture-model',
                  'receipt': receipt,
                  'after': 3,
                  'expires_in': 600,
                },
              ],
            }),
          );
        case '/project/v1/sessions/$share/gui-history':
          final body =
              jsonDecode(await utf8.decoder.bind(request).join()) as Map;
          expect(body['receipt'], receipt);
          final after = body['after'] as int;
          cursors.add(after);
          final rows = [
            if (after == 0) turn(1, '1' * 32, '整理会议', '周一开会。'),
            if (after == 1)
              if (running)
                {
                  ...turn(3, '3' * 32, '还有什么？', ''),
                  'status': 'running',
                  'finished_at': null,
                }
              else
                turn(3, '3' * 32, '还有什么？', '周三有例会。'),
            if (after == 3 && completed)
              turn(4, submissions.last['turn_id'] as String, input, answer),
          ];
          response.write(
            jsonEncode({
              'ok': true,
              'session_id': share,
              'harness': 'codex',
              'after': completed ? 4 : 3,
              'retained_after': 0,
              'next_after': rows.isEmpty || running && after == 1
                  ? after
                  : rows.last['seq'],
              'has_more': after == 0,
              'continuations': rows,
            }),
          );
        case '/project/v1/sessions/$share/gui-continuations':
          final body = jsonDecode(
            await utf8.decoder.bind(request).join(),
          ) as Map<String, dynamic>;
          submissions.add(body);
          response
            ..bufferOutput = false
            ..headers.contentType = ContentType(
              'application',
              'x-ndjson',
              charset: 'utf-8',
            )
            ..headers.set('x-ox-turn-id', body['turn_id'] as String)
            ..writeln(
              jsonEncode({
                'session_id': share,
                'event_seq': 1,
                'type': 'text',
                'text': '正在整理日程',
              }),
            );
          if (submissions.length == 1) {
            await response.flush();
            streamStarted.complete();
            await releaseStream.future;
          } else {
            completed = true;
            response.writeln(
              jsonEncode({
                'session_id': share,
                'event_seq': 2,
                'type': 'done',
                'text': answer,
              }),
            );
          }
        default:
          response.statusCode = 404;
      }
      await response.close();
    });
  });

  tearDown(() async {
    if (!releaseStream.isCompleted) releaseStream.complete();
    chat.dispose();
    providers.dispose();
    await host.close(force: true);
  });

  Future<void> show(WidgetTester tester, OxHarnessService service) async {
    providers = OxAppProviders(harnessService: service)..upsertAgent(agent);
    chat = OxChatRuntimeController(
      appProviders: providers,
      seedInitialDemo: false,
      resumeHarness: false,
    );
    chat.saveDraft('本机的日程草稿');
    await tester.pumpWidget(
      OxThemeScope(
        tokens: OxThemes.paperInk,
        child: MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: OxRemoteConversations(
                runtime: chat,
                onOpen: null,
                providers: providers,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('从电脑聊天继续'));
    await tester.pumpAndSettle();
  }

  Future<void> selectShare(WidgetTester tester) async {
    final tile = tester.widget<OxRemoteHarnessAgentTile>(
      find.byType(OxRemoteHarnessAgentTile),
    );
    await tester.runAsync(tile.onTap as Future<void> Function());
    await tester.pumpAndSettle();
    final row = tester.widget<OxListTile>(find.byKey(const ValueKey(share)));
    await tester.runAsync(row.onTap! as Future<void> Function());
    await tester.pumpAndSettle();
  }

  Finder button(String label) => find.widgetWithText(OxButton, label);
  Finder composer() => find.descendant(
    of: find.byType(OxTextField),
    matching: find.byType(EditableText),
  );
  Future<void> Function() send(WidgetTester tester, String label) =>
      tester.widget<OxButton>(button(label)).onPressed!
          as Future<void> Function();

  testWidgets('真实传输分页并流式接续，断线重试沿用同一提交', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 650);
    addTearDown(tester.view.reset);
    await show(tester, OxHarnessService());
    final localCount = chat.sessions.length;
    expect(auth, isEmpty);
    running = true;
    await selectShare(tester);
    expect(cursors, [0, 1]);
    expect(find.text('临时接续 · 消息发送到电脑原聊天'), findsOneWidget);
    await tester.enterText(composer(), input);
    await tester.pump();
    expect(tester.widget<OxButton>(button('发送')).onPressed, isNull);
    expect(find.text('电脑正在回复。'), findsOneWidget);
    running = false;
    await tester.runAsync(send(tester, '刷新历史'));
    await tester.pumpAndSettle();
    expect(find.text('周三有例会。'), findsOneWidget);
    final submit = send(tester, '发送');
    late Future<void> first;
    await tester.runAsync(() async {
      first = submit();
      await streamStarted.future.timeout(const Duration(seconds: 3));
      await submit();
      await Future<void>.delayed(const Duration(milliseconds: 30));
    });
    await tester.pump();
    expect(find.text('正在整理日程'), findsOneWidget);
    expect(tester.widget<OxButton>(button('发送')).onPressed, isNull);
    expect(submissions, hasLength(1));

    await tester.runAsync(() async {
      releaseStream.complete();
      await first;
    });
    await tester.pumpAndSettle();
    expect(tester.widget<EditableText>(composer()).controller.text, input);
    expect(find.text('重试发送'), findsOneWidget);
    await tester.runAsync(send(tester, '重试发送'));
    await tester.pumpAndSettle();
    expect(submissions, hasLength(2));
    expect(submissions.last, submissions.first);
    expect(submissions.first['after'], 3);
    expect(submissions.first['text'], input);
    expect(submissions.first['turn_id'], matches(r'^[0-9a-f]{32}$'));
    expect(cursors, [0, 1, 1, 3]);
    expect(auth, everyElement('Bearer $token'));
    expect(find.text(answer), findsOneWidget);
    expect(tester.widget<EditableText>(composer()).controller.text, isEmpty);

    tester.view.viewInsets = const FakeViewPadding(bottom: 320);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    await tester.tap(button('结束接续'));
    await tester.pumpAndSettle();
    expect(chat.sessions, hasLength(localCount));
    expect(chat.currentDraft, '本机的日程草稿');
  });

  testWidgets('连接改绑与结束接续都会断开本机流并丢弃迟到回调', (tester) async {
    final service = _LateReplyService();
    await show(tester, service);
    await selectShare(tester);
    await tester.enterText(composer(), input);
    await tester.pump();
    final pending = send(tester, '发送')();
    providers.upsertAgent(agent.copyWith(harnessToken: 'new-test-credential'));
    await tester.pumpAndSettle();
    expect(service.call.isCancelled, isTrue);
    expect(service.call.shouldStopRemote, isFalse);
    service.onText('过期回调');
    service.reply.complete('过期回复');
    await pending;
    await tester.pumpAndSettle();
    expect(find.textContaining('请重新选择远端 Agent'), findsOneWidget);
    expect(find.text('过期回调'), findsNothing);
    expect(find.text('过期回复'), findsNothing);

    await selectShare(tester);
    expect(tester.widget<EditableText>(composer()).controller.text, isEmpty);
    await tester.enterText(composer(), input);
    await tester.pump();
    final leaving = send(tester, '发送')();
    await tester.tap(button('结束接续'));
    await tester.pumpAndSettle();
    expect(service.call.isCancelled, isTrue);
    expect(service.call.shouldStopRemote, isFalse);
    service.reply.complete('关闭后回复');
    await leaving;
    await tester.pumpAndSettle();
    expect(find.text('关闭后回复'), findsNothing);
    expect(chat.currentDraft, '本机的日程草稿');
  });
}
