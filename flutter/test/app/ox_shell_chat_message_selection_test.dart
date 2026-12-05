import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/app/ox_router.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';
import 'package:orionekox/main.dart';

const _agent = 'field-notes';
const _hold = '等候气象站的下一次读数';
const _tail = '第二组读数已到达。';
const _draft = '下一轮核对湿度。';
const _deadline = Duration(seconds: 6);
final _android = TargetPlatformVariant.only(TargetPlatform.android);

class _LoopbackHttp extends HttpOverrides {}

Finder _action(String label) => find
    .byWidgetPredicate((widget) => widget is Tooltip && widget.message == label)
    .hitTestable();

class _Fixture {
  _Fixture(this.server, this.root) {
    server.listen(_respond);
    disk = OxPersistenceService(filePath: '${root.path}/state.json');
    providers = OxAppProviders(persistence: disk)
      ..upsertProvider(
        OxProviderConfig(
          id: 'local',
          name: '气象站测试服务',
          endpoint: 'http://127.0.0.1:${server.port}/v1',
          models: const ['field-fixture'],
          selectedModel: 'field-fixture',
        ),
      )
      ..upsertAgent(
        const OxAgentSummary(id: _agent, name: '观测员', providerId: 'local'),
      );
  }

  final HttpServer server;
  final Directory root;
  late final OxPersistenceService disk;
  late final OxAppProviders providers;
  final router = OxRouter();
  final submitted = <String>[];
  final resume = Completer<void>();
  final held = Completer<void>();
  late final OxChatRuntimeController runtime;

  static Future<_Fixture> mount(WidgetTester tester) async {
    final fixture = (await tester.runAsync(() async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final root = Directory.systemTemp.createTempSync('ox-message-selection-');
      return _Fixture(server, root);
    }))!;
    addTearDown(() async {
      if (!fixture.resume.isCompleted) fixture.resume.complete();
      await fixture.server.close(force: true);
      fixture.providers.dispose();
      fixture.router.dispose();
      fixture.root.deleteSync(recursive: true);
    });
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(420, 940);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      OxApp(router: fixture.router, providers: fixture.providers),
    );
    await tester.pumpAndSettle();
    fixture.runtime = tester
        .widget<ChatWorkbenchPage>(find.byType(ChatWorkbenchPage))
        .runtime!;
    fixture.runtime.createSession('气象笔记', agentId: _agent);
    await tester.pumpAndSettle();
    return fixture;
  }

  String? diskDraft(String session) =>
      OxPersistenceService(filePath: disk.filePath)
              .loadSync()['chatDrafts'][session]
          as String?;

  static String _content(String prompt) => '已记录 $prompt。';

  static String _event(String text) =>
      'data: ${jsonEncode({
        'choices': [
          {
            'delta': {'content': text},
          },
        ],
      })}\n\n';

  Future<void> _respond(HttpRequest request) async {
    final body = jsonDecode(await utf8.decoder.bind(request).join()) as Map;
    final messages = (body['messages'] as List).cast<Map>();
    final prompt =
        messages.lastWhere((row) => row['role'] == 'user')['content'] as String;
    submitted.add(prompt);
    final response = request.response
      ..bufferOutput = false
      ..headers.contentType = ContentType(
        'text',
        'event-stream',
        charset: 'utf-8',
      );
    response.write(_event(_content(prompt)));
    await response.flush();
    if (prompt == _hold) {
      held.complete();
      await resume.future;
      response.write(_event(_tail));
    }
    response.write('data: [DONE]\n\n');
    await response.close();
  }

  Future<void> send(WidgetTester tester, String prompt) async {
    await tester.runAsync(() async {
      final ok = await HttpOverrides.runWithHttpOverrides(
        () => runtime.sendMessageWithActiveConfig(prompt),
        _LoopbackHttp(),
      ).timeout(_deadline);
      expect(ok, isTrue);
    });
    await tester.pumpAndSettle();
  }
}

Future<void> _openSelection(WidgetTester tester, Finder more) async {
  await tester.tap(more);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 420));
  final entry = find.text('进入多选模式');
  await tester.ensureVisible(entry);
  await tester.pump();
  await tester.tap(entry.hitTestable());
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 420));
}

Future<void> _closeSelection(WidgetTester tester) async {
  await tester.tap(find.text('退出').hitTestable());
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 420));
}

