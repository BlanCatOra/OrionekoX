import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:orionekox/core/design_tokens/ox_skin_importer.dart';
import 'package:orionekox/core/services/ox_file_picker_service.dart';
import 'package:orionekox/core/services/ox_linux_document_writer.dart';
import 'package:orionekox/core/services/settings/ox_skin_transfer.dart';

abstract final class OxSkinDocuments {
  static const _channel = MethodChannel('orionekox/file_picker');

  static Future<String?> open([OxFilePickerService? picker]) async {
    File? copy;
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
        path = result.files.single.path;
        limit = OxSkinTransfer.maxTextBytes;
      } else if (Platform.isAndroid) {
        path = await _channel.invokeMethod<String>('openThemeJson');
        if (path != null) copy = File(path);
      } else {
        final paths = await _channel.invokeListMethod<String>('pickFiles', {
          'allowMultiple': false,
          'extensions': ['json'],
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
      var length = 0;
      final stream = file.openRead(0, limit + 1).map((block) {
        length += block.length;
        if (length > limit) throw const OxSkinImportException('主题文件超过读取上限。');
        return block;
      });
      return await utf8.decoder.bind(stream).join();
    } on FormatException {
      throw const OxSkinImportException('请选择 UTF-8 编码的 JSON 文件');
    } on FileSystemException {
      throw const OxSkinImportException('无法读取主题文件，请重新选择');
    } on MissingPluginException {
      throw const OxSkinImportException('此平台暂不支持系统文件选择器。');
    } on PlatformException catch (error) {
      throw OxSkinImportException(error.message ?? '无法打开主题文件');
    } finally {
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
