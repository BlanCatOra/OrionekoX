import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/app/ox_router.dart';
import 'package:orionekox/app/ox_shell.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';

class _HttpBinding extends AutomatedTestWidgetsFlutterBinding {
  @override
  bool get overrideHttpClient => false;
}

class _Disk extends OxPersistenceService {
  _Disk({required super.filePath});
  bool rejectArchive = false;
  bool rejectFinishedChat = false;
  int refusedChatWrites = 0;
  @override
  void saveSync(Map<String, dynamic> state) {
    final rows = state['chatMessages'];
    if (rejectFinishedChat &&
        rows is Map &&
        rows.values
            .whereType<List>()
            .expand((rows) => rows.whereType<Map>())
            .any(
              (row) =>
                  row['text'] == '首段已收到。尾段已收到。' &&
                  row['deliveryState'] == 'sent',
            )) {
      refusedChatWrites++;
      throw const FileSystemException('正文保存受阻');
    }
    super.saveSync(state);
  }

  Completer<void>? writeGate;
  bool waiting = false;
  @override
  Future<void> saveConfirmed(
    Map<String, dynamic> state, {
    Set<String> deletedSlots = const {},
  }) async {
    final archiving = (state['agents'] as List? ?? []).whereType<Map>().any(
      (agent) => agent['id'] == 'ox' && agent['archived'] == true,
    );
    if (archiving && rejectArchive) throw const FileSystemException('写入受阻');
    if (archiving && writeGate != null) {
      waiting = true;
      await writeGate!.future;
    }
    return super.saveConfirmed(state, deletedSlots: deletedSlots);
  }
}

class _Fixture {
  _Fixture(this.tester, this.app, this.disk, this.router);
  final WidgetTester tester;
  final OxAppProviders app;
  final _Disk disk;
  final OxRouter router;
  late OxChatRuntimeController chat;
  late OxChatSessionMeta origin;
  late Future<bool> turn;
  final done = Completer<void>();
  int requests = 0;
  static Future<_Fixture> mount(
    WidgetTester tester, {
    required bool peer,
  }) async {
    final dir = Directory.systemTemp.createTempSync('ox-archive-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final disk = _Disk(filePath: '${dir.path}/state.json');
    final app = OxAppProviders(persistence: disk);
    final router = OxRouter();
    final fixture = _Fixture(tester, app, disk, router);
    final server = (await tester.runAsync(() async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) async {
        await request.drain<void>();
        fixture.requests++;
        final response = request.response..bufferOutput = false;
        response.headers.contentType = ContentType(
          'text',
          'event-stream',
          charset: 'utf-8',
        );
        void text(String s) => response.write(
          'data: ${jsonEncode({
            'choices': [
              {
                'delta': {'content': s},
              },
            ],
          })}\n\n',
        );
        try {
          text('首段已收到。');
          await response.flush();
          await fixture.done.future;
          text('尾段已收到。');
          response.write('data: [DONE]\n\n');
          await response.close();
        } on IOException {
          /* 已停止的客户端可以先关闭连接。 */
        }
      });
      return server;
    }))!;
    addTearDown(() async {
      if (!fixture.done.isCompleted) fixture.done.complete();
      if (disk.writeGate case final gate? when !gate.isCompleted) {
        gate.complete();
      }
      await server.close(force: true);
      router.dispose();
      app.dispose();
    });
    app.upsertProvider(
      OxProviderConfig(
        id: 'local',
        name: '记录服务',
        endpoint: 'http://127.0.0.1:${server.port}/v1',
        models: const ['records'],
        selectedModel: 'records',
        authType: 'none',
      ),
    );
    app.upsertAgent(
      app.currentAgent.copyWith(name: '档案助手', providerId: 'local'),
    );
    if (peer) {
      app.upsertAgent(
        const OxAgentSummary(id: 'peer', name: '值班助手', providerId: 'local'),
      );
    }
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: OxShell(router: router, providers: app),
      ),
    );
    await fixture.paint();
    fixture.chat = tester
        .widget<ChatWorkbenchPage>(find.byType(ChatWorkbenchPage))
        .runtime!;
    fixture.origin = fixture.chat.createSession('夜班交接记录', agentId: 'ox');
    return fixture;
  }

  Future<void> paint() async {
    await tester.pump();
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(milliseconds: 160));
    }
  }

  Future<void> waitUntil(bool Function() ready) async {
    final end = DateTime.now().add(const Duration(seconds: 6));
    while (!ready() && DateTime.now().isBefore(end)) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 12)),
      );
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(ready(), isTrue, reason: chat.lastErrorMessage);
    await paint();
  }

  Future<void> start() async {
    await tester.runAsync(() async {
      turn = chat.sendMessageWithActiveConfig('整理本班记录');
    });
    await waitUntil(
      () => chat.messagesOf(origin.id).lastOrNull?.text == '首段已收到。',
    );
  }

  Future<void> finish() async {
    await tester.runAsync(() async {
      done.complete();
      await turn.timeout(const Duration(seconds: 5));
    });
    await paint();
  }

  Future<void> workspace() async {
    router.pushSubRoute(OxSubRouteId.agentWorkspace, onTab: OxMainTab.chat);
    await paint();
  }

  Future<void> tap(Finder f) async {
    await tester.ensureVisible(f.first);
    await tester.runAsync(() => tester.tap(f.first));
    await paint();
  }

  Future<void> button(String text) => tap(find.text(text));
  Future<void> archive(String name) async {
    final card = find
        .ancestor(of: find.text(name).last, matching: find.byType(OxCard))
        .first;
    await tap(find.descendant(of: card, matching: find.text('配置')));
    await button('归档');
  }

  Future<void> close() async {
    await tester.pump(const Duration(seconds: 4));
    await paint();
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pumpWidget(const SizedBox.shrink());
  }
}

