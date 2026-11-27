import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/chat_features/ox_chat_transcript_import.dart';

void main() {
  const owner = '8da5a480-682f-461d-8b88-4cf0a992f0ac';
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('ox-rollout-'));
  tearDown(() => dir.deleteSync(recursive: true));

  Map record(String type, Map payload) => {
    'timestamp': '2026-01-02T03:04:05Z',
    'type': type,
    'payload': payload,
  };
  final meta = record('session_meta', {
    'id': owner,
    'base_instructions': 'internal',
  });
  Map event(String type, [Map extra = const {}]) =>
      record('event_msg', {'type': type, ...extra});
  Map item(
    String turn,
    String id,
    String type,
    List content, {
    String? phase,
  }) => event('item_completed', {
    'thread_id': owner,
    'turn_id': turn,
    'item': {'id': id, 'type': type, 'content': content, 'phase': ?phase},
  });
  Future<OxImportedTranscript> read(
    List<Map> records, {
    String fileName = 'selected.tmp',
  }) {
    final file = File('${dir.path}/$fileName')
      ..writeAsStringSync(records.map(jsonEncode).join('\r\n'));
    return OxImportedTranscript.readFile(file.path);
  }

  test('按当前轮次导入公开消息，保留时间与署名并执行回滚', () async {
    final records = [
      meta,
      record('response_item', {'role': 'developer', 'content': 'internal'}),
      event('task_started', {'turn_id': 'one'}),
      event('user_message', {'message': '重复的旧事件'}),
      item('one', 'u', 'UserMessage', [
        {'type': 'text', 'text': '卷一🌙'},
        {'type': 'image', 'url': 'private'},
      ]),
      item('one', 'p', 'AgentMessage', [
        {'type': 'Text', 'text': '进度'},
      ], phase: 'commentary'),
      item('one', 't', 'CommandExecution', [
        {'type': 'Text', 'text': 'internal'},
      ]),
      item('one', 'a', 'AgentMessage', [
        {'type': 'Text', 'text': '编目完成。'},
      ], phase: 'final_answer'),
      item('one', 'a', 'AgentMessage', [
        {'type': 'Text', 'text': '重复事件'},
      ]),
      event('task_complete', {'last_agent_message': '重复的收尾'}),
      event('task_started', {'turn_id': 'two'}),
      item('two', 'u2', 'UserMessage', [
        {'type': 'text', 'text': '已撤回'},
      ]),
      event('thread_rolled_back', {'num_turns': 1}),
      event('task_started', {'turn_id': 'three'}),
      event('user_message', {'message': '再版'}),
      event('agent_message', {'message': '已记下'}),
      event('item_completed', {
        'thread_id': 'other',
        'item': {'type': 'AgentMessage'},
      }),
    ];
    final doc = await read(records);
    expect(doc.title, '卷一🌙');
    expect(doc.rows.map((r) => r.text), ['卷一🌙', '编目完成。', '再版', '已记下']);
    expect(doc.rows.last.author, 'Codex');
    expect(
      doc.rows.first.timestampMs,
      DateTime.utc(2026, 1, 2, 3, 4, 5).millisecondsSinceEpoch,
    );
    final revised = await read([
      meta,
      event('user_message', {'message': '标题修订'}),
    ], fileName: 'different.jsonl');
    expect(revised.digest, doc.digest);
  });

  test('缺少公开事件时保留空态，破损文件不会只导入前半段', () async {
    final hidden = read([
      meta,
      record('response_item', {'role': 'user', 'content': 'internal'}),
    ]);
    await expectLater(hidden, throwsFormatException);
    final raw = File('${dir.path}/bad.jsonl')
      ..writeAsStringSync(
        '${jsonEncode(meta)}\n${jsonEncode(event('user_message', {'message': '第一行'}))}\n{',
      );
    await expectLater(
      OxImportedTranscript.readFile(raw.path),
      throwsFormatException,
    );
    await expectLater(
      read([
        meta,
        event('thread_rolled_back', {'num_turns': -1}),
      ]),
      throwsFormatException,
    );
  });
}
