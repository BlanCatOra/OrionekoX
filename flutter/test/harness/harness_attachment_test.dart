import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/harness/harness_attachment.dart';
import 'package:orionekox/core/services/harness/harness_event_row.dart';
import 'package:orionekox/core/services/harness/harness_types.dart';

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('ox_harness_attachment_');
  });

  tearDown(() async {
    if (await tempDir.exists()) await tempDir.delete(recursive: true);
  });

  Future<File> writeFile(String name, String content) async {
    final file = File('${tempDir.path}${Platform.pathSeparator}$name');
    await file.writeAsString(content);
    return file;
  }

  group('附件清单', () {
    test('按内容与归属生成稳定标识', () async {
      final file = await writeFile('note.txt', '内容');
      final first = await OxHarnessAttachment.describe(
        owner: 'chat-1',
        messageId: 'm1',
        filePath: file.path,
        displayName: 'note.txt',
        kind: 'file',
      );
      final second = await OxHarnessAttachment.describe(
        owner: 'chat-1',
        messageId: 'm1',
        filePath: file.path,
        displayName: 'note.txt',
        kind: 'file',
      );
      expect(first.id, second.id);
      expect(first.sha256, second.sha256);
      expect(first.id, matches(RegExp(r'^[a-f0-9]{64}$')));
      expect(first.source,
          OxHarnessAttachment.sourceOf('chat-1', 'm1'));
      expect(first.bytes, utf8.encode('内容').length);
      expect(first.mime, 'application/octet-stream');
    });

    test('同一内容在不同对话里标识不同', () async {
      final file = await writeFile('note.txt', '内容');
      final inChat1 = await OxHarnessAttachment.describe(
        owner: 'chat-1',
        messageId: 'm1',
        filePath: file.path,
        displayName: 'note.txt',
        kind: 'file',
      );
      final inChat2 = await OxHarnessAttachment.describe(
        owner: 'chat-2',
        messageId: 'm1',
        filePath: file.path,
        displayName: 'note.txt',
        kind: 'file',
      );
      expect(inChat1.id, isNot(inChat2.id));
      expect(inChat1.source, isNot(inChat2.source));
    });

    test('图片按扩展名推断格式', () async {
      final file = await writeFile('shot.png', 'png-bytes');
      final attachment = await OxHarnessAttachment.describe(
        owner: 'chat-1',
        messageId: 'm1',
        filePath: file.path,
        displayName: 'shot.png',
        kind: 'image',
      );
      expect(attachment.mime, 'image/png');
      expect(attachment.kind, 'image');
    });

    test('缺少归属或消息标识时拒绝', () async {
      final file = await writeFile('note.txt', '内容');
      expect(
        () => OxHarnessAttachment.describe(
          owner: '',
          messageId: 'm1',
          filePath: file.path,
          displayName: 'note.txt',
          kind: 'file',
        ),
        throwsA(isA<OxHarnessException>()),
      );
      expect(
        () => OxHarnessAttachment.describe(
          owner: 'chat-1',
          messageId: '',
          filePath: file.path,
          displayName: 'note.txt',
          kind: 'file',
        ),
        throwsA(isA<OxHarnessException>()),
      );
    });

    test('本地副本不存在时拒绝', () async {
      expect(
        () => OxHarnessAttachment.describe(
          owner: 'chat-1',
          messageId: 'm1',
          filePath: '${tempDir.path}${Platform.pathSeparator}missing.txt',
          displayName: 'missing.txt',
          kind: 'file',
        ),
        throwsA(isA<OxHarnessException>()),
      );
    });

    test('空文件被拒绝', () async {
      final file = await writeFile('empty.txt', '');
      expect(
        () => OxHarnessAttachment.describe(
          owner: 'chat-1',
          messageId: 'm1',
          filePath: file.path,
          displayName: 'empty.txt',
          kind: 'file',
        ),
        throwsA(isA<OxHarnessException>()),
      );
    });

    test('超过图片上限时拒绝', () async {
      final file = await writeFile('big.png', 'x');
      expect(
        () => OxHarnessAttachment.describe(
          owner: 'chat-1',
          messageId: 'm1',
          filePath: file.path,
          displayName: 'big.png',
          kind: 'image',
          knownBytes: OxHarnessAttachment.imageLimit + 1,
        ),
        throwsA(isA<OxHarnessException>()),
      );
    });

    test('名称中的路径分隔符与控制字符被替换', () async {
      final file = await writeFile('note.txt', '内容');
      final attachment = await OxHarnessAttachment.describe(
        owner: 'chat-1',
        messageId: 'm1',
        filePath: file.path,
        displayName: 'a/b\\c:d*e?.txt',
        kind: 'file',
      );
      expect(attachment.name, 'a_b_c_d_e_.txt');
    });

    test('名称过长时拒绝', () async {
      final file = await writeFile('note.txt', '内容');
      final longName = '${'名' * 2000}.txt';
      expect(
        () => OxHarnessAttachment.describe(
          owner: 'chat-1',
          messageId: 'm1',
          filePath: file.path,
          displayName: longName,
          kind: 'file',
        ),
        throwsA(isA<OxHarnessException>()),
      );
    });

    test('格式标识含控制字符时拒绝', () async {
      final file = await writeFile('note.txt', '内容');
      expect(
        () => OxHarnessAttachment.describe(
          owner: 'chat-1',
          messageId: 'm1',
          filePath: file.path,
          displayName: 'note.txt',
          kind: 'file',
          mime: 'text/\u0001plain',
        ),
        throwsA(isA<OxHarnessException>()),
      );
    });

    test('已知摘要与字节数可跳过重复读盘', () async {
      final file = await writeFile('note.txt', '内容');
      final known = await OxHarnessAttachment.describe(
        owner: 'chat-1',
        messageId: 'm1',
        filePath: file.path,
        displayName: 'note.txt',
        kind: 'file',
      );
      final reused = await OxHarnessAttachment.describe(
        owner: 'chat-1',
        messageId: 'm1',
        filePath: file.path,
        displayName: 'note.txt',
        kind: 'file',
        knownSha256: known.sha256,
        knownBytes: known.bytes,
      );
      expect(reused.id, known.id);
    });

    test('无效摘要记录被拒绝', () async {
      final file = await writeFile('note.txt', '内容');
      expect(
        () => OxHarnessAttachment.describe(
          owner: 'chat-1',
          messageId: 'm1',
          filePath: file.path,
          displayName: 'note.txt',
          kind: 'file',
          knownSha256: 'not-a-digest',
        ),
        throwsA(isA<OxHarnessException>()),
      );
    });
  });

  group('附件归属核对', () {
    test('消息标识不符时拒绝', () async {
      final file = await writeFile('note.txt', '内容');
      final attachment = await OxHarnessAttachment.describe(
        owner: 'chat-1',
        messageId: 'm1',
        filePath: file.path,
        displayName: 'note.txt',
        kind: 'file',
      );
      expect(
        () => attachment.verifyOwnership(owner: 'chat-1', rowId: 'm2'),
        throwsA(isA<OxHarnessException>()),
      );
    });

    test('对话归属不符时拒绝', () async {
      final file = await writeFile('note.txt', '内容');
      final attachment = await OxHarnessAttachment.describe(
        owner: 'chat-1',
        messageId: 'm1',
        filePath: file.path,
        displayName: 'note.txt',
        kind: 'file',
      );
      expect(
        () => attachment.verifyOwnership(owner: 'chat-2', rowId: 'm1'),
        throwsA(isA<OxHarnessException>()),
      );
    });

    test('归属一致时通过', () async {
      final file = await writeFile('note.txt', '内容');
      final attachment = await OxHarnessAttachment.describe(
        owner: 'chat-1',
        messageId: 'm1',
        filePath: file.path,
        displayName: 'note.txt',
        kind: 'file',
      );
      expect(
        () => attachment.verifyOwnership(owner: 'chat-1', rowId: 'm1'),
        returnsNormally,
      );
    });
  });

  group('暂存与回执', () {
    test('暂存副本内容与摘要一致，源文件不被改动', () async {
      final file = await writeFile('note.txt', '原始内容');
      final attachment = await OxHarnessAttachment.describe(
        owner: 'chat-1',
        messageId: 'm1',
        filePath: file.path,
        displayName: 'note.txt',
        kind: 'file',
      );
      final staging =
          Directory('${tempDir.path}${Platform.pathSeparator}staging');
      final staged = await attachment.stage(staging);

      expect(await staged.readAsString(), '原始内容');
      expect(await file.readAsString(), '原始内容');
      expect(staged.path, endsWith('.part'));
      await staged.delete();
    });

    test('源文件在清单生成后被改动时暂存失败', () async {
      final file = await writeFile('note.txt', '原始内容');
      final attachment = await OxHarnessAttachment.describe(
        owner: 'chat-1',
        messageId: 'm1',
        filePath: file.path,
        displayName: 'note.txt',
        kind: 'file',
      );
      await file.writeAsString('被改动的内容更长一些');

      final staging =
          Directory('${tempDir.path}${Platform.pathSeparator}staging');
      expect(
        () => attachment.stage(staging),
        throwsA(isA<OxHarnessException>()),
      );
      // 失败时不留残片。
      if (await staging.exists()) {
        final leftovers = await staging.list().toList();
        expect(leftovers, isEmpty);
      }
    });

    test('回执字段一致时通过', () async {
      final file = await writeFile('note.txt', '内容');
      final attachment = await OxHarnessAttachment.describe(
        owner: 'chat-1',
        messageId: 'm1',
        filePath: file.path,
        displayName: 'note.txt',
        kind: 'file',
      );
      expect(
        () => OxHarnessAttachment.verifyReceipt(
          attachment.toManifest(),
          attachment,
        ),
        returnsNormally,
      );
    });

    test('回执摘要不一致时拒绝', () async {
      final file = await writeFile('note.txt', '内容');
      final attachment = await OxHarnessAttachment.describe(
        owner: 'chat-1',
        messageId: 'm1',
        filePath: file.path,
        displayName: 'note.txt',
        kind: 'file',
      );
      final receipt = attachment.toManifest()..['sha256'] = '0' * 64;
      expect(
        () => OxHarnessAttachment.verifyReceipt(receipt, attachment),
        throwsA(isA<OxHarnessException>()),
      );
    });

    test('回执缺失时拒绝', () async {
      final file = await writeFile('note.txt', '内容');
      final attachment = await OxHarnessAttachment.describe(
        owner: 'chat-1',
        messageId: 'm1',
        filePath: file.path,
        displayName: 'note.txt',
        kind: 'file',
      );
      expect(
        () => OxHarnessAttachment.verifyReceipt(null, attachment),
        throwsA(isA<OxHarnessException>()),
      );
    });

    test('名称按 URL 编码，空格编码为 %20', () async {
      final file = await writeFile('note.txt', '内容');
      final attachment = await OxHarnessAttachment.describe(
        owner: 'chat-1',
        messageId: 'm1',
        filePath: file.path,
        displayName: '带 空格.txt',
        kind: 'file',
      );
      expect(attachment.encodedName, contains('%20'));
      expect(attachment.encodedName, isNot(contains('+')));
    });

    test('请求体引用只带标识', () async {
      final file = await writeFile('note.txt', '内容');
      final attachment = await OxHarnessAttachment.describe(
        owner: 'chat-1',
        messageId: 'm1',
        filePath: file.path,
        displayName: 'note.txt',
        kind: 'file',
      );
      expect(attachment.toReference(), <String, dynamic>{'id': attachment.id});
    });
  });

  group('工具事件投影', () {
    OxHarnessEvent event(Map<String, dynamic> raw) => OxHarnessEvent(raw);

    test('前缀按类型与失败状态决定', () {
      expect(OxHarnessEventRow.mark('tool_call', false), '↗');
      expect(OxHarnessEventRow.mark('tool_result', true), '✗');
      expect(OxHarnessEventRow.mark('command_output', false), '↳');
    });

    test('标题优先 name，缺失时用 type', () {
      expect(
        OxHarnessEventRow.title(event(<String, dynamic>{
          'type': 'tool_call',
          'name': 'echo',
        })),
        'echo',
      );
      expect(
        OxHarnessEventRow.title(event(<String, dynamic>{
          'type': 'command_output',
        })),
        'command_output',
      );
    });

    test('正文按事件类型取字段', () {
      expect(
        OxHarnessEventRow.body(event(<String, dynamic>{
          'type': 'tool_call',
          'arguments': '{"a":1}',
        })),
        '{"a":1}',
      );
      expect(
        OxHarnessEventRow.body(event(<String, dynamic>{
          'type': 'tool_result',
          'content': '输出',
        })),
        '输出',
      );
      final raw = <String, dynamic>{'type': 'attachment', 'url': 'u'};
      expect(
        jsonDecode(OxHarnessEventRow.body(event(raw))),
        raw,
      );
    });

    test('落盘行带前缀与标题', () {
      expect(
        OxHarnessEventRow.line(event(<String, dynamic>{
          'type': 'tool_call',
          'name': 'echo',
        })),
        '↗ tool_calling · echo',
      );
      expect(
        OxHarnessEventRow.line(event(<String, dynamic>{
          'type': 'tool_result',
          'name': 'echo',
          'is_error': true,
        })),
        '✗ tool_calling · echo',
      );
    });

    test('载荷原样保留原始事件', () {
      final raw = <String, dynamic>{
        'type': 'tool_call',
        'name': 'echo',
        'arguments': '{"a":1}',
        'session_id': 'oxs_aaaaaaaaaaaaaaaa',
        'extra': <String, dynamic>{'nested': true},
      };
      final payload = jsonDecode(
        OxHarnessEventRow.payload(event(raw)),
      ) as Map<String, dynamic>;
      expect(payload['t'], 'echo');
      expect(payload['b'], '{"a":1}');
      expect(payload['e'], isFalse);
      expect(payload['harness_event'], raw);
    });
  });
}