void main() {
  _HttpBinding();
  testWidgets('正在接收时取消归档或返回精确原会话，等待结束后归档保留全文', (tester) async {
    final f = await _Fixture.mount(tester, peer: true);
    await f.start();
    final task = f.chat.runningNotificationTask!;
    final other = f.chat.createSession('值班笔记', agentId: 'peer');
    f.chat.saveDraft('尚未提交的值班笔记');
    await f.workspace();
    await f.archive('档案助手');
    expect(find.text('夜班交接记录'), findsOneWidget);
    expect(find.text('正在生成回复'), findsWidgets);
    expect(find.text('返回会话'), findsOneWidget);
    await f.button('暂不归档');
    expect(f.chat.runningNotificationTask, task);
    expect(f.app.archivedAgents, isEmpty);
    await f.archive('档案助手');
    await f.button('返回会话');
    await f.waitUntil(
      () =>
          f.chat.activeSessionId == task.session &&
          f.chat.highlightedMessageId == task.message,
    );
    expect(f.app.currentAgentId, 'ox');
    await f.workspace();
    await f.archive('档案助手');
    await f.finish();
    expect(find.text('继续归档'), findsOneWidget);
    expect(f.app.archivedAgents, isEmpty);
    await f.button('继续归档');
    await f.waitUntil(() => f.app.activeAgentById('ox') == null);
    expect(f.app.activeAgentById('peer'), isNotNull);
    final cold = OxAppProviders(persistence: f.disk)..restoreFromDisk();
    final saved = OxChatRuntimeController(
      appProviders: cold,
      seedInitialDemo: false,
    );
    final row = saved
        .messagesOf(task.session)
        .singleWhere((m) => m.id == task.message);
    expect(row.text, '首段已收到。尾段已收到。');
    expect(row.deliveryState, 'sent');
    saved.switchSession(other.id);
    expect(saved.currentDraft, '尚未提交的值班笔记');
    saved.dispose();
    cold.dispose();
    expect(f.requests, 1);
    await f.close();
  });

  testWidgets('其他 Agent 正在接收时只归档指定对象；归档写入失败可重试', (tester) async {
    final f = await _Fixture.mount(tester, peer: true);
    await f.start();
    final task = f.chat.runningNotificationTask!;
    await f.workspace();
    await f.archive('值班助手');
    await f.waitUntil(() => f.app.activeAgentById('peer') == null);
    expect(f.chat.runningNotificationTask, task);
    expect(f.app.activeAgentById('ox'), isNotNull);
    await f.archive('档案助手');
    expect(find.text('创建并归档'), findsNothing);
    await f.button('暂不归档');
    await f.archive('档案助手');
    await f.button('返回会话');
    await f.waitUntil(() => f.chat.highlightedMessageId == task.message);
    await f.tap(find.bySemanticsLabel('停止生成'));
    await f.finish();
    final stopped = f.chat
        .messagesOf(task.session)
        .singleWhere((m) => m.id == task.message);
    expect(stopped.text, '首段已收到。');
    expect(stopped.deliveryState, 'interrupted');
    await f.workspace();
    await f.archive('档案助手');
    await tester.enterText(find.byType(EditableText), '交班助手');
    f.disk.rejectArchive = true;
    await f.button('创建并归档');
    expect(f.app.agents.single.id, 'ox');
    expect(find.textContaining('未能创建并归档'), findsOneWidget);
    expect(find.text('创建并归档').hitTestable(), findsOneWidget);
    f.disk.rejectArchive = false;
    await f.button('创建并归档');
    await f.waitUntil(() => f.app.agents.single.name == '交班助手');
    expect(f.app.archivedAgents.map((a) => a.id), containsAll(['ox', 'peer']));
    final rows =
        (f.disk.loadSync()['chatMessages'] as Map)[task.session] as List;
    final saved = rows.singleWhere((r) => r['id'] == task.message);
    expect(saved['text'], '首段已收到。');
    expect(saved['deliveryState'], 'interrupted');
    await f.close();
  });

  testWidgets('最后一个 Agent 的替代资料保存前重新核对新开始的会话', (tester) async {
    final f = await _Fixture.mount(tester, peer: false);
    await f.workspace();
    await f.archive('档案助手');
    await tester.enterText(find.byType(EditableText), '交班助手');
    await f.start();
    await f.button('创建并归档');
    expect(find.text('返回会话'), findsOneWidget);
    expect(find.textContaining('放弃新 Agent 的资料'), findsOneWidget);
    await f.button('暂不归档');
    expect(f.app.agents.single.id, 'ox');
    expect(
      tester.widget<EditableText>(find.byType(EditableText)).controller.text,
      '交班助手',
    );
    await f.button('创建并归档');
    final task = f.chat.runningNotificationTask!;
    await f.button('返回会话');
    await f.waitUntil(() => f.chat.highlightedMessageId == task.message);
    expect(find.text('创建并归档'), findsNothing);
    expect(f.chat.runningNotificationTask, task);
    await f.finish();
    await f.close();
  });

  testWidgets('归档异步写盘期间仅阻止目标 Agent 的新回复', (tester) async {
    final f = await _Fixture.mount(tester, peer: true);
    await f.workspace();
    f.disk.writeGate = Completer<void>();
    await f.archive('档案助手');
    await f.waitUntil(() => f.disk.waiting);
    expect(await f.chat.sendMessageWithActiveConfig('重复发起'), isFalse);
    expect(f.requests, 0);
    f.chat.createSession('值班笔记', agentId: 'peer');
    await tester.runAsync(() async {
      f.turn = f.chat.sendMessageWithActiveConfig('检查值班记录');
    });
    await f.waitUntil(() => f.chat.runningNotificationTask?.agent == 'peer');
    f.disk.writeGate!.complete();
    await f.waitUntil(() => f.app.activeAgentById('ox') == null);
    final task = f.chat.runningNotificationTask!;
    expect(task.agent, 'peer');
    await f.finish();
    final snapshot = f.disk.loadSync();
    expect(
      (snapshot['agents'] as List).singleWhere(
        (a) => a['id'] == 'ox',
      )['archived'],
      isTrue,
    );
    final rows = (snapshot['chatMessages'] as Map)[task.session] as List;
    expect(
      rows.singleWhere((m) => m['id'] == task.message)['text'],
      '首段已收到。尾段已收到。',
    );
    expect(f.requests, 1);
    await f.close();
  });
  testWidgets('归档前重试失败的正文写盘，保存恢复后才移入归档', (tester) async {
    final f = await _Fixture.mount(tester, peer: true);
    await f.start();
    final task = f.chat.runningNotificationTask!;
    await f.workspace();
    await f.archive('档案助手');
    f.disk.rejectFinishedChat = true;
    await f.finish();
    expect(f.disk.refusedChatWrites, greaterThan(0));
    await f.button('继续归档');
    expect(f.app.archivedAgents, isEmpty);
    expect(f.app.activeAgentById('ox'), isNotNull);
    expect(f.chat.notificationMessage(task)?.text, '首段已收到。尾段已收到。');
    f.disk.rejectFinishedChat = false;
    await f.archive('档案助手');
    await f.waitUntil(() => f.app.activeAgentById('ox') == null);
    final rows =
        (f.disk.loadSync()['chatMessages'] as Map)[task.session] as List;
    expect(
      rows.singleWhere((r) => r['id'] == task.message)['text'],
      '首段已收到。尾段已收到。',
    );
    expect(f.requests, 1);
    await f.close();
  });
}
