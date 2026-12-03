import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/agents/ox_agent_presence.dart';
import 'package:orionekox/core/services/agents/ox_agent_task_stage.dart';
import 'package:orionekox/core/services/chat_features/ox_reply_split.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

const _limit = Duration(seconds: 5);

class _LoopbackHttp extends HttpOverrides {}

Future<void> _when(
  OxChatRuntimeController runtime,
  bool Function() ready,
) async {
  final reached = Completer<void>();
  void check() {
    if (ready() && !reached.isCompleted) reached.complete();
  }

  runtime.addListener(check);
  try {
    check();
    await reached.future.timeout(_limit);
  } finally {
    runtime.removeListener(check);
  }
}

Future<void> _sendChunk(
  HttpResponse response,
  Map<String, String> delta,
) async {
  response.write(
    'data: ${jsonEncode({
      'choices': [
        {'index': 0, 'delta': delta},
      ],
    })}\n\n',
  );
  await response.flush();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('对话互动可静默确认或单独回应，保留现有会话正文', () {
    return HttpOverrides.runWithHttpOverrides(() async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final requests = <Map<String, dynamic>>[];
      server.listen((request) async {
        final body = jsonDecode(
          await utf8.decoder.bind(request).join(),
        ) as Map<String, dynamic>;
        requests.add(body);
        final text = switch (requests.length) {
          1 => '这是前一轮的正文。',
          2 => '<skip/>',
          _ => '收到你的表情啦。',
        };
        final response = request.response
          ..headers.contentType = ContentType(
            'text',
            'event-stream',
            charset: 'utf-8',
          );
        await _sendChunk(response, {'content': text});
        response.write('data: [DONE]\n\n');
        await response.close();
      });
      final folder = await Directory.systemTemp.createTemp('ox-feedback-');
      final store = OxPersistenceService(filePath: '${folder.path}/state.json');
      final app = OxAppProviders();
      app.upsertProvider(
        OxProviderConfig(
          id: 'fixture',
          name: 'Fixture',
          protocol: 'openai',
          endpoint: 'http://127.0.0.1:${server.port}/v1',
          models: const ['fixture-model'],
          selectedModel: 'fixture-model',
        ),
      );
      final runtime = OxChatRuntimeController(
        appProviders: app,
        persistence: store,
        seedInitialDemo: false,
        seedCardGreeting: false,
      );
      addTearDown(() async {
        runtime.dispose();
        app.dispose();
        await server.close(force: true);
        await folder.delete(recursive: true);
      });

      expect(await runtime.sendMessageWithActiveConfig('记录今天的对话'), isTrue);
      final original = runtime.messages.last;
      final originalIds = runtime.messages.map((row) => row.id).toList();
      original.thinkingText = 'internal note';
      expect(runtime.recordChatPat(original), isNull);
      final elapsed = Stopwatch()..start();
      List<dynamic> pending() {
        final sessions = store.loadSync()['chatSessions'] as List;
        final session = sessions.singleWhere(
          (row) => row['id'] == runtime.activeSessionId,
        );
        return session['pendingChatFeedback'] as List? ?? const [];
      }

      expect(pending(), hasLength(1));
      while ((requests.length < 2 || pending().isNotEmpty) &&
          elapsed.elapsed < _limit) {
        await Future<void>.delayed(const Duration(milliseconds: 15));
      }
      expect(requests, hasLength(2));
      expect(pending(), isEmpty);
      expect(runtime.messages.map((row) => row.id), originalIds);

      expect(runtime.toggleMessageReaction(original, '❤️'), isNull);
      await _when(
        runtime,
        () => runtime.messages.length == originalIds.length + 1,
      );
      expect(runtime.messages.last.text, '收到你的表情啦。');
      expect(runtime.messages.last.inputSource, OxChatInputSource.interaction);
      expect(runtime.messages.where((row) => row.isUser), hasLength(1));
      expect(pending(), isEmpty);
      for (final (index, body) in requests.skip(1).indexed) {
        expect(body['tools'], anyOf(isNull, isEmpty));
        final message = (body['messages'] as List).last['content'] as String;
        expect(
          message,
          contains(index == 0 ? '"kind":"pat"' : '"kind":"reaction"'),
        );
        expect(message, contains(original.text));
        final records = body['messages'] as List;
        expect(records.any((m) => m['content'] == '记录今天的对话'), isTrue);
        expect(records.any((m) => m['content'] == original.text), isTrue);
        expect(jsonEncode(records), isNot(contains('internal note')));
      }

      final cut = runtime.messages.last;
      cut.text = '第一句。第二句。还没显示的第三句。';
      cut.replySegments = [
        const OxReplySegment('第一句。', 0),
        const OxReplySegment('第二句。', 0),
        OxReplySegment('还没显示的第三句。', DateTime.now().millisecondsSinceEpoch + 60000),
      ];
      expect(runtime.toggleMessageReaction(cut, '👍', segment: 2), isNotNull);
      expect(runtime.toggleMessageReaction(cut, '💡', segment: 1), isNull);
      expect(runtime.toggleMessageReaction(cut, '❤️', segment: 0), isNull);
      await _when(runtime, () => runtime.messages.length == originalIds.length + 2);
      final sent = requests.last['messages'] as List;
      final feedback = sent.last['content'] as String;
      expect(feedback, contains('"emoji":"❤️","part":1,"excerpt":"第一句。"'));
      expect(feedback, contains('"emoji":"💡","part":2,"excerpt":"第二句。"'));
      expect(jsonEncode(sent), isNot(contains('还没显示的第三句')));
      expect(OxChatMessage.fromJson(cut.toJson()).inputSource, OxChatInputSource.interaction);
      expect(await runtime.sendMessageWithActiveConfig('接着说'), isTrue);
      final continuation = requests.last['messages'] as List;
      expect(continuation.any((row) =>
          row['role'] == 'assistant' && row['content'] == '收到你的表情啦。'), isTrue);
      expect(jsonEncode(continuation), isNot(contains('还没显示的第三句')));

    }, _LoopbackHttp());
  });

  test('API 阶段随原会话，重复分片只更新消息，取消后清理任务', () {
    return HttpOverrides.runWithHttpOverrides(() async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final opened = StreamController<HttpResponse>();
      server.listen((request) async {
        await request.drain<void>();
        final response = request.response..bufferOutput = false;
        response.headers.contentType = ContentType(
          'text',
          'event-stream',
          charset: 'utf-8',
        );
        opened.add(response);
      });
      final folder = await Directory.systemTemp.createTemp('ox-chat-progress-');
      final app = OxAppProviders();
      app.upsertProvider(
        OxProviderConfig(
          id: 'catalog-api',
          name: 'Catalog API',
          endpoint: 'http://127.0.0.1:${server.port}/v1',
          models: const ['catalog-model'],
          selectedModel: 'catalog-model',
          protocol: 'openai',
        ),
      );
      for (final id in ['guide', 'editor']) {
        app.upsertAgent(
          OxAgentSummary(
            id: id,
            name: id,
            providerId: 'catalog-api',
            model: 'catalog-model',
          ),
        );
      }
      final runtime = OxChatRuntimeController(
        appProviders: app,
        seedInitialDemo: false,
        seedCardGreeting: false,
        persistence: OxPersistenceService(
          filePath: '${folder.path}/state.json',
        ),
      )..updateActiveSessionBinding(agentId: 'guide');
      final requests = StreamIterator(opened.stream);
      addTearDown(() async {
        runtime.dispose();
        app.dispose();
        await server.close(force: true);
        await requests.cancel();
        await opened.close();
        await folder.delete(recursive: true);
      });
      final snapshots = <List<OxAgentConversationTask>>[];
      List<OxAgentConversationTask> tasks() =>
          app.agentPresence.conversationTasksFor('guide');
      app.agentPresence.addListener(() => snapshots.add(tasks()));
      final owner = runtime.activeSessionId;
      final turn = runtime.sendMessageWithActiveConfig('核对目录');
      expect(await requests.moveNext().timeout(_limit), isTrue);
      final response = requests.current;
      final reply = runtime.messages.last;
      final waiting = tasks().single;
      expect(waiting.task, (
        agent: 'guide',
        session: owner,
        message: reply.id,
        turn: reply.turnId,
      ));
      expect(waiting.source, OxAgentConversationSource.api);
      expect(waiting.stage, isNull);
      expect(waiting.updatedAtMs, greaterThan(0));

      await _sendChunk(response, {'reasoning_content': '查找'});
      await _when(runtime, () => reply.thinkingText == '查找');
      final thinking = tasks().single;
      expect(thinking.task, waiting.task);
      expect(thinking.stage, OxAgentTaskStage.thinking);
      final updates = snapshots.length;
      await _sendChunk(response, {'reasoning_content': '目录'});
      await _when(runtime, () => reply.thinkingText == '查找目录');
      expect(tasks().single, thinking);
      expect(snapshots, hasLength(updates));

      runtime.createSession('计划', agentId: 'guide');
      expect(tasks().single.task, waiting.task);
      runtime.createSession('清点', agentId: 'editor');
      expect(app.agentPresence.conversationTasksFor('editor'), isEmpty);
      await _sendChunk(response, {'content': '找到记录。'});
      await _when(runtime, () => reply.text == '找到记录。');
      expect(tasks().single.stage, OxAgentTaskStage.responding);
      expect(tasks().single.task, waiting.task);

      runtime.switchSession(owner);
      runtime.stopStream();
      expect(tasks(), isEmpty);
      expect(reply.deliveryState, 'interrupted');
      await turn.timeout(_limit);

      final next = runtime.sendMessageWithActiveConfig('再核对一次');
      expect(await requests.moveNext().timeout(_limit), isTrue);
      final nextResponse = requests.current;
      expect(tasks().single.stage, isNull);
      expect(tasks().single.task.message, isNot(reply.id));
      await _sendChunk(nextResponse, {'content': '已核对。'});
      nextResponse.write('data: [DONE]\n\n');
      await nextResponse.close();
      expect(await next.timeout(_limit), isTrue);
      expect(tasks(), isEmpty);
      expect(runtime.messages.last.text, '已核对。');
    }, _LoopbackHttp());
  });
}
