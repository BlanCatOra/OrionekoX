import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/chat_features/ox_chat_transcript_import.dart';

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('pi_history_'));
  tearDown(() => dir.deleteSync(recursive: true));
  final header = {
    'version': 3,
    'type': 'session',
    'id': 'oxs_session',
    'cwd': '/workspace',
  };
  Map row(String id, String? parent, String role, Object text) => {
    'type': 'message',
    'id': id,
    'parentId': parent,
    'message': {'role': role, 'content': text, 'timestamp': 1000},
  };
  Future<OxImportedTranscript> read(
    List<Map> events, {
    String name = 'picked',
  }) async {
    final file = File('${dir.path}/$name')
      ..writeAsStringSync(events.map(jsonEncode).join('\n'));
    return OxImportedTranscript.readFile(file.path);
  }

  test('从 Android 临时文件读取 Pi 当前分支，保留已编辑的用户与助手正文', () async {
    final events = [
      header,
      row('system', null, 'system', 'Prompt'),
      row('u', 'system', 'user', 'Old name'),
      row('abandoned', 'u', 'assistant', 'Other branch'),
      row('tools', 'u', 'toolResult', [
        {'type': 'text', 'text': 'Tool output'},
      ]),
      row('answer', 'tools', 'assistant', [
        {'type': 'thinking', 'thinking': 'Private notes'},
        {'type': 'text', 'text': '猫'},
        {'type': 'toolCall', 'name': 'write'},
        {'type': 'text', 'text': '回来了'},
      ]),
      {
        'type': 'context_edit',
        'id': 'edit',
        'parentId': 'answer',
        'targetId': 'u',
        'replacement': {'content': 'New name'},
      },
      {
        'type': 'session_info',
        'id': 'name',
        'parentId': 'edit',
        'name': 'Reading',
      },
    ];
    final result = await read(events);
    expect(result.title, 'Reading');
    expect(result.rows.map((r) => r.text), ['New name', '猫回来了']);
    expect(result.rows.map((r) => r.timestampMs), [1000, 1000]);
    expect(result.rows.last.author, 'Pi');
    final again = await read([
      ...events,
      {'type': 'label', 'id': 'tag', 'parentId': 'name', 'targetId': 'answer'},
    ]);
    expect(again.digest, result.digest);
    final branch = await read([
      ...events,
      row('new', 'u', 'assistant', 'Next branch'),
    ]);
    expect(branch.rows.map((r) => r.text), ['Old name', 'Next branch']);
    expect(branch.digest, isNot(result.digest));
    final erased = await read([
      ...events,
      {
        'type': 'context_edit',
        'id': 'remove',
        'parentId': 'name',
        'targetId': 'u',
        'replacement': null,
      },
    ]);
    expect(erased.rows.map((r) => r.text), ['猫回来了']);
  });

  test('Pi v1 保留线性顺序，损坏的父链与未知版本提示重新选择文件', () async {
    final old = await read([
      {'type': 'session', 'id': 'legacy'},
      {
        'type': 'message',
        'message': {'role': 'user', 'content': '旧消息'},
      },
      {
        'type': 'message',
        'message': {
          'role': 'assistant',
          'content': [
            {'type': 'text', 'text': '旧回复'},
          ],
        },
      },
    ], name: 'history.jsonl');
    expect(old.rows.map((r) => r.text), ['旧消息', '旧回复']);
    for (final events in [
      [header, row('one', 'unknown', 'user', 'unsent')],
      [
        header,
        row('one', null, 'user', 'one'),
        row('one', 'one', 'user', 'duplicate'),
      ],
      [
        {...header, 'version': 4},
      ],
    ]) {
      await expectLater(read(events), throwsFormatException);
    }
  });
}