void main() {
  testWidgets('多选期间只调整选区，退出后按原问题重新生成分支', (tester) async {
    final fixture = await _Fixture.mount(tester);
    final runtime = fixture.runtime;
    final source = runtime.activeSessionId;
    final sourceTitle = runtime.activeSession.title;
    const noon = '核对午间云量';
    const night = '核对夜间气压';
    await fixture.send(tester, noon);
    await fixture.send(tester, night);
    runtime.saveDraft(_draft);
    runtime.flushDraftNow();
    final originals = runtime
        .messagesOf(source)
        .map((row) => (row.id, row.text))
        .toList();
    final sessions = runtime.sessions.map((session) => session.id).toList();
    final replies = runtime.messages.where((row) => !row.isUser).toList();
    expect(replies, hasLength(2));

    await _openSelection(tester, _action('更多').first);
    expect(runtime.selectedIds, {replies.first.id});
    expect(find.text('已选 1 条'), findsOneWidget);
    expect(_action('重生成'), findsNothing);
    expect(_action('更多'), findsNothing);
    final secondReply = find
        .text(replies.last.text, findRichText: true)
        .hitTestable();
    await tester.tap(secondReply);
    await tester.pumpAndSettle();
    expect(runtime.selectedIds, {replies.first.id, replies.last.id});
    expect(await runtime.regenerateMessage(replies.last.id), isFalse);
    expect(runtime.multiSelect, isTrue);
    expect(runtime.activeSessionId, source);
    expect(runtime.sessions.map((session) => session.id), sessions);
    expect(fixture.submitted, [noon, night]);

    await _closeSelection(tester);
    expect(runtime.selectedIds, isEmpty);
    expect(runtime.multiSelect, isFalse);
    expect(_action('重生成'), findsNWidgets(2));
    await tester.runAsync(() async {
      await HttpOverrides.runWithHttpOverrides(
        () => tester.tap(_action('重生成').last),
        _LoopbackHttp(),
      );
      final expires = DateTime.now().add(_deadline);
      while ((fixture.submitted.length < 3 ||
              runtime.messages.last.deliveryState != 'sent') &&
          DateTime.now().isBefore(expires)) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
    });
    await tester.pumpAndSettle();

    expect(fixture.submitted, [noon, night, night]);
    expect(runtime.activeSessionId, isNot(source));
    expect(runtime.activeSession.title, sourceTitle);
    expect(runtime.sessions.length, sessions.length + 1);
    final branchQuestion = runtime.messages.lastWhere((row) => row.isUser);
    final branchReply = runtime.messages.last;
    expect(branchQuestion.text, night);
    expect(branchReply.turnId, branchQuestion.id);
    expect(branchReply.deliveryState, 'sent');
    expect(
      runtime.messagesOf(source).map((row) => (row.id, row.text)),
      originals,
    );
    expect(runtime.savedDraftOf(source), _draft);
    expect(fixture.diskDraft(source), _draft);
    await tester.pumpWidget(const SizedBox.shrink());
    expect(tester.takeException(), isNull);
  }, variant: _android);

  testWidgets('系统返回先退出多选，再将仍在生成的 Android 聊天退到后台', (tester) async {
    const channel = MethodChannel('orionekox/lifecycle');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final lifecycleCalls = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      lifecycleCalls.add(call.method);
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final fixture = await _Fixture.mount(tester);
    final runtime = fixture.runtime;
    final source = runtime.activeSessionId;
    const prior = '核对昨夜降雨';
    await fixture.send(tester, prior);
    final existing = runtime.messages.last.id;
    late Future<bool> pending;
    await tester.runAsync(() async {
      pending = HttpOverrides.runWithHttpOverrides(
        () => runtime.sendMessageWithActiveConfig(_hold),
        _LoopbackHttp(),
      );
      await fixture.held.future.timeout(_deadline);
    });
    await tester.pump(const Duration(milliseconds: 160));
    final live = runtime.messages.last;
    expect(live.deliveryState, 'streaming');
    expect(runtime.streamingSessionId, source);
    runtime.saveDraft(_draft);
    runtime.flushDraftNow();

    await _openSelection(tester, _action('更多').first);
    expect(runtime.selectedIds, {existing});
    await _closeSelection(tester);
    expect(lifecycleCalls, isEmpty);
    expect(runtime.multiSelect, isFalse);
    expect(live.deliveryState, 'streaming');

    await _openSelection(tester, _action('更多').first);
    expect(runtime.selectedIds, {existing});
    expect(await tester.binding.handlePopRoute(), isTrue);
    await tester.pump();
    expect(lifecycleCalls, isEmpty);
    expect(runtime.multiSelect, isFalse);
    expect(runtime.selectedIds, isEmpty);
    expect(runtime.activeSessionId, source);
    expect(runtime.streamingSessionId, source);
    expect(live.deliveryState, 'streaming');
    expect(runtime.currentDraft, _draft);

    expect(await tester.binding.handlePopRoute(), isTrue);
    await tester.pump();
    expect(lifecycleCalls, ['moveTaskToBack']);
    expect(runtime.activeSessionId, source);
    expect(runtime.streamingSessionId, source);
    expect(runtime.currentDraft, _draft);
    expect(live.deliveryState, 'streaming');
    await tester.runAsync(() async {
      fixture.resume.complete();
      expect(await pending.timeout(_deadline), isTrue);
    });
    await tester.pumpAndSettle();

    expect(fixture.submitted, [prior, _hold]);
    expect(runtime.messages.last, same(live));
    expect(live.deliveryState, 'sent');
    expect(live.text, '${_Fixture._content(_hold)}$_tail');
    expect(fixture.diskDraft(source), _draft);
    final cold = OxPersistenceService(filePath: fixture.disk.filePath)
        .loadSync();
    final saved = (cold['chatMessages'][source] as List).last as Map;
    expect(saved['id'], live.id);
    expect(saved['text'], live.text);
    await tester.pumpWidget(const SizedBox.shrink());
    expect(tester.takeException(), isNull);
  }, variant: _android);
}
