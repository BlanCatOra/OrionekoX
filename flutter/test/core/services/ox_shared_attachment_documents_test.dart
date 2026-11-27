import 'dart:io';

import 'package:crypto/crypto.dart' as crypto;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/attachments/ox_shared_attachment_documents.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const picker = MethodChannel('orionekox/file_picker');
  const storage = MethodChannel('orionekox/storage');
  const name = '附件副本 #1.bin';
  final original = Uint8List.fromList([0xef, 0xbb, 0xbf, 0, 0xff, 13, 10]);
  final sha = crypto.sha256.convert(original).toString();
  late Directory temporary;
  late Directory application;
  late Directory staging;
  late File source;

  setUp(() {
    temporary = Directory.systemTemp.createTempSync('ox-attachment-documents-');
    application = Directory('${temporary.path}/app')..createSync();
    staging = Directory('${application.path}/ox-harness-upload-staging')
      ..createSync();
    source = File('${staging.path}/ox-gui-view-AB123/content')
      ..createSync(recursive: true)
      ..writeAsBytesSync(original);
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    OxSharedAttachmentDocuments.debugLinuxApplicationDirectory = application;
  });
  tearDown(() {
    messenger.setMockMethodCallHandler(picker, null);
    messenger.setMockMethodCallHandler(storage, null);
    OxSharedAttachmentDocuments.debugLinuxApplicationDirectory = null;
    debugDefaultTargetPlatformOverride = null;
    temporary.deleteSync(recursive: true);
  });

  Future<bool> save({
    String? path,
    String displayName = name,
    String mime = 'application/octet-stream',
    int? bytes,
    String? digest,
  }) => OxSharedAttachmentDocuments.save(
    path: path ?? source.path,
    name: displayName,
    mime: mime,
    bytes: bytes ?? original.length,
    sha256: digest ?? sha,
  );

  Matcher message(String expected) => isA<FormatException>().having(
    (error) => error.message,
    'message',
    expected,
  );

  test('Linux 用原生选择器和原子写入保存原字节，保留预览源文件', () async {
    expect(OxSharedAttachmentDocuments.supported, isTrue);
    final folder = Directory('${temporary.path}/exports')..createSync();
    final destination = File('${folder.path}/$name');
    final alias = Link('${temporary.path}/selected')..createSync(folder.path);
    final methods = <String>[];
    String? staged;
    messenger.setMockMethodCallHandler(picker, (call) async {
      methods.add(call.method);
      switch (call.method) {
        case 'saveFile':
          expect(call.arguments, {'suggestedName': name});
          return '${alias.path}/$name';
        case 'commitPreparedFile':
          expect(call.arguments['path'], destination.path);
          final prepared = File(call.arguments['stagedPath'] as String);
          staged = prepared.parent.path;
          expect(prepared.parent.parent.path, folder.path);
          expect(prepared.readAsBytesSync(), original);
          prepared.renameSync(destination.path);
          return null;
        default:
          throw TestFailure('未知选择器操作 ${call.method}');
      }
    });

    expect(await save(), isTrue);
    expect(methods, ['saveFile', 'commitPreparedFile']);
    expect(destination.readAsBytesSync(), original);
    expect(source.readAsBytesSync(), original);
    expect(Directory(staged!).existsSync(), isFalse);
  });

  test('取消、试图覆盖预览或写入失败都保留原件', () async {
    final target = File('${temporary.path}/已有结果.bin')
      ..writeAsBytesSync([4, 5, 6]);
    final alias = Link('${temporary.path}/same-source')
      ..createSync(source.parent.path);
    String? destination;
    var commits = 0;
    String? staged;
    messenger.setMockMethodCallHandler(picker, (call) async {
      if (call.method == 'saveFile') return destination;
      expect(call.method, 'commitPreparedFile');
      commits++;
      staged = File(call.arguments['stagedPath'] as String).parent.path;
      throw PlatformException(code: 'DOCUMENT_WRITE', message: '目标文件不可写');
    });

    expect(await save(), isFalse);
    destination = '${alias.path}/content';
    await expectLater(save(), throwsA(message('请选择附件暂存目录之外的保存位置。')));
    expect(commits, 0);
    destination = target.path;
    await expectLater(save(), throwsA(message('目标文件不可写')));
    expect(commits, 1);
    expect(source.readAsBytesSync(), original);
    expect(target.readAsBytesSync(), [4, 5, 6]);
    expect(Directory(staged!).existsSync(), isFalse);
  });

  test('错误的源、摘要、文件名或大小在选择保存位置前被拦截', () async {
    final outside = File(
      '${temporary.path}/outside/ox-harness-upload-staging/ox-gui-view-AB123/content',
    )..createSync(recursive: true);
    outside.writeAsBytesSync(original);
    final unlinked = File('${staging.path}/ox-gui-view-other/file')
      ..createSync(recursive: true)
      ..writeAsBytesSync(original);
    final linkedFile = Link('${staging.path}/ox-gui-view-link/content')
      ..createSync(outside.path, recursive: true);
    final linkedParent = Link('${staging.path}/ox-gui-view-remote')
      ..createSync(outside.parent.path);
    final pickerCalls = <String>[];
    messenger.setMockMethodCallHandler(picker, (call) async {
      pickerCalls.add(call.method);
      return null;
    });

    for (final path in [
      '/',
      'relative/path',
      outside.path,
      unlinked.path,
      linkedFile.path,
      '${linkedParent.path}/content',
    ]) {
      await expectLater(save(path: path), throwsA(isA<FormatException>()));
    }
    for (final invalid in ['../文件.bin', ' .. ', '含有\n换行.bin']) {
      await expectLater(
        save(displayName: invalid),
        throwsA(message('附件名称无效。')),
      );
    }
    await expectLater(save(bytes: 0), throwsA(message('附件为空或超过 16 MiB。')));
    await expectLater(
      save(bytes: 16 * 1024 * 1024 + 1),
      throwsA(message('附件为空或超过 16 MiB。')),
    );
    await expectLater(
      save(bytes: original.length + 1),
      throwsA(isA<FormatException>()),
    );
    await expectLater(
      save(digest: 'f' * 64),
      throwsA(message('附件已更改，请重新打开预览。')),
    );
    expect(pickerCalls, isEmpty);
  });

  test('Android 用 filesDir 和 SAF 保存二进制，取消返回 false', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    expect(OxSharedAttachmentDocuments.supported, isTrue);
    var queried = 0;
    messenger.setMockMethodCallHandler(storage, (call) async {
      expect(call.method, 'getFilesDir');
      queried++;
      return application.path;
    });
    bool? answer = true;
    Object? error;
    final mimeTypes = <String>[];
    messenger.setMockMethodCallHandler(picker, (call) async {
      expect(call.method, 'saveSharedAttachment');
      expect(call.arguments['name'], name);
      expect(call.arguments['bytes'], original);
      mimeTypes.add(call.arguments['mime'] as String);
      if (error case final PlatformException issue) throw issue;
      return answer;
    });

    expect(await save(mime: 'Application/PDF; charset=utf-8'), isTrue);
    answer = null;
    expect(await save(mime: '*/*'), isFalse);
    error = PlatformException(
      code: 'SHARED_ATTACHMENT_DOCUMENT',
      message: '系统未返回保存位置，请重新选择。',
    );
    await expectLater(save(), throwsA(message('系统未返回保存位置，请重新选择。')));
    expect(mimeTypes, [
      'application/pdf',
      'application/octet-stream',
      'application/octet-stream',
    ]);
    expect(queried, 3);
    expect(source.readAsBytesSync(), original);
  });
}
