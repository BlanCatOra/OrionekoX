import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/services/attachments/ox_shared_attachment_documents.dart';
import 'package:orionekox/core/services/harness/harness.dart';
import 'package:orionekox/core/services/harness/harness_transport.dart'
    show OxGuiHandoffTransport;
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/widgets/ox_text_passage.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/cross_platform/remote_gui_attachment_preview.dart';
import 'package:orionekox/features/cross_platform/remote_conversations.dart';
import 'package:orionekox/features/cross_platform/remote_harness_agents.dart';
import 'package:ox_chat/ox_chat.dart';

enum _PreviewResponse { verified, badDigest, paused, revoked }

class _RealHttpBinding extends AutomatedTestWidgetsFlutterBinding {
  @override
  bool get overrideHttpClient => false;
}

class _LateReplyService extends OxHarnessService {
  final started = Completer<void>.sync();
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
    OxHarnessAttachment? attachment,
  }) {
    this.call = call;
    this.onText = onText;
    onProgress = onEvent;
    reply = Completer<String>();
    if (!started.isCompleted) started.complete();
    return reply.future;
  }
}

void main() {
  _RealHttpBinding();
  const share = 'oxg_0123456789abcdef0123456789abcdef';
  const secondShare = 'oxg_fedcba9876543210fedcba9876543210';
  const title = '日程整理';
  const input = '补充下周的日程';
  const answer = '下周日程已整理。';
  const token = 'test-device-credential';
  const imageName = '下周会议地点示意图.png';
  const textName = '下周会议行动项和待确认事项的长文件名.txt';
  const binaryName = '参考资料.pdf';
  final receipt = 'R' * 43;
  final imageBytes = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGOw7FgAAAJfAWJ6SAq1AAAAAElFTkSuQmCC',
  );
  final textBytes = utf8.encode(
    List.generate(45, (index) => '第 ${index + 1} 项由电脑整理。').join('\n'),
  );
  final binaryBytes = [...ascii.encode('%PDF-1.4\n'), 0, 1, 2, 3];
  late HttpServer host;
  late OxAppProviders providers;
  late OxChatRuntimeController chat;
  late OxAgentSummary agent;
  late List<String> auth;
  late List<int> cursors;
  late List<Map<String, dynamic>> submissions;
  late List<Map<String, dynamic>> replays;
  late List<Map<String, dynamic>> previews;
  late List<({String mime, List<int> bytes})> uploads;
  late Completer<void> streamStarted, releaseStream;
  late Completer<void> releaseIncrement, incrementSent;
  bool completed = false, running = false;
  bool withProgress = false, reconnect = false;
  bool withRecent = false, recentDenied = false;
  bool withAttachment = false, withSecondShare = false;
  bool withTurnReplay = false, withHistoryAttachments = false;
  bool originalUploadWins = false, rejectHistory = false;
  bool historyPruned = false;
  bool withAttachmentRead = false, withBinaryPreview = false;
  late _PreviewResponse previewResponse;
  late Completer<void> previewPaused, resumePreview;
  String? receivedStatus;
  late Completer<void> reattached;
  late Completer<void> replayStarted, finishReplay;

  Map<String, dynamic> turn(int seq, String id, String user, String reply) => {
    'seq': seq,
    'turn_id': id,
    'status': 'completed',
    'created_at': 100,
    'finished_at': 101,
    'user_text': user,
    'assistant_text': reply,
  };

  Map<String, Object> historyAttachment(String name, String kind, int bytes) =>
      {
        'id': 'a' * 64,
        'name': name,
        'kind': kind,
        'mime': kind == 'image' ? 'image/png' : 'application/octet-stream',
        'bytes': bytes,
        'sha256': 'b' * 64,
      };

  ({Map<String, Object> attachment, List<int> data}) previewFor(String turnId) {
    final first = turnId == '1' * 32;
    final image = first && !withBinaryPreview;
    final data = image
        ? imageBytes
        : first
        ? binaryBytes
        : textBytes;
    return (
      attachment: {
        'id': (first ? 'a' : 'c') * 64,
        'name': image
            ? imageName
            : first
            ? binaryName
            : textName,
        'kind': image ? 'image' : 'file',
        'mime': image
            ? 'image/png'
            : first
            ? 'application/pdf'
            : 'text/plain',
        'bytes': data.length,
        'sha256': sha256.convert(data).toString(),
      },
      data: data,
    );
  }

  Map<String, dynamic> receivedTurn(int seq) {
    final received = originalUploadWins ? submissions.first : submissions.last;
    final status = receivedStatus ?? (completed ? 'completed' : 'running');
    return {
      ...turn(
        seq,
        received['turn_id'] as String,
        received['text'] as String,
        status == 'completed' ? answer : '',
      ),
      'status': status,
      if (status == 'running') 'finished_at': null,
      if (received['attachment'] case final Map attachment
          when withHistoryAttachments)
        'attachment': {
          for (final key in ['id', 'name', 'kind', 'mime', 'bytes', 'sha256'])
            key: attachment[key],
        },
    };
  }

  void startEvents(HttpResponse response, String turnId) {
    response
      ..bufferOutput = false
      ..headers.contentType = ContentType(
        'application',
        'x-ndjson',
        charset: 'utf-8',
      )
      ..headers.set('x-ox-turn-id', turnId);
  }

  void emit(
    HttpResponse response,
    int seq,
    String type,
    Map<String, Object> fields,
  ) {
    response.writeln(
      jsonEncode({
        'session_id': share,
        'event_seq': seq,
        'type': type,
        ...fields,
      }),
    );
  }

  setUp(() async {
    auth = [];
    cursors = [];
    submissions = [];
    replays = [];
    previews = [];
    uploads = [];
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
    withAttachment = false;
    withSecondShare = false;
    withTurnReplay = false;
    withHistoryAttachments = false;
    originalUploadWins = false;
    rejectHistory = false;
    historyPruned = false;
    withAttachmentRead = false;
    withBinaryPreview = false;
    previewResponse = _PreviewResponse.verified;
    previewPaused = Completer<void>();
    resumePreview = Completer<void>();
    receivedStatus = null;
    reattached = Completer<void>();
    replayStarted = Completer<void>();
    finishReplay = Completer<void>();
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
                  if (withAttachment) 'supports_attachments': true,
                  if (withTurnReplay) 'supports_turn_replay': true,
                  if (withAttachmentRead) 'supports_attachment_read': true,
                },
                if (withSecondShare)
                  {
                    'session_id': secondShare,
                    'title': '另一条聊天',
                    'harness': 'codex',
                    'model': 'fixture-model',
                    'receipt': receipt,
                    'after': 3,
                    'expires_in': 600,
                    'supports_attachments': true,
                  },
              ],
            }),
          );
        case '/project/v1/sessions/$share/gui-history':
        case '/project/v1/sessions/$secondShare/gui-history':
          final body =
              jsonDecode(await utf8.decoder.bind(request).join()) as Map;
          expect(body['receipt'], receipt);
          if (recentDenied) {
            response.statusCode = HttpStatus.notFound;
            response.write('{"ok":false,"code":"gui_share_unavailable"}');
            break;
          }
          if (rejectHistory) {
            response.statusCode = HttpStatus.serviceUnavailable;
            response.write('{"ok":false,"code":"continuations_unavailable"}');
            break;
          }
          final after = body['after'] as int;
          cursors.add(after);
          final head = withProgress ? 8 : 3;
          if (historyPruned) {
            response.write(
              jsonEncode({
                'ok': true,
                'session_id': share,
                'harness': 'codex',
                'after': head + 2,
                'retained_after': head + 1,
                'next_after': head + 1,
                'has_more': false,
                'continuations': [],
              }),
            );
            break;
          }
          final resumed =
              submissions.isNotEmpty &&
              (reconnect || receivedStatus != null || originalUploadWins);
          final rows = <Map<String, dynamic>>[
            if (after == 0)
              {
                ...turn(1, '1' * 32, '整理会议', '周一开会。'),
                if (withAttachmentRead)
                  'attachment': previewFor('1' * 32).attachment
                else if (withHistoryAttachments)
                  'attachment': historyAttachment(
                    '下周会议地点示意图.png',
                    'image',
                    4096,
                  ),
              },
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
                {
                  ...turn(head, '$head' * 32, '还有什么？', '周三有例会。'),
                  if (withAttachmentRead)
                    'attachment': previewFor('$head' * 32).attachment
                  else if (withHistoryAttachments)
                    'attachment': historyAttachment(
                      '下周会议行动项和待确认事项的长文件名.txt',
                      'file',
                      2048,
                    ),
                },
            if (after > 0 &&
                after <= head &&
                (resumed || (after == head && completed)))
              receivedTurn(head + 1),
          ];
          response.write(
            jsonEncode({
              'ok': true,
              'session_id': request.uri.pathSegments[3],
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
                  {'role': 'user', 'text': '**电脑上的原提问**'},
                  {'role': 'assistant', 'text': '## 电脑上的原答复'},
                ],
            }),
          );
        case '/project/v1/sessions/$share/gui-continuations':
          final int? inputBytes = int.tryParse(
            request.headers.value('x-ox-input-bytes') ?? '',
          );
          final String encoded;
          if (inputBytes == null) {
            encoded = await utf8.decoder.bind(request).join();
          } else {
            final received = await request.fold(
              BytesBuilder(copy: false),
              (buffer, chunk) => buffer..add(chunk),
            );
            final payload = received.takeBytes();
            encoded = utf8.decode(payload.sublist(0, inputBytes));
            uploads.add((
              mime: request.headers.contentType?.mimeType ?? '',
              bytes: payload.sublist(inputBytes),
            ));
          }
          final body = jsonDecode(encoded) as Map<String, dynamic>;
          submissions.add(body);
          if (originalUploadWins && submissions.length > 1) {
            response.statusCode = HttpStatus.conflict;
            response.write('{"ok":false,"code":"continuation_changed"}');
            break;
          }
          startEvents(response, body['turn_id'] as String);
          var seq = 0;
          void event(String type, [Map<String, Object> fields = const {}]) {
            emit(response, ++seq, type, fields);
          }
          if (withProgress && submissions.length == 1) {
            event('thinking', {'text': '先核对会议记录。'});
            event('tool_call', {'name': 'calendar', 'arguments': '内部工具参数'});
            event('tool_call', {'name': 'calendar'});
            event('tool_result', {'name': 'calendar', 'is_error': false});
            event('permission', {'message': '内部审批细节'});
          }
          if (withTurnReplay) event('tool_call', {'name': 'calendar'});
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
        case '/project/v1/sessions/$share/gui-replay':
          final body = jsonDecode(
            await utf8.decoder.bind(request).join(),
          ) as Map<String, dynamic>;
          replays.add(body);
          startEvents(response, body['turn_id'] as String);
          emit(response, 1, 'tool_call', {'name': 'calendar'});
          emit(response, 2, 'text', {'text': '正在整理日程'});
          emit(response, 3, 'tool_result', {
            'name': 'calendar',
            'is_error': false,
          });
          emit(response, 4, 'text', {'text': '，已核对。'});
          await response.flush();
          replayStarted.complete();
          await finishReplay.future;
          completed = true;
          emit(response, 5, 'done', {'text': answer});
        case '/project/v1/sessions/$share/gui-attachment':
          final body = jsonDecode(
            await utf8.decoder.bind(request).join(),
          ) as Map<String, dynamic>;
          previews.add(body);
          if (previewResponse == _PreviewResponse.revoked) {
            response.statusCode = HttpStatus.notFound;
            response.write('{"ok":false,"code":"gui_share_unavailable"}');
            break;
          }
          final preview = previewFor(body['turn_id'] as String);
          response.headers
            ..contentType = ContentType.binary
            ..contentLength = preview.data.length
            ..set('x-ox-sha256', preview.attachment['sha256']!);
          if (previewResponse == _PreviewResponse.paused) {
            response.bufferOutput = false;
            response.add(preview.data.take(1).toList());
            await response.flush();
            previewPaused.complete();
            await resumePreview.future;
            try {
              response.add(preview.data.skip(1).toList());
              await response.close();
            } on IOException {
              // 关闭预览后连接可能已经断开。
            }
            return;
          }
          response.add(
            previewResponse == _PreviewResponse.badDigest
                ? List.filled(preview.data.length, 0)
                : preview.data,
          );
        default:
          response.statusCode = 404;
      }
      await response.close();
    });
  });

  tearDown(() async {
    if (!releaseIncrement.isCompleted) releaseIncrement.complete();
    if (!releaseStream.isCompleted) releaseStream.complete();
    if (!finishReplay.isCompleted) finishReplay.complete();
    if (!resumePreview.isCompleted) resumePreview.complete();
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

  Future<void> selectShare(WidgetTester tester, {String target = share}) async {
    final tile = tester.widget<OxRemoteHarnessAgentTile>(
      find.byType(OxRemoteHarnessAgentTile),
    );
    await tester.runAsync(tile.onTap as Future<void> Function());
    await tester.pumpAndSettle();
    final row = tester.widget<OxListTile>(find.byKey(ValueKey(target)));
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
  Finder replyText(String text) => find.textContaining(text, findRichText: true);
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

  void mockFilePicker(
    WidgetTester tester,
    Future<List<String>> Function() paths,
  ) {
    const channel = MethodChannel('orionekox/file_picker');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) {
      expect(call.method, 'pickFiles');
      expect(call.arguments, {'allowMultiple': false});
      return paths();
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
  }

  Iterable<File> privateCopies(String path) {
    final folder = Directory('$path.handoff/attachments');
    return folder.existsSync() ? folder.listSync().whereType<File>() : [];
  }

  File? previewCopy(Directory root) {
    final staging = Directory('${root.path}/ox-harness-upload-staging');
    if (!staging.existsSync()) return null;
    return staging
        .listSync()
        .whereType<Directory>()
        .where(
          (folder) =>
              File(folder.path).uri.pathSegments.last
                  .startsWith('ox-gui-view-'),
        )
        .map((folder) => File('${folder.path}/content'))
        .singleOrNull;
  }

  Future<void> waitFor(WidgetTester tester, bool Function() ready) async {
    for (var attempt = 0; !ready() && attempt < 80; attempt++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 24));
    }
    expect(ready(), isTrue);
  }

  Future<void> waitForRetry(WidgetTester tester) => waitFor(
    tester,
    () => button('重试发送').evaluate().isNotEmpty &&
        tester.widget<OxButton>(button('重试发送')).onPressed != null,
  );

  Future<void> tapPreview(WidgetTester tester, String name) async {
    final label = '预览附件 $name';
    final chip = find.byWidgetPredicate(
      (widget) => widget is Semantics && widget.properties.label == label,
    );
    expect(chip, findsOneWidget);
    await tester.ensureVisible(chip);
    await tester.pump();
    expect(tester.getSemantics(chip).label, contains(label));
    await tester.tap(chip);
    await tester.pump();
  }

  testWidgets('附件校验完成后连接已切换时清理临时副本', (tester) async {
    withAttachmentRead = true;
    final folder = Directory.systemTemp.createTempSync('ox-stale-preview-');
    addTearDown(() => folder.deleteSync(recursive: true));
    await show(tester, OxHarnessService.withRoot(folder));
    await tester.runAsync(() async {
      final transport = OxHarnessTransport();
      final staging = Directory('${folder.path}/preview');
      final config = OxHarnessConnectionConfig(
        harness: 'codex',
        endpoint: 'http://127.0.0.1:${host.port}/project',
        token: token,
      );
      final call = OxHarnessCall();
      final shared = (await transport.listGuiShares(config, call: call)).single;
      final history = await transport.readGuiHistory(
        config,
        shared,
        after: 0,
        call: call,
      );
      const changed = OxGuiConnectionInterrupted('连接已切换');
      await expectLater(
        transport.openGuiAttachment(
          config,
          shared,
          turn: history.turns.single,
          call: call,
          staging: staging,
          onReady: () => throw changed,
        ),
        throwsA(same(changed)),
      );
      expect(previews, hasLength(1));
      expect(await staging.list().toList(), isEmpty);
    });
  });

  testWidgets('点按后取回真实正文和图片，关闭与到期都释放预览内容', (tester) async {
    withAttachmentRead = true;
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 650);
    addTearDown(tester.view.reset);
    final dispatcher = tester.binding.platformDispatcher;
    dispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(dispatcher.clearTextScaleFactorTestValue);
    final folder = Directory.systemTemp.createTempSync(
      'ox-read-mobile-preview-',
    );
    addTearDown(() => folder.deleteSync(recursive: true));
    await show(tester, OxHarnessService.withRoot(folder));
    final tile = tester.widget<OxRemoteHarnessAgentTile>(
      find.byType(OxRemoteHarnessAgentTile),
    );
    await tester.runAsync(tile.onTap as Future<void> Function());
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey(share)));
    await waitFor(tester, () => find.text(textName).evaluate().isNotEmpty);
    expect(previews, isEmpty);
    expect(previewCopy(folder), isNull);

    previewResponse = _PreviewResponse.badDigest;
    await tapPreview(tester, textName);
    await waitFor(tester, () => button('重新读取').evaluate().isNotEmpty);
    expect(find.text('收到的附件与原文件校验不一致。'), findsOneWidget);
    expect(previewCopy(folder), isNull);
    previewResponse = _PreviewResponse.verified;
    await tester.tap(button('重新读取'));
    await waitFor(
      tester,
      () => find.byType(OxExcerptReader).evaluate().isNotEmpty,
    );
    final preview = find.byType(OxRemoteGuiAttachmentPreview);
    final reader = find.byType(OxExcerptReader);
    expect(find.text(utf8.decode(textBytes)), findsOneWidget);
    expect(
      previews,
      List.filled(2, {
        'receipt': receipt,
        'turn_id': '3' * 32,
        'attachment_id': 'c' * 64,
      }),
    );
    final content = previewCopy(folder)!;
    expect(content.readAsBytesSync(), textBytes);
    final scroll = find
        .descendant(of: reader, matching: find.byType(Scrollable))
        .first;
    await tester.drag(scroll, const Offset(0, -260));
    await tester.pumpAndSettle();
    expect(
      tester.state<ScrollableState>(scroll).position.pixels,
      greaterThan(0),
    );
    expect(tester.takeException(), isNull);

    final history = find.byKey(ValueKey('1' * 32));
    await tester.binding.handlePopRoute();
    await waitFor(
      tester,
      () => previewCopy(folder) == null && preview.evaluate().isEmpty,
    );
    expect(history, findsOneWidget);

    await tapPreview(tester, imageName);
    final decoded = find.descendant(
      of: preview,
      matching: find.byWidgetPredicate(
        (widget) =>
            widget is RawImage &&
            widget.image?.width == 1 &&
            widget.image?.height == 1,
      ),
    );
    await waitFor(tester, () => decoded.evaluate().isNotEmpty);
    expect(previewCopy(folder)!.readAsBytesSync(), imageBytes);
    expect(previews.last, {
      'receipt': receipt,
      'turn_id': '1' * 32,
      'attachment_id': 'a' * 64,
    });
    await tester.pump(const Duration(minutes: 11));
    await waitFor(
      tester,
      () => previewCopy(folder) == null && preview.evaluate().isEmpty,
    );
    final latest = button('回到最新');
    if (latest.evaluate().isNotEmpty) {
      await tester.tap(latest);
      await tester.pumpAndSettle();
    }
    expect(find.text('这条共享对话已到期，请回到列表。'), findsOneWidget);
    expect(find.bySemanticsLabel('预览附件 $imageName'), findsNothing);
    expect(submissions, isEmpty);
  });

  testWidgets('取消和改绑终止附件读取，分享撤回移除预览操作', (tester) async {
    withAttachmentRead = true;
    previewResponse = _PreviewResponse.paused;
    final folder = Directory.systemTemp.createTempSync('ox-read-mobile-lease-');
    addTearDown(() => folder.deleteSync(recursive: true));
    await show(tester, OxHarnessService.withRoot(folder));
    await selectShare(tester);
    final preview = find.byType(OxRemoteGuiAttachmentPreview);

    await tapPreview(tester, imageName);
    await waitFor(
      tester,
      () => previewPaused.isCompleted && previewCopy(folder) != null,
    );
    await tester.binding.handlePopRoute();
    await waitFor(
      tester,
      () => previewCopy(folder) == null && preview.evaluate().isEmpty,
    );
    resumePreview.complete();
    expect(previews, hasLength(1));

    previewPaused = Completer<void>();
    resumePreview = Completer<void>();
    await tapPreview(tester, textName);
    await waitFor(
      tester,
      () => previewPaused.isCompleted && previewCopy(folder) != null,
    );
    providers.upsertAgent(
      agent.copyWith(harnessToken: 'replacement-device-credential'),
    );
    await waitFor(
      tester,
      () => previewCopy(folder) == null && preview.evaluate().isEmpty,
    );
    resumePreview.complete();
    expect(find.text('电脑连接已更改，请重新选择远端 Agent。'), findsOneWidget);
    expect(previews, hasLength(2));

    providers.upsertAgent(agent);
    await tester.pumpAndSettle();
    await selectShare(tester);
    previewResponse = _PreviewResponse.revoked;
    await tapPreview(tester, imageName);
    await waitFor(
      tester,
      () =>
          preview.evaluate().isEmpty &&
          find.text('这条共享对话已结束，请回到列表。').evaluate().isNotEmpty,
    );
    expect(preview, findsNothing);
    expect(previewCopy(folder), isNull);
    expect(find.bySemanticsLabel('预览附件 $imageName'), findsNothing);
    expect(previews, hasLength(3));
  });

  testWidgets(
    '其他格式按平台提供保存，选择器返回前保留预览副本',
    (tester) async {
      withAttachmentRead = true;
      withBinaryPreview = true;
      final folder = Directory.systemTemp.createTempSync(
        'ox-read-mobile-save-',
      );
      addTearDown(() => folder.deleteSync(recursive: true));
      await show(tester, OxHarnessService.withRoot(folder));
      await selectShare(tester);
      await tapPreview(tester, binaryName);
      await waitFor(tester, () => find.text('此格式暂无预览。').evaluate().isNotEmpty);
      expect(
        find.text('${binaryBytes.length} 字节 · application/pdf'),
        findsOneWidget,
      );
      final content = previewCopy(folder)!;
      expect(content.readAsBytesSync(), binaryBytes);
      final save = button('保存副本');
      if (defaultTargetPlatform != TargetPlatform.linux) {
        expect(save, findsNothing);
        await tester.binding.handlePopRoute();
        await waitFor(tester, () => previewCopy(folder) == null);
        return;
      }
      OxSharedAttachmentDocuments.debugLinuxApplicationDirectory = folder;
      addTearDown(
        () => OxSharedAttachmentDocuments.debugLinuxApplicationDirectory = null,
      );
      const channel = MethodChannel('orionekox/file_picker');
      final messenger = tester.binding.defaultBinaryMessenger;
      var choice = Completer<String?>();
      var opened = 0;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'commitPreparedFile') {
          final args = call.arguments as Map;
          await File(args['stagedPath'] as String)
              .rename(args['path'] as String);
          return null;
        }
        expect(call.method, 'saveFile');
        expect(call.arguments, {'suggestedName': binaryName});
        opened++;
        return choice.future;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

      await tester.tap(save);
      await waitFor(tester, () => opened == 1);
      choice.complete();
      await waitFor(tester, () => save.evaluate().isNotEmpty);
      expect(content.readAsBytesSync(), binaryBytes);
      expect(find.text('副本已保存。'), findsNothing);
      choice = Completer<String?>();
      await tester.tap(save);
      await waitFor(tester, () => opened == 2);
      await tester.binding.handlePopRoute();
      await waitFor(
        tester,
        () => find.byType(OxRemoteGuiAttachmentPreview).evaluate().isEmpty,
      );
      expect(content.existsSync(), isTrue);
      final destination = File('${folder.path}/阅读副本.pdf');
      choice.complete(destination.path);
      await waitFor(
        tester,
        () => destination.existsSync() && previewCopy(folder) == null,
      );
      expect(destination.readAsBytesSync(), binaryBytes);
      expect(previews, hasLength(1));
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.linux,
      TargetPlatform.iOS,
    }),
  );

  Future<void> disconnectAttachmentSend(WidgetTester tester) async {
    await tester.enterText(composer(), input);
    await tester.pump();
    await tester.runAsync(send(tester, '添加附件'));
    await tester.pumpAndSettle();
    final submit = send(tester, '发送');
    await tester.runAsync(() async {
      final request = submit();
      try {
        await streamStarted.future.timeout(const Duration(seconds: 3));
      } finally {
        releaseStream.complete();
      }
      await request;
    });
    await waitForRetry(tester);
    expect(submissions, hasLength(1));
  }

  testWidgets('接续历史在用户消息里显示图片与文件大小，适配窄屏大字', (tester) async {
    withHistoryAttachments = true;
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 650);
    addTearDown(tester.view.reset);
    final dispatcher = tester.binding.platformDispatcher;
    dispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(dispatcher.clearTextScaleFactorTestValue);
    await show(tester, OxHarnessService());
    await selectShare(tester);
    final image = find.byKey(ValueKey('1' * 32));
    final file = find.byKey(ValueKey('3' * 32));
    Finder inRow(Finder row, Finder content) =>
        find.descendant(of: row, matching: content);
    expect(inRow(image, find.text('下周会议地点示意图.png')), findsOneWidget);
    expect(inRow(image, find.text('4.0 KB')), findsOneWidget);
    expect(inRow(image, find.byIcon(Icons.image_outlined)), findsOneWidget);
    expect(inRow(file, find.text('下周会议行动项和待确认事项的长文件名.txt')), findsOneWidget);
    expect(inRow(file, find.text('2.0 KB')), findsOneWidget);
    expect(
      inRow(file, find.byIcon(Icons.description_outlined)),
      findsOneWidget,
    );
    expect(inRow(file, find.byType(OxIconButton)), findsNothing);
    expect(find.bySemanticsLabel('预览附件 $imageName'), findsNothing);
    expect(previews, isEmpty);
    expect(iconButton('添加附件'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('附件丢失时只读接回已收到的流，保留进度且不重复发送', (tester) async {
    withAttachment = true;
    withTurnReplay = true;
    withHistoryAttachments = true;
    final folder = Directory.systemTemp.createTempSync(
      'ox-remote-file-replay-',
    );
    addTearDown(() => folder.deleteSync(recursive: true));
    final path = '${folder.path}/state.json';
    final picked = File('${folder.path}/议程.txt')..writeAsStringSync('内容');
    mockFilePicker(tester, () async => [picked.path]);
    await show(tester, OxHarnessService.withRoot(folder), statePath: path);
    await selectShare(tester);
    await disconnectAttachmentSend(tester);
    expect(replyText('正在整理日程'), findsOneWidget);
    expect(find.text('工具动态 · 1'), findsOneWidget);
    final pending = submissions.single['turn_id'] as String;
    final draftFile = Directory('$path.handoff')
        .listSync()
        .whereType<File>()
        .single;
    privateCopies(path).single.deleteSync();
    reconnect = true;
    final refresh = send(tester, '刷新历史');
    await tester.runAsync(() async {
      await refresh();
      await replayStarted.future.timeout(const Duration(seconds: 3));
    });
    for (
      var attempt = 0;
      replyText('正在整理日程，已核对。').evaluate().isEmpty && attempt < 30;
      attempt++
    ) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
    expect(replays, [
      {'receipt': receipt, 'turn_id': pending},
    ]);
    expect(submissions, hasLength(1));
    expect(uploads, hasLength(1));
    expect(replyText('正在整理日程，已核对。'), findsOneWidget);
    expect(find.text('工具动态 · 1'), findsOneWidget);
    expect(find.text('议程.txt'), findsOneWidget);
    expect(find.text(input), findsOneWidget);
    expect(composer(), findsNothing);
    expect(jsonDecode(draftFile.readAsStringSync())['turn'], pending);

    await tester.runAsync(() async => finishReplay.complete());
    await waitFor(tester, () =>
        !draftFile.existsSync() && composer().evaluate().isNotEmpty);
    expect(find.text(answer), findsOneWidget);
    final historicalTurn = find.byKey(ValueKey(pending));
    expect(
      find.descendant(of: historicalTurn, matching: find.text('议程.txt')),
      findsOneWidget,
    );
    expect(draftFile.existsSync(), isFalse);
    expect(tester.widget<EditableText>(composer()).controller.text, isEmpty);
  });

  testWidgets('副本损坏时先查收件，迟到的原轮仍受同一个 after 保护', (tester) async {
    withAttachment = true;
    withHistoryAttachments = true;
    final folder = Directory.systemTemp.createTempSync('ox-remote-file-race-');
    addTearDown(() => folder.deleteSync(recursive: true));
    final path = '${folder.path}/state.json';
    final original = File('${folder.path}/原议程.txt')..writeAsStringSync('123');
    final replacement = File('${folder.path}/替换议程.txt')
      ..writeAsStringSync('789');
    var picked = original;
    mockFilePicker(tester, () async => [picked.path]);
    OxHarnessService service() => OxHarnessService.withRoot(folder);
    await show(tester, service(), statePath: path);
    await selectShare(tester);
    await disconnectAttachmentSend(tester);
    final first = submissions.single;
    final draft = Directory('$path.handoff')
        .listSync()
        .whereType<File>()
        .single;
    privateCopies(path).single.writeAsStringSync('456');

    rejectHistory = true;
    await tester.runAsync(send(tester, '重试发送'));
    await tester.pumpAndSettle();
    expect(composer(), findsNothing);
    expect(button('重试发送'), findsNothing);
    expect(submissions, [first]);
    expect(jsonDecode(draft.readAsStringSync())['turn'], first['turn_id']);

    rejectHistory = false;
    await tester.runAsync(send(tester, '刷新历史'));
    await tester.pumpAndSettle();
    expect(find.text('电脑尚未收到这条消息。正文已保留，可以重新选择附件。'), findsOneWidget);
    expect(tester.widget<EditableText>(composer()).controller.text, input);
    expect(privateCopies(path), isEmpty);
    final unfrozen = jsonDecode(draft.readAsStringSync()) as Map;
    expect(unfrozen['text'], input);
    expect(unfrozen.containsKey('turn'), isFalse);
    expect(unfrozen.containsKey('attachment'), isFalse);
    await closeApp(tester);
    await show(tester, service(), statePath: path);
    await selectShare(tester);
    expect(tester.widget<EditableText>(composer()).controller.text, input);

    picked = replacement;
    await tester.runAsync(send(tester, '添加附件'));
    await tester.pumpAndSettle();
    originalUploadWins = true;
    completed = true;
    await tester.runAsync(send(tester, '发送'));
    await tester.pumpAndSettle();
    expect(submissions, hasLength(2));
    expect(submissions.last['after'], first['after']);
    expect(submissions.last['turn_id'], isNot(first['turn_id']));
    expect(find.text('主机已有更新，请刷新对话后再发送。'), findsOneWidget);
    await tester.runAsync(send(tester, '刷新历史'));
    await tester.pumpAndSettle();
    expect(find.text(answer), findsOneWidget);
    expect(find.text('原议程.txt'), findsOneWidget);
    expect(find.text('替换议程.txt'), findsOneWidget);
    expect(tester.widget<EditableText>(composer()).controller.text, input);
    expect(submissions, hasLength(2));
    expect(replays, isEmpty);
  });

  testWidgets('旧主机仍在处理时保留原轮，确认失败后恢复正文草稿', (tester) async {
    withAttachment = true;
    final folder = Directory.systemTemp.createTempSync(
      'ox-remote-file-fallback-',
    );
    addTearDown(() => folder.deleteSync(recursive: true));
    final path = '${folder.path}/state.json';
    final picked = File('${folder.path}/议程.txt')..writeAsStringSync('内容');
    mockFilePicker(tester, () async => [picked.path]);
    OxHarnessService service() => OxHarnessService.withRoot(folder);
    await show(tester, service(), statePath: path);
    await selectShare(tester);
    await disconnectAttachmentSend(tester);
    final pending = submissions.single['turn_id'] as String;
    final draft = Directory('$path.handoff')
        .listSync()
        .whereType<File>()
        .single;
    privateCopies(path).single.deleteSync();
    await closeApp(tester);

    receivedStatus = 'running';
    await show(tester, service(), statePath: path);
    await selectShare(tester);
    expect(find.text('电脑已收到这条消息。请刷新查看回复。'), findsOneWidget);
    expect(find.text('电脑正在处理。'), findsOneWidget);
    expect(composer(), findsNothing);
    expect(button('重试发送'), findsNothing);
    expect(jsonDecode(draft.readAsStringSync())['turn'], pending);

    receivedStatus = 'failed';
    await tester.runAsync(send(tester, '刷新历史'));
    await tester.pumpAndSettle();
    expect(find.text('这轮未完成。'), findsOneWidget);
    expect(find.text('电脑上的本轮未完成。正文已保留，可以重新选择附件。'), findsOneWidget);
    expect(tester.widget<EditableText>(composer()).controller.text, input);
    expect(iconButton('添加附件'), findsOneWidget);
    expect(submissions, hasLength(1));
    expect(replays, isEmpty);
  });

  testWidgets('历史游标已越过被裁剪的目标轮次时保留原提交', (tester) async {
    withAttachment = true;
    final folder = Directory.systemTemp.createTempSync(
      'ox-remote-file-pruned-',
    );
    addTearDown(() => folder.deleteSync(recursive: true));
    final path = '${folder.path}/state.json';
    final picked = File('${folder.path}/议程.txt')..writeAsStringSync('内容');
    mockFilePicker(tester, () async => [picked.path]);
    await show(tester, OxHarnessService.withRoot(folder), statePath: path);
    await selectShare(tester);
    await disconnectAttachmentSend(tester);
    privateCopies(path).single.deleteSync();
    historyPruned = true;
    await tester.runAsync(send(tester, '刷新历史'));
    await tester.pumpAndSettle();
    expect(find.text('现有历史无法确认电脑是否收到这条消息。'), findsOneWidget);
    expect(composer(), findsNothing);
    expect(button('重试发送'), findsNothing);
    expect(submissions, hasLength(1));
    final draft = Directory('$path.handoff')
        .listSync()
        .whereType<File>()
        .single;
    expect(
      jsonDecode(draft.readAsStringSync())['turn'],
      submissions.single['turn_id'],
    );
  });

  testWidgets('附件等到正文发送才走 HTTP，重启和失败重试用同一附件与轮次', (tester) async {
    withAttachment = true;
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 650);
    addTearDown(tester.view.reset);
    final folder = Directory.systemTemp.createTempSync('ox-remote-file-');
    addTearDown(() => folder.deleteSync(recursive: true));
    final path = '${folder.path}/state.json';
    final image = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMB/'
      'ax7LKsAAAAASUVORK5CYII=',
    );
    final picked = File('${folder.path}/参考图.png')..writeAsBytesSync(image);
    mockFilePicker(tester, () async => [picked.path]);
    OxHarnessService service() => OxHarnessService.withRoot(folder);

    await show(tester, service(), statePath: path);
    await selectShare(tester);
    await tester.runAsync(send(tester, '添加附件'));
    await tester.pumpAndSettle();
    expect(find.text('参考图.png'), findsOneWidget);
    expect(tester.widget<OxIconButton>(iconButton('发送')).onPressed, isNull);
    expect(submissions, isEmpty);
    expect(uploads, isEmpty);
    final draftFile = Directory('$path.handoff')
        .listSync()
        .whereType<File>()
        .single;
    final saved = jsonDecode(draftFile.readAsStringSync()) as Map;
    final metadata = saved['attachment'] as Map;
    expect(saved['text'], isEmpty);
    expect(saved.containsKey('turn'), isFalse);
    expect(metadata.keys, unorderedEquals(['file', 'name', 'bytes', 'sha256']));
    expect(metadata['name'], '参考图.png');
    expect(metadata['bytes'], image.length);
    expect(metadata['sha256'], sha256.convert(image).toString());
    expect(draftFile.readAsStringSync(), isNot(contains(picked.path)));
    expect(draftFile.readAsStringSync(), isNot(contains(token)));
    expect(draftFile.readAsStringSync(), isNot(contains(receipt)));
    expect(privateCopies(path).single.readAsBytesSync(), image);
    await tester.enterText(composer(), input);
    await closeApp(tester);
    picked.deleteSync();

    await show(tester, service(), statePath: path);
    await selectShare(tester);
    expect(find.text('参考图.png'), findsOneWidget);
    expect(tester.widget<EditableText>(composer()).controller.text, input);
    expect(submissions, isEmpty);
    final submit = send(tester, '发送');
    late Future<void> first;
    await tester.runAsync(() async {
      first = submit();
      await streamStarted.future.timeout(const Duration(seconds: 3));
    });
    await tester.pumpAndSettle();
    expect(uploads, hasLength(1));
    expect(uploads.single.mime, 'application/octet-stream');
    expect(uploads.single.bytes, image);
    final firstInput = submissions.single;
    expect(firstInput['receipt'], receipt);
    expect(firstInput['text'], input);
    expect(firstInput['after'], 3);
    expect(firstInput['attachment'], containsPair('kind', 'image'));
    expect(firstInput['attachment'], containsPair('mime', 'image/png'));
    expect(
      firstInput['attachment'],
      containsPair('sha256', metadata['sha256']),
    );
    expect(
      firstInput['attachment'],
      containsPair(
        'source',
        OxHarnessAttachment.sourceOf(share, firstInput['turn_id'] as String),
      ),
    );
    expect(
      jsonDecode(draftFile.readAsStringSync())['turn'],
      firstInput['turn_id'],
    );
    expect(iconButton('移除附件 参考图.png'), findsNothing);
    expect(iconButton('更换附件'), findsNothing);
    await tester.runAsync(() async {
      releaseStream.complete();
      await first;
    });
    await waitForRetry(tester);
    expect(privateCopies(path), hasLength(1));
    await closeApp(tester);

    await show(tester, service(), statePath: path);
    await selectShare(tester);
    expect(find.text('参考图.png'), findsOneWidget);
    await tester.runAsync(send(tester, '重试发送'));
    await tester.pumpAndSettle();
    expect(submissions, [firstInput, firstInput]);
    expect(uploads.map((upload) => upload.bytes), [image, image]);
    expect(find.text(answer), findsOneWidget);
    expect(find.text('参考图.png'), findsNothing);
    expect(privateCopies(path), isEmpty);
    expect(draftFile.existsSync(), isFalse);
    expect(chat.currentDraft, '本机的日程草稿');
    expect(tester.takeException(), isNull);
  });

  testWidgets('停止等待附件回执后保留原消息，迟到的进度与正文不会显示', (tester) async {
    withAttachment = true;
    final folder = Directory.systemTemp.createTempSync('handoff-transfer-');
    addTearDown(() => folder.deleteSync(recursive: true));
    final picked = File('${folder.path}/记录.txt')..writeAsStringSync('会议记录');
    final path = '${folder.path}/state.json';
    mockFilePicker(tester, () async => [picked.path]);
    final service = _LateReplyService();
    await show(tester, service, statePath: path);
    await selectShare(tester);
    await tester.runAsync(send(tester, '添加附件'));
    await tester.pumpAndSettle();
    expect(find.text('记录.txt'), findsOneWidget);
    await tester.enterText(composer(), input);
    await tester.pump();

    final submit = send(tester, '发送');
    late Future<void> active;
    final started = await tester.runAsync(() async {
      active = submit();
      return Future.any([
        service.started.future.then((_) => true),
        active.then((_) => false),
      ]).timeout(const Duration(seconds: 5));
    });
    await tester.pump();
    expect(started, isTrue, reason: '应发起带附件的接续请求');
    final bytes = picked.lengthSync();
    void progress(OxHarnessAttachmentStage stage, int sent) {
      service.call.onAttachmentProgress?.call((
        name: '记录.txt', index: 1, count: 1, sentBytes: sent,
        totalBytes: bytes, stage: stage,
      ));
    }
    progress(OxHarnessAttachmentStage.sending, bytes ~/ 2);
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('正在传输附件'), findsOneWidget);
    progress(OxHarnessAttachmentStage.awaitingReceipt, bytes);
    await tester.pump();
    expect(find.text('等待主机确认附件'), findsOneWidget);
    final stop = button('停止等待');
    await tester.ensureVisible(stop);
    await tester.tap(stop);
    await tester.pumpAndSettle();
    expect(service.call.isCancelled, isTrue);
    expect(service.call.shouldStopRemote, isFalse);

    await tester.runAsync(() async {
      progress(OxHarnessAttachmentStage.ready, bytes);
      service.onText('迟到回执');
      service.reply.complete('迟到回执');
      await active;
    });
    await tester.pumpAndSettle();
    expect(find.text('附件已确认，等待回复'), findsNothing);
    expect(find.text('迟到回执'), findsNothing);
    expect(find.text(input), findsOneWidget);
    expect(button('重试发送'), findsOneWidget);
    expect(privateCopies(path).single.readAsStringSync(), '会议记录');
  });

  testWidgets('文件与分享绑定，校验失败保留正文，移除或失去分享授权后清理副本', (tester) async {
    withAttachment = true;
    withSecondShare = true;
    final folder = Directory.systemTemp.createTempSync(
      'ox-remote-file-errors-',
    );
    addTearDown(() => folder.deleteSync(recursive: true));
    final path = '${folder.path}/state.json';
    final picked = File('${folder.path}/备忘.txt')..writeAsStringSync('123');
    mockFilePicker(tester, () async => [picked.path]);
    await show(tester, OxHarnessService.withRoot(folder), statePath: path);
    await selectShare(tester);
    await tester.enterText(composer(), input);
    await tester.pump();
    await tester.runAsync(send(tester, '添加附件'));
    await tester.pumpAndSettle();
    expect(find.text('备忘.txt'), findsOneWidget);
    await tester.tap(iconButton('更换聊天'));
    await tester.pumpAndSettle();
    await selectShare(tester, target: secondShare);
    expect(find.text('备忘.txt'), findsNothing);
    expect(tester.widget<EditableText>(composer()).controller.text, isEmpty);
    await tester.tap(iconButton('更换聊天'));
    await tester.pumpAndSettle();
    await selectShare(tester);
    expect(find.text('备忘.txt'), findsOneWidget);
    expect(tester.widget<EditableText>(composer()).controller.text, input);

    privateCopies(path).single.writeAsStringSync('456');
    await tester.runAsync(send(tester, '发送'));
    await tester.pumpAndSettle();
    expect(find.text('本机附件已不可用，请移除后重新选择。'), findsOneWidget);
    expect(submissions, isEmpty);
    expect(uploads, isEmpty);
    expect(tester.widget<EditableText>(composer()).controller.text, input);
    await tester.tap(iconButton('移除附件 备忘.txt'));
    await tester.pumpAndSettle();
    expect(find.text('备忘.txt'), findsNothing);
    expect(privateCopies(path), isEmpty);
    expect(picked.readAsStringSync(), '123');
    await tester.runAsync(send(tester, '添加附件'));
    await tester.pumpAndSettle();
    expect(privateCopies(path), hasLength(1));
    recentDenied = true;
    await tester.runAsync(send(tester, '刷新历史'));
    await tester.pumpAndSettle();
    expect(find.text('这条共享对话已结束，请回到列表。'), findsOneWidget);
    expect(find.text('备忘.txt'), findsNothing);
    expect(privateCopies(path), isEmpty);
    expect(tester.widget<EditableText>(composer()).controller.text, input);
    final saved = Directory('$path.handoff')
        .listSync()
        .whereType<File>()
        .single;
    final draft = jsonDecode(saved.readAsStringSync()) as Map;
    expect(draft['text'], input);
    expect(draft.containsKey('attachment'), isFalse);
  });

  testWidgets('重新创建应用时恢复同一分享的草稿和已接收轮次', (tester) async {
    reconnect = true;
    final folder = Directory.systemTemp.createTempSync('ox-remote-draft-');
    addTearDown(() => folder.deleteSync(recursive: true));
    final path = '${folder.path}/state.json';
    await show(tester, OxHarnessService(), statePath: path);
    await selectShare(tester);
    expect(iconButton('添加附件'), findsNothing);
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
    expect(find.text('**电脑上的原提问**'), findsNothing);
    await tester.ensureVisible(recent);
    await tester.tap(recent);
    await tester.pumpAndSettle();
    expect(find.text('**电脑上的原提问**'), findsOneWidget);
    expect(find.text('电脑上的原答复'), findsOneWidget);
    expect(find.text('## 电脑上的原答复'), findsNothing);
    await tester.tap(recent);
    await tester.pumpAndSettle();
    await tester.enterText(composer(), input);
    await tester.pump();
    expect(tester.widget<OxIconButton>(iconButton('发送')).onPressed, isNull);
    expect(find.text('电脑正在处理。'), findsOneWidget);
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
    expect(replyText('正在整理日程'), findsOneWidget);
    expect(iconButton('发送'), findsNothing);
    expect(composer(), findsNothing);
    expect(find.text('公开思考'), findsNothing);
    expect(submissions, hasLength(1));

    await tester.runAsync(() async {
      releaseStream.complete();
      await first;
    });
    await waitForRetry(tester);
    expect(find.text(input), findsOneWidget);
    await tester.runAsync(send(tester, '重试发送'));
    await tester.pumpAndSettle();
    expect(submissions, hasLength(2));
    expect(submissions.last, submissions.first);
    expect(submissions.first['after'], 3);
    expect(submissions.first['text'], input);
    expect(submissions.first['turn_id'], matches(r'^[0-9a-f]{32}$'));
    expect(cursors, [0, 1, 1, 3, 3]);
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
    final renderedReply = find.byWidgetPredicate(
      (widget) =>
          widget is OxEditorialMarkdown &&
          widget.text.contains('随后核对这周的安排'),
    );
    expect(renderedReply, findsOneWidget);
    expect(
      find.ancestor(of: renderedReply, matching: find.byType(SelectionArea)),
      findsOneWidget,
    );
    expect(find.text('内部工具输出'), findsNothing);
    await tester.runAsync(() async {
      releaseStream.complete();
      await first;
    });
    await waitForRetry(tester);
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
      const OxHarnessEvent({
        'type': 'thinking',
        'session_id': share,
        'event_seq': 1,
        'text': '此连接的思考过程',
      }),
    );
    await tester.pump();
    expect(find.text('公开思考'), findsOneWidget);
    providers.upsertAgent(agent.copyWith(harnessToken: 'new-test-credential'));
    await tester.pumpAndSettle();
    expect(service.call.isCancelled, isTrue);
    expect(service.call.shouldStopRemote, isFalse);
    service.onText('过期回调');
    service.onProgress!(
      const OxHarnessEvent({
        'type': 'tool_call',
        'session_id': share,
        'event_seq': 2,
        'name': '过期工具',
      }),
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
