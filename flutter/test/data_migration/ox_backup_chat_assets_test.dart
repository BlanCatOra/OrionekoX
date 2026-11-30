import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/backup/ox_backup_chat_assets.dart';

String _digest(List<int> bytes) => sha256.convert(bytes).toString();
Map<String, String> _files(List<List<int>> rows) => {
  for (final bytes in rows) _digest(bytes): base64Encode(bytes),
};

Map<String, dynamic> _attachment(List<int> bytes, {String suffix = ''}) => {
  'id': 'photo$suffix',
  'name': 'survey.png',
  'kind': 'image',
  'mime': 'image/png',
  'backupFile': _digest(bytes),
  'sha256': _digest(bytes),
  'bytes': bytes.length,
  'path': '/untrusted/preview.png',
};

Map<String, dynamic> _state(List<Map> attachments) => {
  'chatMessages': {
    'survey': [
      {'id': 'first', 'attachments': attachments},
    ],
  },
};

List<Map> _attachments(Map data) =>
    (data['chatMessages']['survey'][0]['attachments'] as List).cast<Map>();

void main() {
  late Directory sandbox;
  late String statePath;
  late Directory managed;
  setUp(() {
    sandbox = Directory.systemTemp.createTempSync('ox-chat-assets-test.');
    statePath = '${sandbox.path}${Platform.pathSeparator}state.json';
    managed = Directory('$statePath.chat-attachments');
  });
  tearDown(() => sandbox.delete(recursive: true));

  test('原件按内容保存，回滚只清理本次暂存目录', () async {
    final a = utf8.encode('第一份图片内容');
    final b = utf8.encode('第二份图片内容');
    final unused = utf8.encode('未引用原件');
    final initial = _state([_attachment(a), _attachment(a, suffix: '_copy')]);
    final pack = {
      OxBackupChatAssets.key: _files([a, unused]),
    };
    final first = OxBackupChatAssets.inspect(pack);
    expect(first.count, 2);
    expect(pack.containsKey(OxBackupChatAssets.key), isFalse);
    await first.write(statePath, initial);
    final rows = _attachments(initial);
    final oldPath = rows.first['path'] as String;
    expect(rows.last['path'], oldPath);
    expect(rows.first.containsKey('backupFile'), isFalse);
    expect(rows.first['name'], 'survey.png');
    expect(rows.first['sha256'], _digest(a));
    final previous = File(oldPath);
    expect(previous.parent.parent.path, managed.path);
    expect(await previous.readAsBytes(), a);
    expect(await previous.parent.list().length, 1);

    final committed = jsonDecode(jsonEncode(initial)) as Map<String, dynamic>;
    final second = OxBackupChatAssets.inspect({
      OxBackupChatAssets.key: _files([b]),
    });
    final incoming = _attachment(b);
    final pending = _state([rows.first, Map.unmodifiable(incoming)]);
    await second.write(statePath, pending);
    final newFiles = _attachments(pending);
    final replacement = File(newFiles.last['path'] as String);
    expect(newFiles.first['path'], oldPath);
    expect(replacement.path, isNot(oldPath));
    expect(replacement.parent.path, isNot(previous.parent.path));
    expect(await replacement.readAsBytes(), b);
    expect(incoming['path'], '/untrusted/preview.png');
    expect(incoming['backupFile'], _digest(b));
    await second.rollback();
    await second.rollback();

    expect(await replacement.exists(), isFalse);
    expect(await replacement.parent.exists(), isFalse);
    expect(await previous.exists(), isTrue);
    expect(
      await File(_attachments(committed).first['path'] as String).readAsBytes(),
      a,
    );
  });

  test('所有引用验证通过后才开始写文件', () async {
    final content = utf8.encode('原件');
    final incoming = _attachment(content);
    final assets = OxBackupChatAssets.inspect({
      OxBackupChatAssets.key: _files([content]),
    });
    for (final change in [
      {'backupFile': '0' * 64},
      {'bytes': content.length + 1},
      {'sha256': '0' * 64},
    ]) {
      final state = _state([
        incoming,
        {...incoming, ...change},
      ]);
      await expectLater(assets.write(statePath, state), throwsFormatException);
      expect(_attachments(state).first['backupFile'], _digest(content));
      expect(await managed.exists(), isFalse);
    }
    final unchecked = OxBackupChatAssets.inspect({});
    await expectLater(
      unchecked.write(statePath, _state([incoming])),
      throwsFormatException,
    );
    expect(await managed.exists(), isFalse);
    await expectLater(
      assets.write(null, _state([incoming])),
      throwsA(isA<FileSystemException>()),
    );
    expect(await managed.exists(), isFalse);
    await expectLater(
      assets.write(statePath, Map.unmodifiable(_state([incoming]))),
      throwsUnsupportedError,
    );
    expect(await managed.list().isEmpty, isTrue);
  });

  test('允许空文件，拒绝错误摘要与损坏编码', () async {
    final zero = Uint8List(0);
    final content = utf8.encode('附件');
    final assets = OxBackupChatAssets.inspect({
      OxBackupChatAssets.key: _files([zero]),
    });
    final state = _state([_attachment(zero)]);
    await assets.write(statePath, state);
    expect(
      await File(_attachments(state).single['path'] as String).length(),
      0,
    );

    expect(
      () => OxBackupChatAssets.inspect({
        OxBackupChatAssets.key: {'0' * 64: base64Encode(content)},
      }),
      throwsFormatException,
    );
    const invalid = '@fixture-private-bytes@';
    expect(
      () => OxBackupChatAssets.inspect({
        OxBackupChatAssets.key: {_digest(content): invalid},
      }),
      throwsA(
        isA<FormatException>().having(
          (error) => error.toString(),
          'message',
          isNot(contains(invalid)),
        ),
      ),
    );
  });

  test('分别限制单件与所有原件总大小', () {
    const limit = 16 * 1024 * 1024;
    final one = Uint8List(limit + 1);
    expect(
      () => OxBackupChatAssets.inspect({
        OxBackupChatAssets.key: _files([one]),
      }),
      throwsFormatException,
    );
    final data = <String, String>{};
    final chunk = Uint8List(limit);
    for (var i = 0; i < 4; i++) {
      chunk[0] = i;
      data[_digest(chunk)] = base64Encode(chunk);
    }
    data[_digest(const [6])] = base64Encode(const [6]);
    expect(
      () => OxBackupChatAssets.inspect({OxBackupChatAssets.key: data}),
      throwsA(
        isA<FormatException>().having(
          (error) => error.message,
          'message',
          contains('合计最多 64 MiB'),
        ),
      ),
    );
  });

  test('目录符号链接无法用于写入，错误不包含本机路径', () async {
    final destination = await sandbox.createTemp('elsewhere-');
    await Link(managed.path).create(destination.path);
    final content = utf8.encode('待恢复附件');
    final state = _state([_attachment(content)]);
    final assets = OxBackupChatAssets.inspect({
      OxBackupChatAssets.key: _files([content]),
    });
    await expectLater(
      assets.write(statePath, state),
      throwsA(
        isA<FileSystemException>().having(
          (error) => error.toString(),
          'message',
          isNot(contains(destination.path)),
        ),
      ),
    );
    expect(await destination.list().isEmpty, isTrue);
    expect(_attachments(state).single['backupFile'], _digest(content));
    await assets.rollback();
    expect(await Link(managed.path).exists(), isTrue);
  }, skip: Platform.isWindows);
}
