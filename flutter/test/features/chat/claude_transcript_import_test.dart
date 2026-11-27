import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/chat_features/ox_chat_transcript_import.dart';

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('ox_claude_import_'));
  tearDown(() => dir.deleteSync(recursive: true));
  String id(int index) =>
      '00000000-0000-4000-8000-${index.toString().padLeft(12, '0')}';
  Map node(int index, int? parent, String type, [Object? content]) => {
    'type': type,
    'uuid': id(index),
    'parentUuid': parent == null ? null : id(parent),
    'sessionId': id(0),
    'isSidechain': false,
    'timestamp': '2025-06-01T00:00:00Z',
    if (content != null) 'message': {'role': type, 'content': content},
  };
  Future<OxImportedTranscript> read(List<Map> records) async {
    final copy = File('${dir.path}/document')
      ..writeAsStringSync(records.map(jsonEncode).join('\n'));
    return OxImportedTranscript.readFile(copy.path);
  }

  test('按主分支导入，略过另一分支、请求副本、工具结果与思考', () async {
    final records = [
      {'type': 'queue-operation', 'operation': 'enqueue'},
      node(1, null, 'user', '原问题'),
      node(2, 1, 'assistant', [
        {'type': 'text', 'text': '另一分支'},
      ]),
      node(3, 1, 'attachment'),
      node(4, 3, 'assistant', [
        {
          'type': 'tool_use',
          'input': {'value': '参数'},
        },
      ]),
      node(5, 4, 'user', [
        {'type': 'tool_result', 'content': '工具数据'},
      ]),
      node(6, 5, 'user', '系统插入')..['isMeta'] = true,
      {
        'type': 'api-request-blob',
        'message': {'role': 'user', 'content': '隐藏请求副本'},
      },
      node(7, 6, 'assistant', [
        {'type': 'thinking', 'thinking': '思考'},
        {'type': 'text', 'text': '第一行\n'},
        {'type': 'text', 'text': '第二行'},
      ]),
      node(8, 7, 'assistant', '子 Agent 内容')..['isSidechain'] = true,
      {'type': 'custom-title', 'sessionId': id(0), 'customTitle': '会话名'},
    ];
    final result = await read(records);
    expect(result.title, '会话名');
    expect(result.rows.map((r) => r.text), ['原问题', '第一行\n第二行']);
    expect(result.rows.last.author, 'Claude Code');
    expect(
      result.rows.first.timestampMs,
      DateTime.utc(2025, 6).millisecondsSinceEpoch,
    );
    expect(
      (await read([
        ...records,
        {'type': 'cost-state', 'sessionId': id(0)},
      ])).digest,
      result.digest,
    );
    expect(
      (await read([...records, node(9, 7, 'user', '新问题')])).digest,
      isNot(result.digest),
    );
  });

  test('首条长消息经 Android 临时文件也能识别', () async {
    final long = '文' * 5000;
    final doc = await read([
      {'parentUuid': null, ...node(1, null, 'user', long)},
      node(2, 1, 'assistant', '收到'),
    ]);
    expect(doc.rows.first.text, long);
  });

  test('混入另一会话或当前分支父节点丢失时停止导入', () async {
    await expectLater(
      read([
        node(1, null, 'user', 'A'),
        node(2, 1, 'assistant', 'B')..['sessionId'] = id(7),
      ]),
      throwsFormatException,
    );
    await expectLater(read([node(1, 2, 'user', 'A')]), throwsFormatException);
    await expectLater(read([node(1, 1, 'user', 'A')]), throwsFormatException);
  });
}
