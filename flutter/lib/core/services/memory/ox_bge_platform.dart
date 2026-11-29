import 'dart:io';

import 'package:flutter/services.dart';

import '../ox_file_picker_service.dart';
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

  static Future<String?> importArchive(
    OxBgePackage package,
    OxBgeInstall operation,
    void Function(int, int) progress, {
    bool custom = false,
  }) async {
    String? path;
    try {
      if (Platform.isAndroid) {
        final method = !custom && package.modelId == OxBgePackage.graniteModel
            ? 'pickGraniteEmbeddingArchive'
            : 'pickEmbeddingArchive';
        path = await const MethodChannel('orionekox/file_picker')
            .invokeMethod<String>(method);
      } else if (Platform.isLinux) {
        path = await OxFilePickerService.pickDesktopArchive();
      } else {
        throw const FormatException('此平台尚未提供本地模型选择器。');
      }
      if (path == null || path.isEmpty || operation.cancelled) return null;
      return await package.installInWorker(
        archivePath: path,
        custom: custom,
        operation: operation,
        progress: progress,
      );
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
