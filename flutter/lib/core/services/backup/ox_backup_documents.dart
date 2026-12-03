import 'dart:io';

import 'package:flutter/services.dart';
import 'package:orionekox/core/services/ox_linux_document_writer.dart';

typedef OxSavedBackup = ({String name, String? path});

/// 通过系统选择器交接完整的 .oxbak 文件。
abstract final class OxBackupDocuments {
  static const _channel = MethodChannel('orionekox/file_picker');

  static Future<String?> _desktopPath({required bool save}) async {
    const extensions = ['oxbak', 'json'];
    if (save) {
      return _channel.invokeMethod<String>('saveFile', {
        'extensions': extensions,
        'suggestedName': 'orionekox.oxbak',
      });
    }
    final paths = await _channel.invokeListMethod<String>('pickFiles', {
      'extensions': extensions,
      'allowMultiple': false,
    });
    return paths?.firstOrNull;
  }

  static Future<bool> save(String raw) async => (await saveNamed(raw)) != null;

  static Future<String?> saveNamed(String raw) async => (await saveWithLocation(raw))?.name;

  static Future<OxSavedBackup?> saveWithLocation(String raw) async {
    if (Platform.isAndroid) {
      final result = await _channel.invokeMethod<Object?>('saveOxBackup', {
        'contents': raw,
        'returnDisplayName': true,
      });
      if (result is String) return (name: result, path: null);
      return result == true ? (name: '', path: null) : null;
    }
    if (!Platform.isLinux && !Platform.isWindows) {
      throw const FileSystemException('当前平台无法打开文件选择器');
    }
    final path = await _desktopPath(save: true);
    if (path == null || path.isEmpty) return null;
    final target = File(path);
    final staging = await target.parent.createTemp('.oxbak-');
    try {
      final prepared = File('${staging.path}/snapshot');
      await prepared.writeAsString(raw, flush: true);
      await OxLinuxDocumentWriter.commitPrepared(target.path, prepared.path);
      return (name: target.uri.pathSegments.last, path: target.absolute.path);
    } finally {
      await staging.delete(recursive: true);
    }
  }

  static Future<String?> open() async {
    final path = Platform.isAndroid
        ? await _channel.invokeMethod<String>('openOxBackup')
        : (Platform.isLinux || Platform.isWindows)
        ? await _desktopPath(save: false)
        : throw const FileSystemException('当前平台无法打开文件选择器');
    if (path == null || path.isEmpty) return null;
    final document = File(path);
    try {
      return await document.readAsString();
    } finally {
      if (Platform.isAndroid) await document.delete();
    }
  }
}
