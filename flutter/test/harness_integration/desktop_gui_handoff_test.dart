import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/harness/harness.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/widgets/ox_switch.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';
import 'package:orionekox/main.dart';

import '../data_migration/synthetic_keyed_vault.dart';

class _HttpBinding extends AutomatedTestWidgetsFlutterBinding {
  @override
  bool get overrideHttpClient => false;
}

class _RepairDisk extends OxPersistenceService {
  _RepairDisk({required super.filePath})
    : super(vaultClient: SyntheticKeyedVault());

  bool failRepair = false;
  int repairWrites = 0;

  @override
  void saveCompactedChatSync(Map<String, dynamic> chat) {
    if (failRepair) throw const FileSystemException('测试写盘失败');
    super.saveCompactedChatSync(chat);
    repairWrites++;
  }
}

void main() {
  _HttpBinding();

  testWidgets('本机对话从聊天菜单共享并手动接收手机问答', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    const events = MethodChannel('orionekox/terminal_events');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(events, (_) async => null);
    addTearDown(() => messenger.setMockMethodCallHandler(events, null));
    final dir = Directory.systemTemp.createTempSync('ox-gui-handoff-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final disk = _RepairDisk(filePath: '${dir.path}/state.json');
    disk.saveSync({'onboardingCompleted': true});
    const bridge = 'oxs_0000000000000024';
    const native = 'project-chat';
    const token = 'fixture-local-host-access';
    const fileText = '这份合成笔记来自手机附件。';
    final fileDigest = OxHarnessDigest.sha256Hex(fileText);
    final fileBytes = utf8.encode(fileText).length;
    final workspace = Directory('${dir.path}/desktop-harness/workspace')
      ..createSync(recursive: true);
    var reportedProject = workspace.resolveSymbolicLinksSync();
    String relativeFile(String id) => '.ox-attachments/$bridge/$id/input.txt';
    final validId = 'a' * 64, changedId = 'b' * 64, linkId = 'c' * 64;
    final staged = File('${workspace.path}/${relativeFile(validId)}')
      ..createSync(recursive: true)
      ..writeAsStringSync(fileText);
    File('${workspace.path}/${relativeFile(changedId)}')
      ..createSync(recursive: true)
      ..writeAsStringSync(fileText.replaceFirst('手机', '电脑'));
    final outside = File('${dir.path}/outside.txt')
      ..writeAsStringSync(fileText);
    Link('${workspace.path}/${relativeFile(linkId)}')
        .createSync(outside.path, recursive: true);
    Map<String, Object> attachment(String id, String name) => {
      'id': id,
      'name': name,
      'bytes': fileBytes,
      'kind': 'file',
      'mime': 'text/plain',
      'sha256': fileDigest,
      'file': relativeFile(id),
    };
    final shareReceipt = List.filled(43, 'w').join();
    final shareId = 'oxg_${List.filled(32, 'a').join()}';
    const historyId = '1234567890abcdef1234567890abcdef';
    const historyPrompt = '手机问题';
    final historyDigest = OxHarnessDigest.sha256Hex('user\u0000$historyPrompt');
    const liveId = '2234567890abcdef1234567890abcdef';
    var projectShared = false, published = false, phoneSaved = false;
    var historyReceipt = false;
    var liveRunning = false, liveSaved = false;
    var opened = 0, revoked = 0;
    var publishedRecentCount = 0;
    var expectedRecent = <Map<String, String>>[];
    final cursors = <int>[];
    final requests = <String>[];
    final host = (await tester.runAsync(
      () => HttpServer.bind(InternetAddress.loopbackIPv4, 0),
    ))!;
    addTearDown(() => host.close(force: true));

    await tester.runAsync(() async {
      host.listen((request) async {
        expect(
          request.headers.value(HttpHeaders.authorizationHeader),
          'Bearer $token',
        );
        final path = request.uri.path;
        requests.add('${request.method} $path');
        final raw = await utf8.decoder.bind(request).join();
        final reply = request.response;
        reply.headers.contentType = ContentType.json;
        if (path == '/v1/sessions' || path == '/v1/sessions/$bridge') {
          if (path == '/v1/sessions') reply.statusCode = HttpStatus.created;
          reply.write(
            jsonEncode({
              'ok': true,
              'session': {
                'session_id': bridge,
                'native_session': native,
                'harness': 'pi',
                'cwd': reportedProject,
                'model': '',
                'agent': '',
              },
            }),
          );
        } else if (path.endsWith('/turns')) {
          reply.headers.contentType = ContentType(
            'application',
            'x-ndjson',
            charset: 'utf-8',
          );
          reply.writeln(
            jsonEncode({
              'type': 'done',
              'session_id': bridge,
              'native_session': native,
              'text': '桌面首轮回复',
            }),
          );
        } else if (path == '/v1/sessions/$bridge/turns/$liveId') {
          expect(request.method, 'GET');
          expect(request.uri.queryParameters['after'], '0');
          reply.headers
            ..contentType = ContentType('application', 'x-ndjson', charset: 'utf-8')
            ..set('x-ox-turn-id', liveId);
          final events = [
            {'type': 'text', 'text': '手机流式片段'},
            {'type': 'thinking', 'text': '核对项目'},
            {'type': 'tool_call', 'name': 'Read', 'arguments': 'fixture-private-args'},
            {'type': 'tool_result', 'name': 'Read', 'is_error': true, 'content': 'fixture-private-result'},
            {'type': 'done', 'text': '手机完整回复'},
          ];
          for (var i = 0; i < events.length; i++) {
            reply.writeln(jsonEncode({'session_id': bridge, 'event_seq': i + 1, ...events[i]}));
          }
        } else if (path == '/v1/sessions/$bridge/gui-share') {
          if (request.method == 'GET') {
            reply.write(jsonEncode({
              'ok': true,
              'share': projectShared && published
                  ? {
                      'title': '已核对的周报',
                      'expires_in': 80,
                      if (publishedRecentCount > 0)
                        'recent_message_count': publishedRecentCount,
                    }
                  : null,
            }));
          } else if (request.method == 'DELETE') {
            revoked++;
            published = false;
            reply.write('{"ok":true}');
          } else if (!projectShared) {
            reply.statusCode = HttpStatus.conflict;
            reply.write('{"ok":false,"code":"gui_sharing_inactive"}');
          } else {
            expect(request.method, 'POST');
            expect(jsonDecode(raw), {
              'title': '项目周报',
              if (expectedRecent.isNotEmpty) 'recent_messages': expectedRecent,
            });
            publishedRecentCount = expectedRecent.length;
            opened++;
            published = true;
            reply.write(
              jsonEncode({
                'ok': true,
                'session': {
                  'session_id': shareId,
                  'title': '已核对的周报',
                  'harness': 'pi',
                  'model': '',
                  'receipt': shareReceipt,
                  'after': 0,
                  'expires_in': 90,
                  if (publishedRecentCount > 0)
                    'recent_message_count': publishedRecentCount,
                },
              }),
            );
          }
        } else if (path == '/v1/sessions/$bridge/continuations') {
          final after = int.parse(request.uri.queryParameters['after']!);
          cursors.add(after);
          final at = DateTime.now().millisecondsSinceEpoch ~/ 1000 + 1;
          reply.write(
            jsonEncode({
              'ok': true,
              'session_id': bridge,
              'harness': 'pi',
              'retained_after': 0,
              'next_after': liveSaved ? 3 : (phoneSaved ? 1 : 0),
              'has_more': false,
              if (historyReceipt && after >= 1)
                'received_attachments': [
                  {
                    'seq': 1,
                    'turn_id': historyId,
                    'user_digest': historyDigest,
                    'attachment': attachment(validId, '校对笔记.txt'),
                  },
                ],
              'continuations': [
                if (phoneSaved && after == 0)
                  {
                    'seq': 1,
                    'turn_id': historyId,
                    'status': 'completed',
                    'created_at': at,
                    'finished_at': at,
                    'user_text': historyPrompt,
                    'assistant_text': '手机回复',
                    'system': 'fixture-host-system-text',
                  },
                if ((liveRunning || liveSaved) && after < 2)
                  {
                    'seq': 2,
                    'turn_id': liveId,
                    'status': liveRunning ? 'running' : 'completed',
                    'created_at': at,
                    'finished_at': liveRunning ? null : at,
                    'user_text': '第二条手机问题',
                    'assistant_text': liveRunning ? '' : '手机完整回复',
                    if (liveSaved) 'attachment': attachment(changedId, '已更改.txt'),
                  },
                if (liveSaved && after < 3)
                  {
                    'seq': 3,
                    'turn_id': '3234567890abcdef1234567890abcdef',
                    'status': 'completed',
                    'created_at': at,
                    'finished_at': at,
                    'user_text': '第三条手机问题',
                    'assistant_text': '第三条手机回复',
                    'attachment': attachment(linkId, '链接.txt'),
                  },
              ],
            }),
          );
        } else {
          reply.statusCode = HttpStatus.notFound;
        }
        await reply.close();
      });
    });

    final service = OxHarnessService.withRoot(
      dir,
      transport: OxHarnessTransport(
        resolveDesktop: (cwd) async {
          expect(cwd, isEmpty);
          return (endpoint: 'http://127.0.0.1:${host.port}', token: token);
        },
      ),
    );
    final app = OxAppProviders(persistence: disk, harnessService: service);
    addTearDown(app.dispose);
    final project = OxAgentSummary(
      id: 'desk',
      name: '项目 Agent',
      harness: 'pi',
      harnessEndpoint: oxDesktopHarnessEndpoint,
    );
    app.upsertAgent(project);
    await tester.pumpWidget(OxApp(persistence: disk, providers: app));
    await tester.pumpAndSettle();
    final chat = tester
        .widget<ChatWorkbenchPage>(find.byType(ChatWorkbenchPage))
        .runtime!;
    chat.createSession('项目周报', agentId: project.id);
    await tester.pumpAndSettle();
    expect(chat.localDesktopTarget, isNull);
    final owner = chat.activeSessionId;

    await tester.runAsync(() async {
      final done = Completer<void>();
      void check() {
        if (!done.isCompleted &&
            chat.activeOperationToken == null &&
            chat.messages.lastOrNull?.text == '桌面首轮回复') {
          done.complete();
        }
      }

      chat.addListener(check);
      try {
        expect(await chat.sendMessageWithActiveConfig('桌面问题'), isTrue);
        await done.future.timeout(const Duration(seconds: 5));
      } finally {
        chat.removeListener(check);
      }
    });
    await tester.pumpAndSettle();
    final target = chat.localDesktopTarget!;
    expect(target.owner, owner);
    expect(target.native, native);
    expect(target.endpoint, oxDesktopHarnessEndpoint);
    expect(chat.desktopTarget, isNull);
    chat.saveDraft('保留这份草稿');

    Future<void> openHandoff() async {
      await tester.tap(find.bySemanticsLabel('更多操作'));
      await tester.pumpAndSettle();
      expect(find.text('在电脑上继续'), findsNothing);
      final handoffAction = find.text('在手机上继续');
      await tester.ensureVisible(handoffAction);
      await tester.pumpAndSettle();
      expect(handoffAction.hitTestable(), findsOneWidget);
      await tester.runAsync(() => tester.tap(handoffAction));
      await tester.runAsync(() async {
        final wait = Stopwatch()..start();
        await tester.pump(const Duration(milliseconds: 420));
        while (wait.elapsed < const Duration(seconds: 5) &&
            find.text('正在更新共享').evaluate().isNotEmpty) {
          await Future<void>.delayed(const Duration(milliseconds: 15));
          await tester.pump();
        }
      });
      await tester.pumpAndSettle();
      expect(find.textContaining('ox-desktop://'), findsNothing);
    }

    Future<void> pressAndWait(String label, Finder done) async {
      final control = find.text(label);
      await tester.ensureVisible(control);
      await tester.runAsync(() => tester.tap(control));
      await tester.runAsync(() async {
        final wait = Stopwatch()..start();
        while (done.evaluate().isEmpty &&
            wait.elapsed < const Duration(seconds: 5)) {
          await Future<void>.delayed(const Duration(milliseconds: 15));
          await tester.pump();
        }
      });
      await tester.pumpAndSettle();
      final labels = tester
          .widgetList<Text>(find.byType(Text))
          .map((t) => t.data)
          .join(' | ');
      expect(done, findsOneWidget, reason: '$requests\n$labels');
    }

    Future<void> closeHandoff() async {
      await tester.tap(find.bySemanticsLabel('关闭面板'));
      await tester.pumpAndSettle();
    }

    await openHandoff();
    final recentSwitch = find.byWidgetPredicate(
      (widget) => widget is OxSwitch &&
          widget.semanticLabel == '随分享附上最近消息',
    );
    expect(tester.widget<OxSwitch>(recentSwitch).value, isFalse);
    await pressAndWait('开启 15 分钟共享', find.text('请在「设备 → 从手机连接」开启此项目的共享。'));
    expect(opened, 0);
    projectShared = true;
    await pressAndWait('开启 15 分钟共享', find.text('停止共享'));
    expect(find.text('本次已附带 0 条最近消息。'), findsOneWidget);
    expect(find.textContaining('「已核对的周报」已共享'), findsOneWidget);
    expect(opened, 1);
    await closeHandoff();
    expect(revoked, 0);
    await openHandoff();
    expect(find.text('停止共享'), findsOneWidget);
    expect(opened, 1);

    phoneSaved = true;
    await pressAndWait('接收手机问答', find.text('已接收 1 轮手机问答。'));
    final imported = chat.messages.where((m) => m.fromTranscript).toList();
    expect(imported.map((m) => m.text), ['手机问题', '手机回复']);
    expect(imported.map((m) => m.sourceAuthorLabel), ['手机续聊', '手机续聊']);
    expect(imported.map((m) => m.remoteOrigin), everyElement(isEmpty));
    final original = imported.first;
    expect(original.attachments, isEmpty);
    final withoutAttachment = original.toJson()..remove('attachments');
    final messageOrder = chat.messages.map((row) => row.id).toList();
    await pressAndWait('接收手机问答', find.text('暂无新的已完成手机问答。'));
    expect(cursors, [0, 1]);

    historyReceipt = true;
    await tester.runAsync(() async {
      reportedProject = dir.path;
      final foreign = await chat.readDesktopContinuation(target);
      expect(await chat.importDesktopContinuation(foreign), 0);
      expect(original.attachments, isEmpty);
      reportedProject = workspace.resolveSymbolicLinksSync();

      final pending = await chat.readDesktopContinuation(target);
      expect(pending.page.receivedAttachments, hasLength(1));
      expect(pending.page.nextAfter, pending.page.after);
      final config = app.resolveHarnessConfig(project);
      final record = await service.sessions.read(owner, config);
      final records = OxHarnessFileConversationStore(
        Directory('${dir.path}/oxharness'),
      );
      record.bridge = 'oxs_0000000000000099';
      await records.write(record);
      try {
        await expectLater(
          chat.importDesktopContinuation(pending),
          throwsA(isA<OxHarnessException>()),
        );
        expect(original.attachments, isEmpty);
      } finally {
        record.bridge = bridge;
        await records.write(record);
      }
      original.text = '用户已编辑的问题';
      expect(await chat.importDesktopContinuation(pending), 0);
      expect(original.attachments, isEmpty);
      original.text = historyPrompt;

      final updating = chat.importDesktopContinuation(pending);
      final failure = expectLater(updating, throwsA(isA<OxHarnessException>()));
      chat.createSession('切换时暂存', agentId: project.id);
      final other = chat.activeSessionId;
      await failure;
      expect(original.attachments, isEmpty);
      chat.switchSession(owner);
      chat.deleteSession(other);

      liveSaved = true;
      disk.failRepair = true;
      final mixed = await chat.readDesktopContinuation(target);
      await expectLater(
        chat.importDesktopContinuation(mixed),
        throwsA(isA<OxHarnessException>()),
      );
      expect(original.attachments, isEmpty);
      expect(chat.messages.map((row) => row.id), messageOrder);
      expect((await service.sessions.read(owner, config)).continuationAfter, 1);
      final stored = disk.loadSync()['chatMessages'][owner] as List;
      expect(
        stored.singleWhere((row) => row['id'] == original.id)['attachments'],
        isEmpty,
      );
      disk.failRepair = false;
      liveSaved = false;
    });
    await tester.pumpAndSettle();
    await pressAndWait('接收手机问答', find.text('已补齐 1 个历史附件。'));
    expect(disk.repairWrites, 1);
    expect(chat.messages.map((row) => row.id), messageOrder);
    expect(original.toJson()..remove('attachments'), withoutAttachment);
    final saved = imported.first.attachments.single;
    expect(saved.id, validId);
    expect(saved.kind, OxAttachmentKind.file);
    expect(saved.name, '校对笔记.txt');
    expect(saved.mime, 'text/plain');
    expect(saved.bytes, fileBytes);
    expect(saved.sha256, fileDigest);
    expect(saved.path, staged.path);
    expect(imported.last.attachments, isEmpty);
    await pressAndWait('接收手机问答', find.text('暂无新的已完成手机问答。'));
    expect(chat.messages.where((m) => m.fromTranscript), imported);
    expect(disk.repairWrites, 1);
    expect(chat.currentDraft, '保留这份草稿');
    expect(chat.localDesktopTarget, target);

    projectShared = false;
    published = false;
    await closeHandoff();
    await pressAndWait('校对笔记.txt', find.text(fileText));
    expect(find.text('附件预览 · 校对笔记.txt'), findsOneWidget);
    await closeHandoff();
    await openHandoff();
    expect(find.text('停止共享'), findsNothing);
    expect(find.text('开启 15 分钟共享'), findsOneWidget);
    projectShared = true;
    void addDesktopTurn(
      String id,
      String question,
      String answer, {
      OxChatInputSource source = OxChatInputSource.chat,
      bool notVisible = false,
    }) {
      chat.messages.addAll([
        OxChatMessage(
          id: 'question-$id',
          isUser: true,
          text: question,
          inputSource: source,
        ),
        OxChatMessage(
          id: 'reply-$id',
          isUser: false,
          text: answer,
          rawMarkdown: '内部原稿',
          thinkingText: '内部思考',
          turnId: 'question-$id',
          nativeSession: native,
          backend: 'pi',
        )..awaitingSegmentCommit = notVisible,
      ]);
    }
    for (var i = 1; i <= 7; i++) {
      addDesktopTurn('$i', '桌面提问 $i', '桌面答复 $i');
    }
    addDesktopTurn('too-large', '超出预算', '字' * 8192);
    addDesktopTurn(
      'background', '后台问题', '后台答复',
      source: OxChatInputSource.workflow,
    );
    addDesktopTurn('not-yet-visible', '仍未展示', '待显示正文', notVisible: true);
    expectedRecent = [
      for (var i = 2; i <= 7; i++) ...[
        {'role': 'user', 'text': '桌面提问 $i'},
        {'role': 'assistant', 'text': '桌面答复 $i'},
      ],
    ];
    await tester.ensureVisible(recentSwitch);
    await tester.tap(recentSwitch);
    await tester.pumpAndSettle();
    expect(tester.widget<OxSwitch>(recentSwitch).value, isTrue);
    await pressAndWait('开启 15 分钟共享', find.text('停止共享'));
    expect(find.text('本次已附带 12 条最近消息。'), findsOneWidget);
    await closeHandoff();
    await openHandoff();
    expect(find.text('本次已附带 12 条最近消息。'), findsOneWidget);
    await pressAndWait('停止共享', find.text('共享已停止。'));
    expect(tester.widget<OxSwitch>(recentSwitch).value, isFalse);
    expect(revoked, 1);
    await closeHandoff();
    chat.createSession('另一条对话', agentId: project.id);
    expect(chat.localDesktopTarget, isNull);
    await expectLater(
      chat.readDesktopContinuation(target),
      throwsA(isA<OxHarnessException>()),
    );
    expect(chat.messages.where((m) => m.fromTranscript), isEmpty);
    chat.switchSession(owner);
    await tester.runAsync(() async {
      liveRunning = true;
      final page = await chat.readDesktopContinuation(target);
      expect(page.command, isEmpty);
      chat.setDesktopSync(target, enable: page);
      expect(chat.autoReceiveDesktopTarget, target);
      final events = <OxWatchEvent>[];
      await chat.readLocalHandoffReply(
        page,
        after: 0,
        call: OxHarnessCall(),
        onConnected: () {},
        onEvent: events.add,
      );
      expect(events.map((item) => item.kind), [
        OxWatchEventKind.text, OxWatchEventKind.thinking,
        OxWatchEventKind.toolCall, OxWatchEventKind.toolResult, OxWatchEventKind.done,
      ]);
      expect(events[2].name, 'Read');
      expect(events[3].text, isEmpty);
      expect(events[3].failed, isTrue);
      expect(chat.messages.where((m) => m.fromTranscript), imported);
      liveRunning = false;
      liveSaved = true;
      final completed = await chat.readDesktopContinuation(target);
      expect(await chat.importDesktopContinuation(completed, automatic: true), 2);
      expect(await chat.importDesktopContinuation(completed, automatic: true), 0);
      expect(chat.messages.where((row) => row.text == '手机完整回复'), hasLength(1));
      expect(chat.messages.where((row) => row.text == '第三条手机回复'), hasLength(1));
      for (final (prompt, id, name) in [
        ('第二条手机问题', changedId, '已更改.txt'),
        ('第三条手机问题', linkId, '链接.txt'),
      ]) {
        final file = chat.messages
            .singleWhere((row) => row.text == prompt)
            .attachments
            .single;
        expect(file.id, id);
        expect(file.name, name);
        expect(file.sha256, fileDigest);
        expect(file.hasLocalFile, isFalse);
      }
      chat.setDesktopSync(target);
      expect(chat.autoReceiveDesktopTarget, isNull);
      chat.deleteMessage(original.id);
      final afterDeletion = await chat.readDesktopContinuation(target);
      expect(afterDeletion.page.receivedAttachments, hasLength(1));
      expect(await chat.importDesktopContinuation(afterDeletion), 0);
      expect(chat.messages.where((row) => row.id == original.id), isEmpty);
      expect(disk.repairWrites, 1);
      await disk.flush(throwOnError: true);
      final state = File(disk.filePath).readAsStringSync();
      expect(state, contains('手机续聊'));
      for (final private in [
        shareReceipt,
        shareId,
        token,
        'fixture-host-system-text',
      ]) {
        expect(state, isNot(contains(private)));
      }
    });
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
