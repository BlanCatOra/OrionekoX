import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:orionekox/core/design_tokens/ox_skin_importer.dart';
import 'package:orionekox/core/services/ox_file_picker_service.dart';
import 'package:orionekox/core/services/ox_linux_document_writer.dart';
import 'package:orionekox/core/services/settings/ox_legacy_theme_archive.dart';
import 'package:orionekox/core/services/settings/ox_skin_transfer.dart';

typedef OxSkinImportFile = ({String json, OxLegacyThemeArchive? package});

abstract final class OxSkinDocuments {
  static const _channel = MethodChannel('orionekox/file_picker');

  static Future<String?> open([OxFilePickerService? picker]) async =>
      (await _open(picker, allowPackage: false))?.json;

  static Future<OxSkinImportFile?> openFile([OxFilePickerService? picker]) =>
      _open(picker, allowPackage: true);

  static Future<OxSkinImportFile?> _open(
    OxFilePickerService? picker, {
    required bool allowPackage,
  }) async {
    File? copy;
    Future<void> Function()? release;
    try {
      final String? path;
      var limit = OxSkinTransfer.maxFileBytes;
      if (picker != null) {
        final result = await picker.pickFiles(allowMultiple: false);
        if (result.outcome == OxPickOutcome.cancelled &&
            result.message == null) {
          return null;
        }
        if (result.outcome != OxPickOutcome.selected ||
            result.files.length != 1) {
          throw OxSkinImportException(result.message ?? '未能读取所选文件');
        }
        final selected = result.files.single;
        path = selected.path;
        release = selected.releaseAfterRead;
        limit = OxSkinTransfer.maxTextBytes;
      } else if (Platform.isAndroid) {
        path = await _channel.invokeMethod<String>('openThemeJson');
        if (path != null) copy = File(path);
      } else {
        final paths = await _channel.invokeListMethod<String>('pickFiles', {
          'allowMultiple': false,
          'extensions': ['json', if (allowPackage) 'oxtheme'],
        });
        path = paths?.firstOrNull;
      }
      if (path == null) return null;
      final file = File(path);
      if (await FileSystemEntity.type(path) != FileSystemEntityType.file) {
        throw const OxSkinImportException('所选主题文件不可读取。');
      }
      if (await file.length() > limit) {
        throw const OxSkinImportException('主题文件超过读取上限。');
      }
      final input = BytesBuilder(copy: false);
      await for (final block in file.openRead(0, limit + 1)) {
        if (input.length + block.length > limit) {
          throw const OxSkinImportException('主题文件超过读取上限。');
        }
        input.add(block);
      }
      final bytes = input.takeBytes();
      if (bytes.length >= 4 && bytes[0] == 0x50 && bytes[1] == 0x4b) {
        if (!allowPackage) {
          throw const OxSkinImportException('请选择 JSON 文件。');
        }
        final package = await Isolate.run(
          () => oxReadLegacyThemeArchive(bytes),
        );
        return (json: package.json, package: package);
      }
      return (json: utf8.decode(bytes), package: null);
    } on FormatException {
      throw const OxSkinImportException('请选择 UTF-8 编码的 JSON 文件或 .oxtheme 主题包。');
    } on FileSystemException {
      throw const OxSkinImportException('无法读取主题文件，请重新选择');
    } on MissingPluginException {
      throw const OxSkinImportException('此平台暂不支持系统文件选择器。');
    } on PlatformException catch (error) {
      throw OxSkinImportException(error.message ?? '无法打开主题文件');
    } finally {
      await release?.call();
      if (copy != null && await copy.exists()) await copy.delete();
    }
  }

  static Future<bool> save(OxSkinExport document) async {
    try {
      if (Platform.isAndroid) {
        return await _channel.invokeMethod<bool>('saveThemeJson', {
              'contents': document.json,
            }) ??
            false;
      }
      final path = await _channel.invokeMethod<String>('saveFile', {
        'suggestedName': 'orionekox-theme.json',
        'extensions': ['json'],
      });
      if (path == null || path.isEmpty) return false;
      final target = File(path);
      final temporary = await target.parent.createTemp('.ox-theme-');
      try {
        final staged = File('${temporary.path}${Platform.pathSeparator}theme');
        await staged.writeAsString(document.json, flush: true);
        await OxLinuxDocumentWriter.commitPrepared(target.path, staged.path);
      } finally {
        if (await temporary.exists()) await temporary.delete(recursive: true);
      }
      return true;
    } on FileSystemException {
      throw const OxSkinImportException('主题文件未保存，请检查目标目录。');
    } on MissingPluginException {
      throw const OxSkinImportException('此平台暂不支持保存主题文件。');
    } on PlatformException catch (error) {
      throw OxSkinImportException(error.message ?? '无法保存主题文件');
    }
  }
}
