import 'dart:io';

import 'package:flutter/services.dart';

/// 通过系统选择器交接完整的 .oxbak 文件。
abstract final class OxBackupDocuments {
  static const _channel = MethodChannel('orionekox/file_picker');

  static Future<String?> _desktopPath({required bool save}) async {
    final result = await Process.run('zenity', [
      '--file-selection',
      if (save) ...[
        '--save',
        '--confirm-overwrite',
        '--filename=orionekox.oxbak',
      ],
      '--file-filter=OrionekoX | *.oxbak *.json',
      '--file-filter=所有文件 | *',
    ]);
    if (result.exitCode == 1) return null;
    if (result.exitCode != 0) throw const FileSystemException('无法打开系统文件选择器');
    return (result.stdout as String).replaceFirst(RegExp(r'\r?\n$'), '');
  }

  static Future<bool> save(String raw) async => (await saveNamed(raw)) != null;

  static Future<String?> saveNamed(String raw) async {
    if (Platform.isAndroid) {
      final result = await _channel.invokeMethod<Object?>('saveOxBackup', {
        'contents': raw,
        'returnDisplayName': true,
      });
      if (result is String) return result;
      return result == true ? '' : null;
    }
    if (!Platform.isLinux) throw const FileSystemException('当前平台无法打开文件选择器');
    final path = await _desktopPath(save: true);
    if (path == null || path.isEmpty) return null;
    final target = File(path);
    final staging = await target.parent.createTemp('.oxbak-');
    try {
      final prepared = File('${staging.path}/snapshot');
      await prepared.writeAsString(raw, flush: true);
      await prepared.rename(target.path);
      return target.uri.pathSegments.last;
    } finally {
      await staging.delete(recursive: true);
    }
  }

  static Future<String?> open() async {
    final path = Platform.isAndroid
        ? await _channel.invokeMethod<String>('openOxBackup')
        : Platform.isLinux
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
