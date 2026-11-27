import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/services/harness/harness.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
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
  void Function(OxHarnessEvent)? onProgress;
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
    void Function(OxHarnessEvent)? onEvent,
  }) {
    this.call = call;
    this.onText = onText;
    onProgress = onEvent;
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
  late Completer<void> releaseIncrement, incrementSent;
  bool completed = false, running = false;
  bool withProgress = false, reconnect = false;
  bool withRecent = false, recentDenied = false;
  late Completer<void> reattached;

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
    releaseIncrement = Completer<void>();
    incrementSent = Completer<void>();
    completed = false;
    running = false;
    withProgress = false;
    reconnect = false;
    withRecent = false;
    recentDenied = false;
    reattached = Completer<void>();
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
          if (recentDenied) {
            response.statusCode = HttpStatus.notFound;
            response.write('{"ok":false,"code":"gui_share_unavailable"}');
            break;
          }
          final after = body['after'] as int;
          cursors.add(after);
          final head = withProgress ? 8 : 3;
          final resumed = reconnect && submissions.isNotEmpty;
          final rows = <Map<String, dynamic>>[
            if (after == 0) turn(1, '1' * 32, '整理会议', '周一开会。'),
            if (withProgress && after == 0)
              for (var seq = 2; seq < head; seq++)
                turn(seq, '$seq' * 32, '历史问题 $seq', '归档内容。\n' * 7),
            if (after == (withProgress ? head - 1 : 1))
              if (running)
                {
                  ...turn(head, '$head' * 32, '还有什么？', ''),
                  'status': 'running',
                  'finished_at': null,
                }
              else
                turn(head, '$head' * 32, '还有什么？', '周三有例会。'),
            if (after > 0 &&
                after <= head &&
                (resumed || (after == head && completed)))
              if (completed)
                turn(
                  head + 1,
                  submissions.last['turn_id'] as String,
                  input,
                  answer,
                )
              else
                {
                  ...turn(
                    head + 1,
                    submissions.first['turn_id'] as String,
                    input,
                    '',
                  ),
                  'status': 'running',
                  'finished_at': null,
                },
          ];
          response.write(
            jsonEncode({
              'ok': true,
              'session_id': share,
              'harness': 'codex',
              'after': completed || resumed ? head + 1 : head,
              'retained_after': 0,
              'next_after': rows.lastWhere(
                (row) => row['status'] != 'running',
                orElse: () => {'seq': after},
              )['seq'],
              'has_more': after == 0,
              'continuations': rows,
              if (withRecent && after == 0)
                'recent_messages': const [
                  {'role': 'user', 'text': '电脑上的原提问'},
                  {'role': 'assistant', 'text': '电脑上的原答复'},
                ],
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
            ..headers.set('x-ox-turn-id', body['turn_id'] as String);
          var seq = 0;
          void event(String type, [Map<String, Object> fields = const {}]) {
            response.writeln(
              jsonEncode({
                'session_id': share,
                'event_seq': ++seq,
                'type': type,
                ...fields,
              }),
            );
          }
          if (withProgress && submissions.length == 1) {
            event('thinking', {'text': '先核对会议记录。'});
            event('tool_call', {'name': 'calendar', 'arguments': '内部工具参数'});
            event('tool_call', {'name': 'calendar'});
            event('tool_result', {'name': 'calendar', 'is_error': false});
            event('permission', {'message': '内部审批细节'});
          }
          event('text', {'text': '正在整理日程'});
          if (submissions.length == 1) {
            await response.flush();
            streamStarted.complete();
            if (withProgress) {
              await releaseIncrement.future;
              event('tool_result', {
                'name': 'calendar',
                'is_error': true,
                'content': '内部工具输出',
              });
              event('thinking', {'text': '再检查时间重叠。'});
              event('text', {'text': '\n随后核对这周的安排。\n' * 10});
              await response.flush();
              incrementSent.complete();
            }
            await releaseStream.future;
          } else {
            if (reconnect) {
              await response.flush();
              reattached.complete();
              await releaseStream.future;
            }
            completed = true;
            event('done', {'text': answer});
          }
        default:
          response.statusCode = 404;
      }
      await response.close();
    });
  });

  tearDown(() async {
    if (!releaseIncrement.isCompleted) releaseIncrement.complete();
    if (!releaseStream.isCompleted) releaseStream.complete();
    chat.dispose();
    providers.dispose();
    await host.close(force: true);
  });

  Future<void> show(
    WidgetTester tester,
    OxHarnessService service, {
    String? statePath,
  }) async {
    providers = OxAppProviders(
      harnessService: service,
      persistence: statePath == null
          ? null
          : OxPersistenceService(filePath: statePath),
    )..upsertAgent(agent);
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
  Finder iconButton(String label) => find.byWidgetPredicate(
    (widget) => widget is OxIconButton && widget.semanticLabel == label,
  );
  Finder composer() => find.descendant(
    of: find.byType(OxTextField),
    matching: find.byType(EditableText),
  );
  Future<void> Function() send(WidgetTester tester, String label) =>
      (label == '重试发送'
              ? tester.widget<OxButton>(button(label)).onPressed!
              : tester.widget<OxIconButton>(iconButton(label)).onPressed!)
          as Future<void> Function();

  Future<void> closeApp(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    chat.dispose();
    providers.dispose();
  }

  testWidgets('重新创建应用时恢复同一分享的草稿和已接收轮次', (tester) async {
    reconnect = true;
    final folder = Directory.systemTemp.createTempSync('ox-remote-draft-');
    addTearDown(() => folder.deleteSync(recursive: true));
    final path = '${folder.path}/state.json';
    await show(tester, OxHarnessService(), statePath: path);
    await selectShare(tester);
    await tester.enterText(composer(), input);
    await tester.pump();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(composer(), findsNothing);
    expect(button('刷新分享'), findsOneWidget);
    final shared = tester.widget<OxListTile>(find.byKey(const ValueKey(share)));
    await tester.runAsync(shared.onTap! as Future<void> Function());
    await tester.pumpAndSettle();
    expect(tester.widget<EditableText>(composer()).controller.text, input);
    await closeApp(tester);

    await show(tester, OxHarnessService(), statePath: path);
    await selectShare(tester);
    expect(tester.widget<EditableText>(composer()).controller.text, input);
    expect(submissions, isEmpty);

    final submit = send(tester, '发送');
    late Future<void> first;
    await tester.runAsync(() async {
      first = submit();
      await streamStarted.future.timeout(const Duration(seconds: 3));
    });
    await tester.pump();
    final file = Directory('$path.handoff').listSync().whereType<File>().single;
    final draft = file.readAsStringSync();
    expect(draft, contains(submissions.first['turn_id']));
    expect(draft, isNot(contains(token)));
    expect(draft, isNot(contains(receipt)));
    await closeApp(tester);

    await show(tester, OxHarnessService(), statePath: path);
    await selectShare(tester);
    await tester.runAsync(() async {
      try {
        await reattached.future.timeout(const Duration(seconds: 3));
      } finally {
        releaseStream.complete();
      }
      await first;
      for (var attempt = 0; !completed && attempt < 30; attempt++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
    });
    for (
      var attempt = 0;
      composer().evaluate().isEmpty && attempt < 50;
      attempt++
    ) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
    await tester.pumpAndSettle();
    expect(submissions, hasLength(2));
    expect(submissions.last, submissions.first);
    expect(find.text(answer), findsOneWidget);
    expect(find.text(input), findsOneWidget);
    expect(composer(), findsOneWidget);
    expect(tester.widget<EditableText>(composer()).controller.text, isEmpty);
    expect(file.existsSync(), isFalse);
    expect(chat.currentDraft, '本机的日程草稿');
  });

  testWidgets('真实传输分页并流式接续，断线重试沿用同一提交', (tester) async {
    withRecent = true;
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 650);
    addTearDown(tester.view.reset);
    await show(tester, OxHarnessService());
    final localCount = chat.sessions.length;
    expect(auth, isEmpty);
    final recent = find.text('电脑最近消息 · 2 条');
    expect(recent, findsNothing);
    running = true;
    await selectShare(tester);
    expect(cursors, [0, 1]);
    expect(find.text(title), findsOneWidget);
    expect(recent, findsOneWidget);
    expect(find.text('电脑上的原提问'), findsNothing);
    await tester.ensureVisible(recent);
    await tester.tap(recent);
    await tester.pumpAndSettle();
    expect(find.text('电脑上的原提问'), findsOneWidget);
    expect(find.text('电脑上的原答复'), findsOneWidget);
    await tester.tap(recent);
    await tester.pumpAndSettle();
    await tester.enterText(composer(), input);
    await tester.pump();
    expect(tester.widget<OxIconButton>(iconButton('发送')).onPressed, isNull);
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
    expect(iconButton('发送'), findsNothing);
    expect(composer(), findsNothing);
    expect(find.text('公开思考'), findsNothing);
    expect(submissions, hasLength(1));

    await tester.runAsync(() async {
      releaseStream.complete();
      await first;
    });
    await tester.pumpAndSettle();
    expect(find.text(input), findsOneWidget);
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
    expect(recent, findsOneWidget);
    expect(tester.widget<EditableText>(composer()).controller.text, isEmpty);

    tester.view.viewInsets = const FakeViewPadding(bottom: 320);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    recentDenied = true;
    await tester.runAsync(send(tester, '刷新历史'));
    await tester.pumpAndSettle();
    expect(recent, findsNothing);
    expect(find.text('这条共享对话已结束，请回到列表。'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('关闭面板'));
    await tester.pumpAndSettle();
    expect(chat.sessions, hasLength(localCount));
    expect(chat.currentDraft, '本机的日程草稿');
  });

  testWidgets('真实活动可展开，增量保留阅读位置，重试复用提交并清空活动', (tester) async {
    withProgress = true;
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 720);
    addTearDown(tester.view.reset);
    final dispatcher = tester.binding.platformDispatcher;
    dispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(
      disableAnimations: true,
    );
    addTearDown(dispatcher.clearAccessibilityFeaturesTestValue);
    await show(tester, OxHarnessService());
    await selectShare(tester);
    expect(cursors, [0, 7]);
    await tester.enterText(composer(), input);
    await tester.pump();
    final submit = send(tester, '发送');
    late Future<void> first;
    await tester.runAsync(() async {
      first = submit();
      await streamStarted.future.timeout(const Duration(seconds: 3));
      await Future<void>.delayed(const Duration(milliseconds: 30));
    });
    await tester.pumpAndSettle();
    expect(find.text('公开思考'), findsOneWidget);
    expect(find.text('先核对会议记录。'), findsNothing);
    expect(find.text('请在电脑处理审批。'), findsOneWidget);
    final thinking = find.text('公开思考');
    await tester.ensureVisible(thinking);
    await tester.tap(thinking);
    await tester.pump();
    expect(find.text('先核对会议记录。'), findsOneWidget);
    expect(
      tester
          .widgetList<AnimatedRotation>(find.byType(AnimatedRotation))
          .any(
            (rotation) =>
                rotation.turns == 0.5 && rotation.duration == Duration.zero,
          ),
      isTrue,
    );
    final tools = find.text('工具动态 · 2');
    await tester.ensureVisible(tools);
    await tester.tap(tools);
    await tester.pump();
    expect(find.text('calendar'), findsNWidgets(2));
    expect(find.text('已完成'), findsOneWidget);
    expect(find.text('运行中'), findsOneWidget);
    expect(find.text('内部工具参数'), findsNothing);
    expect(find.text('内部审批细节'), findsNothing);
    expect(button('批准'), findsNothing);

    final timeline = find.byKey(const ValueKey(share));
    final scroll = tester.widget<ListView>(timeline).controller!.position;
    await tester.drag(timeline, const Offset(0, 300));
    await tester.pumpAndSettle();
    expect(button('回到最新'), findsOneWidget);
    final readingOffset = scroll.pixels;
    await tester.runAsync(() async {
      releaseIncrement.complete();
      await incrementSent.future.timeout(const Duration(seconds: 3));
      await Future<void>.delayed(const Duration(milliseconds: 30));
    });
    await tester.pumpAndSettle();
    expect(scroll.pixels, closeTo(readingOffset, 1));
    expect(button('回到最新'), findsOneWidget);
    await tester.tap(button('回到最新'));
    await tester.pumpAndSettle();
    expect(scroll.extentAfter, lessThan(2));
    expect(find.textContaining('随后核对这周的安排'), findsOneWidget);
    final answerField = find.byWidgetPredicate(
      (widget) =>
          widget is EditableText &&
          widget.readOnly &&
          widget.controller.text.contains('随后核对这周的安排'),
    );
    expect(answerField, findsOneWidget);
    expect(find.text('内部工具输出'), findsNothing);
    await tester.runAsync(() async {
      releaseStream.complete();
      await first;
    });
    await tester.pumpAndSettle();
    await tester.runAsync(send(tester, '重试发送'));
    await tester.pumpAndSettle();
    expect(submissions, hasLength(2));
    expect(submissions.last, submissions.first);
    expect(submissions.first['after'], 8);
    expect(find.text(answer), findsOneWidget);
    expect(find.text('公开思考'), findsNothing);
    expect(find.text('工具动态 · 2'), findsNothing);
    expect(find.text('请在电脑处理审批。'), findsNothing);
  });

  testWidgets('连接改绑与结束接续都会断开本机流并丢弃迟到回调', (tester) async {
    final service = _LateReplyService();
    await show(tester, service);
    await selectShare(tester);
    await tester.enterText(composer(), input);
    await tester.pump();
    final pending = send(tester, '发送')();
    service.onProgress!(
      const OxHarnessEvent({'type': 'thinking', 'text': '此连接的思考过程'}),
    );
    await tester.pump();
    expect(find.text('公开思考'), findsOneWidget);
    providers.upsertAgent(agent.copyWith(harnessToken: 'new-test-credential'));
    await tester.pumpAndSettle();
    expect(service.call.isCancelled, isTrue);
    expect(service.call.shouldStopRemote, isFalse);
    service.onText('过期回调');
    service.onProgress!(
      const OxHarnessEvent({'type': 'tool_call', 'name': '过期工具'}),
    );
    service.reply.complete('过期回复');
    await pending;
    await tester.pumpAndSettle();
    expect(find.textContaining('请重新选择远端 Agent'), findsOneWidget);
    expect(find.text('过期回调'), findsNothing);
    expect(find.text('过期回复'), findsNothing);
    expect(find.text('公开思考'), findsNothing);
    expect(find.textContaining('过期工具'), findsNothing);

    await selectShare(tester);
    expect(tester.widget<EditableText>(composer()).controller.text, isEmpty);
    await tester.enterText(composer(), input);
    await tester.pump();
    final leaving = send(tester, '发送')();
    await tester.tap(find.bySemanticsLabel('关闭面板'));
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
