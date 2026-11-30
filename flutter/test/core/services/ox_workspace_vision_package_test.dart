import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/attachments/ox_workspace_vision_package.dart';

const _files = <String, List<int>>{
  'vision_model_quantized.onnx': [3, 1, 4, 1, 5, 9],
  'text_model_quantized.onnx': [2, 7, 1, 8, 2, 8, 1, 8],
  'tokenizer.model': [1, 6, 1, 8],
};
const _timeout = Duration(seconds: 5);

void main() {
  late Directory root;
  late String installed;
  late String staging;
  late HttpServer server;
  late List<(String, String?)> requests;
  late Future<bool> Function(HttpRequest, List<int>)? respond;

  OxWorkspaceVisionPackage package() =>
      OxWorkspaceVisionPackage.forTesting(root.path, [
        for (final entry in _files.entries)
          (
            name: entry.key,
            bytes: entry.value.length,
            hash: sha256.convert(entry.value).toString(),
            url: 'http://127.0.0.1:${server.port}/${entry.key}',
          ),
      ]);

  setUp(() async {
    root = await Directory.systemTemp.createTemp('ox-vision-package-');
    installed =
        '${root.path}/models/workspace-vision/${OxWorkspaceVisionPackage.revision}';
    staging = '$installed.partial';
    requests = [];
    respond = null;
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      final name = request.uri.pathSegments.single;
      final range = request.headers.value(HttpHeaders.rangeHeader);
      requests.add((name, range));
      final bytes = _files[name]!;
      if (await respond?.call(request, bytes) ?? false) return;
      if (range == null) {
        await _send(request, bytes);
      } else {
        final from = int.parse(range.substring(6, range.length - 1));
        await _send(request, bytes.sublist(from), range: (from, bytes.length));
      }
    });
  });

  tearDown(() async {
    await server.close(force: true);
    await root.delete(recursive: true);
  });

  test('完整模型同时发布，进度使用实际写入字节数', () async {
    final model = package();
    final lastRequested = Completer<void>();
    final sendTokenizer = Completer<void>();
    respond = (request, _) async {
      if (request.uri.pathSegments.single == _files.keys.last) {
        lastRequested.complete();
        await sendTokenizer.future;
      }
      return false;
    };

    final progress = <(int, int)>[];
    final install = model.install(
      onProgress: (done, total) {
        progress.add((done, total));
      },
    );
    await lastRequested.future.timeout(_timeout);
    try {
      expect(await model.readyDirectory(), isNull);
      expect(Directory(installed).existsSync(), isFalse);
      expect(File('$staging/${_files.keys.first}').existsSync(), isTrue);
    } finally {
      sendTokenizer.complete();
    }
    expect(await install, installed);
    expect(progress, [(0, 18), (6, 18), (14, 18), (18, 18)]);
    for (final entry in _files.entries) {
      expect(File('$installed/${entry.key}').readAsBytesSync(), entry.value);
    }
    expect(
      File('$installed/verified').readAsStringSync(),
      OxWorkspaceVisionPackage.revision,
    );
    expect(await package().readyDirectory(), installed);
    expect(Directory(staging).existsSync(), isFalse);

    await package().remove();
    expect(await model.readyDirectory(), isNull);
    expect(Directory(installed).existsSync(), isFalse);
  });

  test('重新校验被替换的同大小文件，并检查版本标记', () async {
    final model = package();
    await model.install();
    expect(await model.readyDirectory(), installed);
    final name = _files.keys.first;
    final file = File('$installed/$name');
    final mtime = file.lastModifiedSync();
    await Future<void>.delayed(const Duration(milliseconds: 10));
    file.writeAsBytesSync(List.filled(_files[name]!.length, 0));
    file.setLastModifiedSync(mtime);
    expect(await model.readyDirectory(), isNull);
    expect(await package().readyDirectory(), isNull);

    file.writeAsBytesSync(_files[name]!);
    expect(await model.readyDirectory(), installed);
    File('$installed/verified')
        .writeAsStringSync('0' * OxWorkspaceVisionPackage.revision.length);
    expect(await model.readyDirectory(), isNull);
  });

  test('取消保留已写入的字节，重试从中断位置续传', () async {
    final text = _files.keys.elementAt(1);
    respond = (request, bytes) async {
      final range = request.headers.value(HttpHeaders.rangeHeader);
      if (request.uri.pathSegments.single != text || range != null) {
        return false;
      }
      request.response
        ..bufferOutput = false
        ..contentLength = bytes.length
        ..add(bytes.sublist(0, 3));
      await request.response.flush();
      return true;
    };
    final model = package();
    final receivedPrefix = Completer<void>();
    final cancellation = OxWorkspaceVisionInstallCancellation();
    final install = model.install(
      cancellation: cancellation,
      onProgress: (done, _) {
        if (done == 9) receivedPrefix.complete();
      },
    );
    final cancelled = expectLater(install, throwsA(_cancelled));
    await receivedPrefix.future.timeout(_timeout);
    cancellation.cancel();
    await cancelled.timeout(_timeout);
    expect(await model.readyDirectory(), isNull);
    expect(File('$staging/$text').lengthSync(), 3);

    expect(await package().install(), installed);
    expect(requests, [
      (_files.keys.first, null),
      (text, null),
      (text, 'bytes=3-'),
      (_files.keys.last, null),
    ]);
    expect(File('$installed/$text').readAsBytesSync(), _files[text]);
  });

  test('等待响应时可以取消，移除会清理未完成的下载', () async {
    final requested = Completer<void>();
    respond = (_, _) async {
      requested.complete();
      return true;
    };
    final model = package();
    final cancellation = OxWorkspaceVisionInstallCancellation();
    final install = model.install(cancellation: cancellation);
    final cancelled = expectLater(install, throwsA(_cancelled));
    await requested.future.timeout(_timeout);
    cancellation.cancel();
    await cancelled.timeout(_timeout);
    expect(Directory(staging).existsSync(), isTrue);
    await model.remove();
    expect(Directory(staging).existsSync(), isFalse);
  });

  test('服务器返回完整响应时从头写入', () async {
    final name = _files.keys.first;
    File('$staging/$name')
      ..createSync(recursive: true)
      ..writeAsBytesSync([0, 0]);
    respond = (request, bytes) async {
      if (request.uri.pathSegments.single != name) return false;
      await _send(request, bytes);
      return true;
    };
    expect(await package().install(), installed);
    expect(requests.first, (name, 'bytes=2-'));
    expect(File('$installed/$name').readAsBytesSync(), _files[name]);
  });

  test('拒绝错误的续传范围，下次可以完整下载', () async {
    final name = _files.keys.first;
    File('$staging/$name')
      ..createSync(recursive: true)
      ..writeAsBytesSync([0, 0]);
    respond = (request, bytes) async {
      await _send(request, bytes.sublist(1), range: (1, bytes.length));
      return true;
    };
    final model = package();
    await expectLater(
      model.install(),
      throwsA(
        isA<FormatException>().having((e) => e.message, '原因', contains('续传范围')),
      ),
    );
    expect(await model.readyDirectory(), isNull);
    expect(File('$staging/$name').existsSync(), isFalse);
    respond = null;
    expect(await model.install(), installed);
    expect(requests.take(2), [(name, 'bytes=2-'), (name, null)]);
  });

  test('拒绝大小正确但摘要错误的下载', () async {
    final name = _files.keys.first;
    respond = (request, bytes) async {
      await _send(request, List.filled(bytes.length, 0));
      return true;
    };
    final model = package();
    await expectLater(
      model.install(),
      throwsA(
        isA<FormatException>().having(
          (e) => e.message,
          '原因',
          contains('SHA-256'),
        ),
      ),
    );
    expect(await model.readyDirectory(), isNull);
    expect(File('$staging/$name').existsSync(), isFalse);
    respond = null;
    expect(await model.install(), installed);
  });

  test('同一模型目录的并发安装复用同一份下载', () async {
    final requested = Completer<void>();
    final resume = Completer<void>();
    respond = (request, _) async {
      if (request.uri.pathSegments.single == _files.keys.first) {
        requested.complete();
        await resume.future;
      }
      return false;
    };
    final first = package().install();
    await requested.future.timeout(_timeout);
    final second = package().install();
    resume.complete();
    expect(await Future.wait([first, second]), [installed, installed]);
    expect(requests, [for (final name in _files.keys) (name, null)]);
  });
}

final _cancelled = isA<FormatException>().having(
  (e) => e.message,
  '原因',
  contains('已取消图片语义模型安装'),
);

Future<void> _send(
  HttpRequest request,
  List<int> bytes, {
  (int, int)? range,
}) async {
  final response = request.response;
  if (range case (final from, final size)) {
    response.statusCode = HttpStatus.partialContent;
    response.headers.set(
      HttpHeaders.contentRangeHeader,
      'bytes $from-${size - 1}/$size',
    );
  }
  response
    ..contentLength = bytes.length
    ..add(bytes);
  await response.close();
}
