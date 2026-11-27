import 'dart:io';

import 'package:flutter/services.dart';

import 'ox_bge_package.dart';

class OxBgePlatform {
  static Future<({String? soc, String? tier})> deviceInfo() async {
    if (Platform.isAndroid) {
      try {
        final data = await const MethodChannel('orionekox/embedding-device')
            .invokeMapMethod<String, dynamic>('profile');
        return (soc: data?['soc'] as String?, tier: data?['tier'] as String?);
      } on MissingPluginException {
        // Older Android builds can still report the CPU runtime and ABI.
      } on PlatformException {
        // The native profile is optional.
      }
    }
    return (soc: null, tier: null);
  }

  static Future<bool> importArchive(
    OxBgePackage package,
    OxBgeInstall operation,
    void Function(int, int) progress,
  ) async {
    String? path;
    try {
      if (Platform.isAndroid) {
        path = await const MethodChannel('orionekox/file_picker')
            .invokeMethod<String>('pickEmbeddingArchive');
      } else if (Platform.isLinux) {
        final result = await Process.run('zenity', [
          '--file-selection',
          '--file-filter=ZIP | *.zip',
          '--title=选择 BGE 模型 ZIP',
        ]);
        if (result.exitCode == 1) return false;
        if (result.exitCode != 0) throw const FormatException('无法打开系统文件选择器。');
        path = result.stdout.toString().replaceFirst(RegExp(r'\r?\n$'), '');
      } else {
        throw const FormatException('此平台尚未提供本地模型选择器。');
      }
      if (path == null || path.isEmpty || operation.cancelled) return false;
      await package.installInWorker(
        archivePath: path,
        operation: operation,
        progress: progress,
      );
      return true;
    } on MissingPluginException {
      throw const FormatException('当前应用未提供模型文件选择器。');
    } on PlatformException catch (e) {
      throw FormatException(e.message ?? '无法读取所选 ZIP。');
    } on ProcessException {
      throw const FormatException('无法打开系统文件选择器。');
    } finally {
      if (Platform.isAndroid && path != null && path.isNotEmpty) {
        try {
          await File(path).delete();
        } on FileSystemException {
          // Android returns an application-owned cache copy.
        }
      }
    }
  }
}
