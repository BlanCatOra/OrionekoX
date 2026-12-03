import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

const hostOnly = '文件备注仅供本机阅读';
const answer = '第一句。第二句。第三句。';
String document(String mode, {int delay = 250}) =>
    '$hostOnly\n```ox-waifu\n'
    '${jsonEncode({'version': 1, 'mode': mode, 'min_delay_ms': delay, 'max_delay_ms': delay})}\n```\n';

class _SegmentPersistence extends OxPersistenceService {
  _SegmentPersistence({required super.filePath});
  bool failNextSegmentWrite = false;

  @override
  void saveSync(Map<String, dynamic> state) {
    if (failNextSegmentWrite &&
        jsonEncode(state['chatMessages']).contains('"replySegments"')) {
      failNextSegmentWrite = false;
      throw const FileSystemException('存储暂时不可写');
    }
    super.saveSync(state);
  }
}

void main() {
  for (final stop in [false, true]) {
    test('真实增量首句先到，切换会话后${stop ? '打断' : '继续'}和重开', () async {
      final dir = Directory.systemTemp.createTempSync('live-reply-');
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final complete = Completer<void>();
      addTearDown(() => dir.deleteSync(recursive: true));
      addTearDown(() => server.close(force: true));
      addTearDown(() {
        if (!complete.isCompleted) complete.complete();
      });
      server.listen((request) async {
        await request.drain<void>();
        final out = request.response;
        out.headers.contentType = ContentType(
          'text', 'event-stream', charset: 'utf-8',
        );
        out.bufferOutput = false;
        void send(String s) => out.write(
          'data: ${jsonEncode({'choices': [{'delta': {'content': s}}]})}\n\n',
        );
        send('第一句。第二');
        await out.flush();
        await complete.future;
        if (stop) return;
        send('句。第三句。');
        out.write('data: [DONE]\n\n');
        await out.close();
      });
      final disk = _SegmentPersistence(filePath: '${dir.path}/state.json');
      final app = OxAppProviders(persistence: disk);
      addTearDown(app.dispose);
      app.upsertProvider(OxProviderConfig(
        id: 'local', name: '本机',
        endpoint: 'http://127.0.0.1:${server.port}/v1',
        models: const ['model'], selectedModel: 'model',
      ));
      app.upsertAgent(const OxAgentSummary(
        id: 'reader', name: '读者', providerId: 'local',
      ));
      app.waifuStore.save('reader',
        document('short', delay: 30000).replaceFirst('"version":1',
          '"version":1,"delivery":"stream"'),
        previous: app.waifuStore.read('reader'),
      );
      final chat = OxChatRuntimeController(
        appProviders: app, seedInitialDemo: false,
      );
      addTearDown(chat.dispose);
      chat.createSession('另一个会话', agentId: 'reader');
      final other = chat.activeSessionId;
      chat.saveDraft('未发送');
      chat.createSession('读信', agentId: 'reader');
      final owner = chat.activeSessionId;
      final first = Completer<OxChatMessage>();
      chat.addListener(() {
        final m = chat.messages.lastOrNull;
        if (m != null && !first.isCompleted && m.displaySegments.isNotEmpty) {
          first.complete(m);
        }
      });
      final run = chat.sendMessageWithActiveConfig('读信');
      final reply = await first.future.timeout(const Duration(seconds: 5));
      int now() => DateTime.now().millisecondsSinceEpoch;
      expect(reply.visibleTextAt(now()), '第一句。');
      final when = reply.displaySegments.single.availableAt;
      expect(reply.deliveryState, 'streaming');
      chat.switchSession(other);
      expect(chat.currentDraft, '未发送');
      if (stop) chat.stopStream();
      complete.complete();
      await run.timeout(const Duration(seconds: 5));
      expect(chat.revealReplyNow(reply), isFalse);
      chat.switchSession(owner);
      if (stop) {
        expect(reply.deliveryState, 'interrupted');
        expect(reply.visibleTextAt(now()), '第一句。第二');
      } else {
        expect(reply.replySegments.first.availableAt, when);
        expect(reply.visibleTextAt(now()), '第一句。');
        disk.failNextSegmentWrite = true;
        expect(chat.revealReplyNow(reply), isFalse);
        expect(reply.visibleTextAt(now()), '第一句。');
        expect(chat.revealReplyNow(reply), isTrue);
        expect(reply.visibleTextAt(now()), answer);
      }
      final cold = OxChatRuntimeController(
        appProviders: app, seedInitialDemo: false,
      );
      addTearDown(cold.dispose);
      expect(cold.messagesOf(owner).last.visibleTextAt(now()),
        stop ? '第一句。第二' : answer);
      cold.switchSession(other);
      expect(cold.currentDraft, '未发送');
    });
  }
  test('Provider 收完原文后一次落盘，下一轮只重放一条完整回复', () async {
    final dir = await Directory.systemTemp.createTemp('reply_split_');
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => dir.delete(recursive: true));
    addTearDown(() => server.close(force: true));
    final file = File('${dir.path}/oxworkspace/reader/waifu.md');
    await file.parent.create(recursive: true);
    await file.writeAsString(document('longform'));
    final captured = <Map<String, dynamic>>[];
    server.listen((request) async {
      captured.add(
        jsonDecode(await utf8.decoder.bind(request).join())
            as Map<String, dynamic>,
      );
      request.response.headers.contentType = ContentType(
        'text',
        'event-stream',
        charset: 'utf-8',
      );
      for (final content in ['第一', '句。第二句。第', '三句。']) {
        request.response.write(
          'data: ${jsonEncode({
            'choices': [
              {
                'delta': {'content': content},
              },
            ],
          })}\n\n',
        );
      }
      request.response.write('data: [DONE]\n\n');
      await request.response.close();
    });
    final persistence = _SegmentPersistence(filePath: '${dir.path}/state.json');
    final providers = OxAppProviders(persistence: persistence);
    addTearDown(providers.dispose);
    providers.upsertProvider(
      OxProviderConfig(
        id: 'local',
        name: '本机',
        endpoint: 'http://127.0.0.1:${server.port}/v1',
        models: const ['local-model'],
        selectedModel: 'local-model',
      ),
    );
    providers.upsertAgent(
      const OxAgentSummary(id: 'reader', name: '读者', providerId: 'local'),
    );
    final chat = OxChatRuntimeController(
      appProviders: providers,
      seedInitialDemo: false,
    );
    addTearDown(chat.dispose);
    chat.createSession('本地对话', agentId: 'reader');
    final owner = chat.activeSessionId;
    for (final prompt in ['读第一段', '继续']) {
      final done = Completer<void>();
      void changed() {
        final last = chat.messages.lastOrNull;
        if (last != null &&
            !last.isUser &&
            last.deliveryState == 'sent' &&
            !done.isCompleted) {
          done.complete();
        }
      }

      chat.addListener(changed);
      expect(await chat.sendMessageWithActiveConfig(prompt), isTrue);
      await done.future.timeout(const Duration(seconds: 5));
      chat.removeListener(changed);
    }
    expect(captured.length, 2);
    expect(jsonEncode(captured), isNot(contains(hostOnly)));
    final replay = (captured.last['messages'] as List).where(
      (row) => row['role'] == 'assistant',
    );
    expect(replay.map((row) => row['content']), [answer]);
    expect(chat.messages.where((m) => !m.isUser).map((m) => m.text), [
      answer,
      answer,
    ]);
    final disk = persistence.loadSync();
    final rows = (disk['chatMessages'][owner] as List).where(
      (row) => row['isUser'] == false,
    );
    final segments = rows.first['replySegments'];
    expect(segments, isA<List>(), reason: '完整回复与显示计划须在同一条持久化记录中');
    expect((segments as List).map((s) => s['text']), ['第一句。', '第二句。', '第三句。']);
    expect(segments[2]['availableAt'] - segments[0]['availableAt'], 500);
    await file.writeAsString('旧文档里的手写说明。');
    chat.saveDraft('等校对结束再发送');
    expect(await chat.sendMessageWithActiveConfig(chat.currentDraft), isFalse);
    expect(chat.currentDraft, '等校对结束再发送');
    expect(captured, hasLength(2));
    expect(chat.messages, hasLength(4));
    await file.writeAsString(document('longform'));
    final provider = providers.providers.firstWhere((p) => p.id == 'local');
    providers.upsertProvider(
      provider.copyWith(
        extraBody: '{"response_format":{"type":"json_object"}}',
      ),
    );
    expect(await chat.sendMessageWithActiveConfig('以 JSON 回答'), isTrue);
    expect(captured.last['response_format'], {'type': 'json_object'});
    // 后端即使给出不符合格式的正文，也保持单个结构化回答。
    expect(chat.messages.last.text, answer);
    expect(chat.messages.last.replySegments, isEmpty);
    providers.upsertProvider(provider);
    chat.createSession('保存校对', agentId: 'reader');
    // 先清空其他会话的计划，故障仅发生在新回答的最终写入。
    for (final row in chat.messagesOf(owner)) {
      row.replySegments = const [];
    }
    persistence.failNextSegmentWrite = true;
    expect(await chat.sendMessageWithActiveConfig('保存这份回答'), isTrue);
    final unsaved = chat.messages.last;
    expect(unsaved.awaitingSegmentCommit, isTrue);
    final scheduled = unsaved.replySegments;
    final onDisk =
        persistence.loadSync()['chatMessages'][chat.activeSessionId] as List;
    expect(onDisk.last['replySegments'], isNull);
    chat.checkpointActiveReply();
    expect(unsaved.awaitingSegmentCommit, isFalse);
    expect(
      persistence
          .loadSync()['chatMessages'][chat.activeSessionId]
          .last['replySegments'],
      scheduled.map((s) => s.toJson()).toList(),
    );
  });
}
