import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/chat_features/ox_reply_split.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

const body = '第一句。\n```js\nprint("甲。乙？");\n```\n最后一句！';
const toolOutput = '一个结果。还有一个！';
const privateNote = '仅在这个 Agent 本地保存的备注';
String rule(String mode) =>
    '$privateNote\n```ox-waifu\n${jsonEncode({'version': 1, 'mode': mode, 'min_delay_ms': 3000, 'max_delay_ms': 3000})}\n```';

Future<void> waitFor(OxChatRuntimeController chat, bool Function() test) async {
  final reached = Completer<void>();
  void changed() {
    if (test() && !reached.isCompleted) reached.complete();
  }

  chat.addListener(changed);
  try {
    changed();
    await reached.future.timeout(const Duration(seconds: 6));
  } finally {
    chat.removeListener(changed);
  }
}

void main() {
  test('Harness 切页、工具结果、完整历史、下一任务设置和结构化输出互相独立', () async {
    final dir = await Directory.systemTemp.createTemp('split_harness_');
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final release = Completer<void>();
    addTearDown(() => dir.delete(recursive: true));
    addTearDown(() => server.close(force: true));
    var creates = 0, turns = 0;
    final wire = <({String path, Map data})>[];
    server.listen((req) async {
      final raw = await utf8.decoder.bind(req).join();
      final path = req.uri.path;
      wire.add((path: path, data: raw.isEmpty ? {} : jsonDecode(raw) as Map));
      final out = req.response..bufferOutput = false;
      if (path == '/v1/sessions') {
        creates++;
        out.statusCode = 201;
        out.headers.contentType = ContentType.json;
        out.write(
          jsonEncode({
            'ok': true,
            'session': {
              'session_id': 'oxs_${creates.toString().padLeft(16, '0')}',
            },
          }),
        );
      } else if (path.endsWith('/turns')) {
        final turn = ++turns;
        final text = turn == 3 ? '{"value":"有标点。下一句！"}' : body;
        out.headers.contentType = ContentType(
          'application',
          'x-ndjson',
          charset: 'utf-8',
        );
        if (turn == 1) {
          for (final event in [
            {
              'type': 'tool_call',
              'id': 'x',
              'name': 'read',
              'arguments': '{"name":"文。件"}',
            },
            {
              'type': 'tool_result',
              'id': 'x',
              'name': 'read',
              'content': toolOutput,
            },
            {'type': 'text', 'text': '未完成的正文。'},
          ]) {
            out.writeln(jsonEncode(event));
          }
          await out.flush();
          await release.future;
        }
        out.writeln(jsonEncode({'type': 'done', 'text': text}));
      } else {
        out.statusCode = 404;
      }
      await out.close();
    });
    final path = '${dir.path}/state.json';
    final pv = OxAppProviders(
      persistence: OxPersistenceService(filePath: path),
    );
    addTearDown(pv.dispose);
    final agent = OxAgentSummary(
      id: 'bridge',
      name: '阅读',
      systemPrompt: '朗读文章。',
      harness: 'generic',
      harnessEndpoint: 'http://127.0.0.1:${server.port}',
      harnessAuthType: 'none',
    );
    pv.upsertAgent(agent);
    pv.upsertAgent(const OxAgentSummary(id: 'other', name: '其他'));
    pv.updateReplyMode(OxReplyMode.off);
    pv.waifuStore.save(agent.id, rule('longform'), previous: null);
    final chat = OxChatRuntimeController(
      appProviders: pv,
      seedInitialDemo: false,
    );
    addTearDown(chat.dispose);
    chat.createSession('原会话', agentId: agent.id);
    final owner = chat.activeSessionId;
    final first = chat.sendMessageWithActiveConfig('读第一段');
    await waitFor(chat, () => chat.messages.lastOrNull?.text == '未完成的正文。');
    final pending = chat.messages.last;
    expect(pending.holdsStreamingText, isTrue);
    expect(pending.toolChain.single.outputSummary, toolOutput);
    pv.waifuStore.save(agent.id, rule('off'), previous: rule('longform'));
    chat.createSession('新会话', agentId: 'other');
    final other = chat.activeSessionId;
    release.complete();
    expect(await first, isTrue);
    await waitFor(chat, () => pending.deliveryState == 'sent');
    expect(chat.messagesOf(other), isEmpty);
    expect(pending.text, body);
    expect(pending.replySegments.map((s) => s.text).join(), body);
    expect(
      pending.replySegments.map((s) => s.text),
      contains('```js\nprint("甲。乙？");\n```\n'),
    );
    expect(
      pending.harnessEvents.where((e) => e['type'] == 'tool_result'),
      hasLength(1),
    );
    expect(
      pending.replySegments.any((s) => s.text.contains(toolOutput)),
      isFalse,
    );
    chat.switchSession(owner);
    final disk = OxPersistenceService(filePath: path);
    final coldPv = OxAppProviders(persistence: disk)..restoreFromDisk();
    final cold = OxChatRuntimeController(
      appProviders: coldPv,
      seedInitialDemo: false,
    );
    addTearDown(coldPv.dispose);
    addTearDown(cold.dispose);
    final restored = cold.messages.last;
    expect(
      restored.replySegments.map((s) => s.toJson()),
      pending.replySegments.map((s) => s.toJson()),
    );
    expect(restored.toolChain.single.outputSummary, toolOutput);
    expect(
      jsonDecode(
        chat.exportMessages(OxExportFormat.json),
      )['messages'][1]['text'],
      body,
    );
    expect(
      chat.exportMessages(OxExportFormat.markdown).split(body),
      hasLength(2),
    );

    // 新系统提示要求更换远端会话，桥接会实际接收持久历史原文。
    pv.upsertAgent(agent.copyWith(systemPrompt: '核对段落。'));
    expect(await chat.sendMessageWithActiveConfig('再读一段'), isTrue);
    await waitFor(chat, () => chat.messages.last.deliveryState == 'sent');
    final second = wire.where((r) => r.path.endsWith('/turns')).last.data;
    final envelope = jsonDecode(
      (second['text'] as String).split('\n').skip(1).join('\n'),
    );
    expect(
      (envelope['history'] as List)
          .where((r) => r['role'] == 'assistant')
          .map((r) => r['content']),
      [body],
    );
    expect(chat.messages.last.replySegments, isEmpty);
    pv.waifuStore.save(agent.id, rule('short'), previous: rule('off'));
    expect(await chat.sendMessageWithActiveConfig('结构化回答'), isTrue);
    await waitFor(chat, () => chat.messages.last.deliveryState == 'sent');
    expect(chat.messages.last.replySegments, isEmpty);
    expect(jsonDecode(chat.messages.last.text)['value'], '有标点。下一句！');
    final requests = jsonEncode(wire.map((r) => r.data).toList());
    expect(requests, isNot(contains(privateNote)));
    expect(requests, isNot(contains('ox-waifu')));
  });
}
