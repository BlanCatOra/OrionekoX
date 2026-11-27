import 'dart:io';

import 'package:flutter/services.dart';

abstract final class OxLinuxDocumentWriter {
  static const _channel = MethodChannel('orionekox/file_picker');

  /// 将已关闭的普通暂存文件原子移至用户选定的位置。
  /// 暂存文件可位于目标目录，或其下由当前用户独占的临时目录。
  static Future<void> commitPrepared(String path, String stagedPath) async {
    if (!Platform.isLinux) {
      await File(stagedPath).rename(path);
      return;
    }
    await _channel.invokeMethod<void>('commitPreparedFile', {
      'path': path,
      'stagedPath': stagedPath,
    });
  }

  static Future<void> write(String path, Uint8List bytes) async {
    final staging = await File(path).parent.createTemp('.ox-document-');
    try {
      final prepared = File('${staging.path}/document');
      await prepared.writeAsBytes(bytes);
      await commitPrepared(path, prepared.path);
    } finally {
      await staging.delete(recursive: true);
    }
  }
}
