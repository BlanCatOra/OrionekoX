import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/chat_features/ox_chat_transcript.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const picker = MethodChannel('orionekox/file_picker');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  test('系统文件导出全部原文，取消保留目标，文件名取自选中的会话', () async {
    final folder = await Directory.systemTemp.createTemp('ox-transcript-');
    addTearDown(() => folder.delete(recursive: true));
    final target = File('${folder.path}/existing');
    await target.writeAsString('原文件');
    String? destination;
    final choices = <MethodCall>[];
    messenger.setMockMethodCallHandler(picker, (call) async {
      if (call.method == 'commitPreparedFile') {
        expect(call.arguments['path'], target.path);
        await File(call.arguments['stagedPath'] as String).rename(target.path);
        return true;
      }
      expect(call.method, 'saveFile');
      choices.add(call);
      return destination;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(picker, null));

    final long = '校稿🪶' * 600;
    final rows = <OxTranscriptRow>[
      (
        id: 'g',
        user: false,
        authorId: 'proof',
        author: '校勘员',
        summary: false,
        sourceAuthor: null,
        timestampMs: 0,
        timestamp: '11:20',
        tokens: 0,
        text: long,
        markdown: '**开场白**',
      ),
      (
        id: 'u',
        user: true,
        authorId: '',
        author: '',
        summary: false,
        sourceAuthor: null,
        timestampMs: 0,
        timestamp: '11:21',
        tokens: 0,
        text: '尾页',
        markdown: '',
      ),
    ];
    final document = OxChatTranscript('北窗/校稿', rows);
    rows.clear();
    expect(document.preview(OxExportFormat.json).length, lessThan(690));
    expect(document.preview(OxExportFormat.json), endsWith('…'));
    expect(await document.save(OxExportFormat.json), isFalse);
    expect(await target.readAsString(), '原文件');

    destination = target.path;
    expect(await document.save(OxExportFormat.json), isTrue);
    final raw = jsonDecode(await target.readAsString());
    expect(raw['session'], '北窗/校稿');
    expect(raw['messages'][0]['text'], long);
    expect(raw['messages'][0]['cardGreeting']['name'], '校勘员');
    expect(raw['messages'][1]['text'], '尾页');
    expect(choices.last.arguments['suggestedName'], '北窗_校稿.json');
    expect(await document.save(OxExportFormat.markdown), isTrue);
    expect(choices.last.arguments['extensions'], ['md']);
    expect(
      await target.readAsString(),
      '### 校勘员 (11:20)\n**开场白**\n\n### User (11:21)\n尾页',
    );
    expect(folder.listSync(), hasLength(1));
  });
}
