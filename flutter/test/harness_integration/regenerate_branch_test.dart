import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

Future<void> _settle(OxChatRuntimeController chat, String text) async {
  if (chat.messages.lastOrNull?.text == text &&
      chat.messages.last.deliveryState == 'sent') {
    return;
  }
  final done = Completer<void>();
  void check() {
    if (chat.messages.lastOrNull?.text == text &&
        chat.messages.last.deliveryState == 'sent' &&
        !done.isCompleted) {
      done.complete();
    }
  }

  chat.addListener(check);
  try {
    check();
    await done.future.timeout(const Duration(seconds: 4));
  } finally {
    chat.removeListener(check);
  }
}

void main() {
  for (final bridge in [false, true]) {
    test('${bridge ? "Harness" : "Provider"} 重新生成从原问题分叉，保留后续对话与草稿', () async {
      final dir = await Directory.systemTemp.createTemp('chat_fork_');
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => dir.delete(recursive: true));
      addTearDown(() => server.close(force: true));
      final calls = <({String path, Map body})>[];
      var sessions = 0;
      server.listen((request) async {
        final path = request.uri.path;
        final input = await utf8.decoder.bind(request).join();
        final out = request.response;
        if (path == '/v1/sessions') {
          out.statusCode = 201;
          out.headers.contentType = ContentType.json;
          final id = 'oxs_${(++sessions).toString().padLeft(16, '0')}';
          out.write(
            jsonEncode({
              'ok': true,
              'session': {'session_id': id},
            }),
          );
        } else if (path.endsWith('/turns') ||
            path.endsWith('/chat/completions')) {
          calls.add((path: path, body: jsonDecode(input) as Map));
          final answer = '服务端回执 ${calls.length}';
          if (bridge) {
            out.headers.contentType = ContentType(
              'application',
              'x-ndjson',
              charset: 'utf-8',
            );
            final callId = 'read-${calls.length}';
            out.writeln(
              jsonEncode({
                'type': 'tool_call',
                'tool': 'read',
                'call_id': callId,
                'arguments': {'page': calls.length},
              }),
            );
            out.writeln(
              jsonEncode({
                'type': 'tool_result',
                'tool': 'read',
                'call_id': callId,
                'content': '记录 ${calls.length}',
              }),
            );
            out.writeln(jsonEncode({'type': 'done', 'text': answer}));
          } else {
            out.headers.contentType = ContentType(
              'text',
              'event-stream',
              charset: 'utf-8',
            );
            out.write(
              'data: ${jsonEncode({
                'choices': [
                  {
                    'delta': {'content': answer, 'reasoning_content': '阅读 ${calls.length}'},
                  },
                ],
              })}\n\ndata: [DONE]\n\n',
            );
          }
        } else {
          out.statusCode = 404;
        }
        await out.close();
      });
      final disk = OxPersistenceService(filePath: '${dir.path}/state.json');
      final providers = OxAppProviders(persistence: disk);
      addTearDown(providers.dispose);
      final addr = 'http://127.0.0.1:${server.port}';
      providers.upsertProvider(
        OxProviderConfig(
          id: 'local',
          name: '本地',
          endpoint: '$addr/v1',
          models: const ['reader'],
          selectedModel: 'reader',
        ),
      );
      providers.upsertAgent(
        OxAgentSummary(
          id: 'reader',
          name: '读者',
          providerId: 'local',
          harness: bridge ? 'generic' : '',
          harnessEndpoint: bridge ? addr : '',
          harnessAuthType: 'none',
        ),
      );
      final chat = OxChatRuntimeController(
        appProviders: providers,
        seedInitialDemo: false,
      );
      addTearDown(chat.dispose);
      chat.createSession('阅读', agentId: 'reader');
      final original = chat.activeSessionId;
      final file = File('${dir.path}/verse.txt')..writeAsStringSync('原问题的附页');
      if (!bridge) {
        chat.addPendingAttachment(
          OxChatAttachment(
            id: 'first-page',
            name: 'verse.txt',
            kind: OxAttachmentKind.file,
            sizeLabel: '1 KB',
            path: file.path,
            mime: 'text/plain',
          ),
        );
      }
      for (final prompt in ['第一节', '之后才出现的问题']) {
        expect(await chat.sendMessageWithActiveConfig(prompt), isTrue);
        await _settle(chat, '服务端回执 ${prompt == "第一节" ? 1 : 2}');
      }
      final first = chat.messages[1];
      chat.saveDraft('原会话未发出的草稿');
      chat.addPendingAttachment(
        const OxChatAttachment(
          id: 'later',
          name: '待发草稿附件',
          kind: OxAttachmentKind.file,
          sizeLabel: '1 KB',
        ),
      );
      expect(await chat.regenerateMessage(first.id), isTrue);
      await _settle(chat, '服务端回执 3');
      expect(calls, hasLength(3));
      expect(chat.activeSessionId, isNot(original));
      expect(chat.messages.map((m) => m.text), ['第一节', '服务端回执 3']);
      expect(first.text, '服务端回执 1');
      expect(chat.messagesOf(original).last.text, '服务端回执 2');
      final payload = jsonEncode(calls.last.body);
      expect(payload, contains('第一节'));
      expect(payload, isNot(contains('之后才出现的问题')));
      expect(payload, isNot(contains('服务端回执 1')));
      if (bridge) {
        expect(sessions, 2);
        expect(calls[0].path, calls[1].path);
        expect(calls.last.path, isNot(calls[0].path));
      }
      if (!bridge) expect(payload, contains('原问题的附页'));
      expect(payload, isNot(contains('待发草稿附件')));
      int activityCount(OxChatRuntimeController rt) {
        final counted = <(String, String)>{};
        return rt.sessions
            .expand((s) => rt.uniqueActivityOf(s.id, counted))
            .length;
      }

      expect(activityCount(chat), 5);
      final fork = chat.activeSessionId;
      final regenerated = chat.messages.last;
      if (bridge) {
        expect(first.toolChain.single.outputSummary, '记录 1');
        expect(regenerated.toolChain.single.outputSummary, '记录 3');
      } else {
        expect(first.thinkingText, '阅读 1');
        expect(regenerated.thinkingText, '阅读 3');
      }
      var versions = chat.replyVersions(regenerated.id);
      expect(versions.map((v) => v.text), ['服务端回执 1', '服务端回执 3']);
      expect(versions.where((v) => v.selected).single.sessionId, fork);
      expect(
        chat.selectReplyVersion(fork, regenerated.id, versions.first),
        isTrue,
      );
      expect(chat.activeSessionId, original);
      expect(chat.currentDraft, '原会话未发出的草稿');
      expect(chat.pendingAttachments.single.id, 'later');
      expect(chat.highlightedMessageId, first.id);
      expect(
        chat.selectReplyVersion(fork, regenerated.id, versions.last),
        isFalse,
      );
      final cold = OxChatRuntimeController(
        appProviders: providers,
        seedInitialDemo: false,
      );
      addTearDown(cold.dispose);
      versions = cold.replyVersions(first.id);
      expect(versions.map((v) => v.text), ['服务端回执 1', '服务端回执 3']);
      expect(
        cold.selectReplyVersion(original, first.id, versions.last),
        isTrue,
      );
      expect(cold.messages.last.id, regenerated.id);
      expect(cold.messages.last.text, '服务端回执 3');
      if (bridge) {
        expect(cold.messages.last.toolChain.single.outputSummary, '记录 3');
      } else {
        expect(cold.messages.last.thinkingText, '阅读 3');
      }
      expect(cold.pendingAttachments, isEmpty);
      expect(cold.messages.first.id, isNot(chat.messages.first.id));
      expect(await cold.sendMessageWithActiveConfig('只在分支续聊'), isTrue);
      await _settle(cold, '服务端回执 4');
      expect(jsonEncode(calls.last.body), isNot(contains('之后才出现的问题')));
      if (bridge) expect(calls.last.path, calls[2].path);
      expect(await cold.regenerateMessage(regenerated.id), isTrue);
      await _settle(cold, '服务端回执 5');
      final sibling = cold.activeSessionId;
      final latest = cold.messages.last;
      expect(cold.replyVersions(latest.id).map((v) => v.text), [
        '服务端回执 1',
        '服务端回执 3',
        '服务端回执 5',
      ]);
      expect(jsonEncode(calls.last.body), isNot(contains('只在分支续聊')));
      expect(activityCount(cold), 8);
      cold.deleteSession(original);
      expect(activityCount(cold), 5);
      final remaining = cold.replyVersions(latest.id);
      expect(remaining.map((v) => v.text), ['服务端回执 3', '服务端回执 5']);
      expect(
        cold.selectReplyVersion(sibling, latest.id, remaining.first),
        isTrue,
      );
      expect(cold.messages.last.text, '服务端回执 4');
      cold.updateActiveSessionBinding(agentId: 'archivist');
      expect(cold.replyVersions(regenerated.id), hasLength(1));
    });
  }
  test('缺少原提问或模型时保留当前会话和草稿', () async {
    final chat = OxChatRuntimeController(seedInitialDemo: false);
    addTearDown(chat.dispose);
    final owner = chat.activeSessionId;
    chat.messages.add(
      OxChatMessage(id: 'r', isUser: false, text: '留存的回复', turnId: 'q'),
    );
    expect(await chat.regenerateMessage('r'), isFalse);
    expect(chat.lastErrorMessage, contains('原始提问'));
    chat.messages.insert(0, OxChatMessage(id: 'q', isUser: true, text: '原始问题'));
    chat.saveDraft('未发送');
    expect(await chat.regenerateMessage('r'), isFalse);
    expect(chat.sessions, hasLength(1));
    expect(chat.activeSessionId, owner);
    expect(chat.currentDraft, '未发送');
    expect(chat.messages.last.text, '留存的回复');
    expect(chat.lastErrorMessage, isNotEmpty);
    chat.messages.first.attachments.add(
      const OxChatAttachment(
        id: 'note',
        name: '已移除的附件',
        kind: OxAttachmentKind.file,
        sizeLabel: '1 KB',
      ),
    );
    expect(await chat.regenerateMessage('r'), isFalse);
    expect(chat.lastErrorMessage, contains('附件已不可读取'));
    expect(chat.sessions, hasLength(1));
    expect(chat.currentDraft, '未发送');
  });
}
