import 'dart:convert';
import 'dart:io';
import 'dart:typed_data' show BytesBuilder;

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb, visibleForTesting;
import 'package:flutter/services.dart';

import '../ox_linux_document_writer.dart';
import '../ox_persistence_service.dart';
import 'ox_attachment_bytes.dart';

abstract final class OxSharedAttachmentDocuments {
  static const _picker = MethodChannel('orionekox/file_picker');
  static const _stageName = 'ox-harness-upload-staging';
  static const _limit = 16 * 1024 * 1024;
  static const _invalidSource = FormatException('无法读取这份附件预览，请重新打开。');
  static final _previewName = RegExp(r'^ox-gui-view-[a-zA-Z0-9_-]+$');
  static final _digest = RegExp(r'^[a-f0-9]{64}$');
  static final _unsafeName = RegExp(
    r'[\x00-\x1f\x7f-\x9f\u2028\u2029\ud800-\udfff/\\]',
    unicode: true,
  );
  static final _mimeType = RegExp(
    r'^[a-z0-9][a-z0-9!#$&^_.+-]*/[a-z0-9][a-z0-9!#$&^_.+-]*$',
  );

  @visibleForTesting
  static Directory? debugLinuxApplicationDirectory;

  static bool get supported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.linux ||
          defaultTargetPlatform == TargetPlatform.windows);

  static Future<bool> save({
    required String path,
    required String name,
    required String mime,
    required int bytes,
    required String sha256,
  }) async {
    if (!supported) throw const FormatException('当前平台无法保存附件副本。');
    final trimmed = name.trim();
    if (trimmed.isEmpty ||
        trimmed == '.' ||
        trimmed == '..' ||
        name.length > 4096 ||
        _unsafeName.hasMatch(name) ||
        utf8.encode(name).length > 4096) {
      throw const FormatException('附件名称无效。');
    }
    if (bytes <= 0 || bytes > _limit) {
      throw const FormatException('附件为空或超过 16 MiB。');
    }
    if (sha256.length != 64 || !_digest.hasMatch(sha256)) {
      throw const FormatException('附件校验记录无效。');
    }

    final android = defaultTargetPlatform == TargetPlatform.android;
    try {
      final application = await _applicationDirectory(android);
      final source = await _checkedSource(path, application);
      final data = BytesBuilder(copy: false);
      final actual = await readAttachmentDigest(
        path: source.path,
        expectedBytes: bytes,
        checkSize: (size) {
          if (size < 1 || size > _limit) throw _invalidSource;
        },
        onChunk: data.add,
      );
      if (actual != sha256 ||
          !_samePath(await File(source.path).resolveSymbolicLinks(), source.path)) {
        throw const FormatException('附件已更改，请重新打开预览。');
      }
      final verified = data.takeBytes();
      if (android) {
        return await _picker.invokeMethod<bool>('saveSharedAttachment', {
              'name': name,
              'mime': _documentMime(mime),
              'bytes': verified,
            }) ??
            false;
      }
      final selected = await _picker.invokeMethod<String>('saveFile', {
        'suggestedName': name,
      });
      if (selected == null) return false;
      final destination = File(selected);
      if (!destination.isAbsolute || selected.contains('\u0000')) {
        throw const FormatException('系统未返回有效的保存位置。');
      }
      final parent = await destination.parent.resolveSymbolicLinks();
      if (_samePath(parent, source.staging) ||
          _pathKey(parent).startsWith('${_pathKey(source.staging)}${Platform.pathSeparator}')) {
        throw const FormatException('请选择附件暂存目录之外的保存位置。');
      }
      final basename = destination.uri.pathSegments.lastOrNull;
      if (basename == null ||
          basename.isEmpty ||
          basename == '.' ||
          basename == '..') {
        throw const FormatException('系统未返回有效的保存位置。');
      }
      await OxLinuxDocumentWriter.write(_join(parent, basename), verified);
      return true;
    } on PlatformException catch (error) {
      final message = error.message?.trim();
      throw FormatException(
        message == null || message.isEmpty ? '无法保存附件副本，请检查保存位置。' : message,
      );
    } on MissingPluginException {
      throw const FormatException('当前版本没有附件保存入口。');
    } on FileSystemException {
      throw const FormatException('无法保存附件副本，请核对原件和保存位置。');
    }
  }

  static String _join(String base, String name) => '$base${Platform.pathSeparator}$name';
  static String _pathKey(String value) => Platform.isWindows ? value.replaceAll('/', r'\').toLowerCase() : value;
  static bool _samePath(String a, String b) => _pathKey(a) == _pathKey(b);

  static Future<Directory> _applicationDirectory(bool android) async {
    if (android) {
      final root = await OxPersistenceService.queryNativeFilesDir();
      if (root == null || !Directory(root).isAbsolute) throw _invalidSource;
      return Directory(root);
    }
    return debugLinuxApplicationDirectory ??
        File(OxPersistenceService.resolveDefaultStatePath()).parent;
  }

  static Future<({String path, String staging})> _checkedSource(
    String path,
    Directory application,
  ) async {
    final file = File(path);
    if (!file.isAbsolute || path.contains('\u0000')) throw _invalidSource;
    final preview = file.parent;
    final name = File(preview.path).uri.pathSegments.lastOrNull;
    if (file.uri.pathSegments.lastOrNull != 'content' ||
        name == null ||
        !_previewName.hasMatch(name)) {
      throw _invalidSource;
    }
    final canonicalRoot = await application.resolveSymbolicLinks();
    final staging = _join(canonicalRoot, _stageName);
    final parent = preview.parent.path;
    if (!_samePath(parent, _join(application.path, _stageName)) && !_samePath(parent, staging)) {
      throw _invalidSource;
    }
    final expected = _join(_join(staging, name), 'content');
    if (await FileSystemEntity.type(path, followLinks: false) !=
            FileSystemEntityType.file ||
        !_samePath(await file.resolveSymbolicLinks(), expected)) {
      throw _invalidSource;
    }
    return (path: expected, staging: staging);
  }

  static String _documentMime(String mime) {
    final type = mime.split(';').first.trim().toLowerCase();
    return type.length <= 120 && _mimeType.hasMatch(type)
        ? type
        : 'application/octet-stream';
  }
}
