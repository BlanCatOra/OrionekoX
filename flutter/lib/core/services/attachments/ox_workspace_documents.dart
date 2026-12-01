import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data' show BytesBuilder;

import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, kIsWeb, TargetPlatform;
import 'package:flutter/services.dart';

import '../ox_linux_document_writer.dart';
import 'ox_attachment_bytes.dart';
import 'ox_workspace_store.dart';

final class OxPickedWorkspaceFile {
  const OxPickedWorkspaceFile._(this.name, {this.text, this.path, this.temporary = false});

  final String name;
  final OxWorkspaceFile? text;
  final String? path;
  final bool temporary;

  Future<void> release() async {
    if (!temporary) return;
    try {
      await File(path!).delete();
    } on FileSystemException {
      // 系统缓存会回收已关闭的选择副本。
    }
  }
}

abstract final class OxWorkspaceDocuments {
  static const _channel = MethodChannel('orionekox/file_picker');
  static const maxBytes = 16 * 1024 * 1024;

  static bool get supported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android || _desktopPicker);

  static bool get _desktopPicker =>
      const {TargetPlatform.linux, TargetPlatform.windows}.contains(defaultTargetPlatform);

  static String filename(String name) {
    if (name.trim().isEmpty ||
        name == '.' ||
        name == '..' ||
        name.contains(RegExp(r'[\x00-\x1f\x7f/\\]'))) {
      throw const FormatException('所选文件缺少有效的文件名');
    }
    return name;
  }

  static String? displayName(OxWorkspaceFile file) {
    final display = file.sourceName;
    return basename(display != null && display.trim().isNotEmpty ? display : file.path);
  }

  static String? basename(String name) {
    try {
      if (name.contains('://')) {
        final uri = Uri.tryParse(name);
        final segments = uri?.pathSegments;
        if (uri == null ||
            !uri.hasScheme ||
            segments == null ||
            segments.isEmpty) {
          return null;
        }
        name = segments.last;
      }
      return filename(name.split(RegExp(r'[/\\]')).last);
    } on FormatException {
      return null;
    }
  }

  static OxWorkspaceFile decode(String name, Uint8List bytes) {
    filename(name);
    if (bytes.length > maxBytes) throw const FormatException('文本文件超过 16 MiB');
    final kind = OxWorkspaceFileKind.fromPath(name);
    final String text;
    try {
      text = utf8.decode(bytes);
    } on FormatException {
      throw const FormatException('请选择 UTF-8 编码的文本或代码文件');
    }
    _validateText(kind, text);
    return OxWorkspaceFile(
      path: name,
      sourceName: name,
      kind: kind,
      content: text,
      utf8Bom:
          bytes.length >= 3 &&
          bytes[0] == 0xef &&
          bytes[1] == 0xbb &&
          bytes[2] == 0xbf,
    );
  }

  static void validateVersion(String name, String text, {required bool bom}) {
    filename(name);
    _validateText(OxWorkspaceFileKind.fromPath(name), text);
    if (!canEncodeUtf8(text)) {
      throw const FormatException('工作区文本含有无法保存为 UTF-8 的字符');
    }
    encode(text, bom: bom);
  }

  static final _unpairedSurrogate = RegExp(r'[\uD800-\uDFFF]', unicode: true);
  static bool canEncodeUtf8(String text) => !_unpairedSurrogate.hasMatch(text);

  static bool isTextContent(String text) =>
      !text.startsWith('%PDF-') && !_binary.hasMatch(text);

  static final _binary = RegExp(r'[\x00-\x08\x0b\x0e-\x1f\x7f]');

  static void _validateText(OxWorkspaceFileKind kind, String text) {
    if (!kind.isText || !isTextContent(text)) {
      throw const FormatException('该文件包含二进制内容，请选择 UTF-8 文本或代码');
    }
  }

  static Uint8List encode(String content, {required bool bom}) {
    if (content.length > maxBytes) throw const FormatException('文本文件超过 16 MiB');
    final bytes = utf8.encode(content);
    if (bytes.length + (bom ? 3 : 0) > maxBytes) {
      throw const FormatException('文本文件超过 16 MiB');
    }
    if (!bom) return bytes;
    return Uint8List(bytes.length + 3)
      ..setAll(0, const [0xef, 0xbb, 0xbf])
      ..setAll(3, bytes);
  }

  /// 编辑器保留原文。整份文件采用 CRLF 或 CR 时，让键盘新增的 LF 沿用它。
  static String fromEditor(String original, String edited) {
    if (original == edited || !original.contains('\r')) return edited;
    final breaks = RegExp(r'\r\n?|\n').allMatches(original).iterator;
    if (!breaks.moveNext()) return edited;
    final ending = breaks.current[0]!;
    while (breaks.moveNext()) {
      if (breaks.current[0] != ending) return edited;
    }
    return edited.replaceAll(RegExp(r'(?<!\r)\n'), ending);
  }

  static Future<OxWorkspaceFile?> open({List<String>? extensions}) async {
    if (defaultTargetPlatform == TargetPlatform.android) {
      final data = await _channel.invokeMapMethod<String, Object?>(
        'openWorkspaceText',
      );
      if (data == null) return null;
      final name = data['name'];
      final bytes = data['bytes'];
      if (name is! String || bytes is! Uint8List) {
        throw const FormatException('未能读取所选文件的名称和内容');
      }
      return decode(name, bytes);
    }
    final path = await _pickDesktop(extensions: extensions);
    return path == null ? null : _readText(File(path));
  }

  static Future<OxPickedWorkspaceFile?> pick({bool imageOnly = false}) async {
    if (defaultTargetPlatform == TargetPlatform.android) {
      final data = await _channel.invokeMapMethod<String, Object?>(
        'openWorkspaceFile',
        imageOnly ? const {'imageOnly': true} : null,
      );
      if (data == null) return null;
      final name = data['name'];
      final path = data['path'];
      final bytes = data['bytes'];
      if (name is String) {
        if (path is String && File(path).isAbsolute) {
          final picked = OxPickedWorkspaceFile._(name, path: path, temporary: true);
          try {
            filename(name);
            if (OxWorkspaceFileKind.fromPath(name).isText) {
              throw const FormatException('未能读取所选文本。');
            }
            return picked;
          } catch (_) {
            await picked.release();
            rethrow;
          }
        }
        if (bytes is Uint8List) {
          return OxPickedWorkspaceFile._(name, text: decode(name, bytes));
        }
      }
      throw const FormatException('未能读取所选文件的名称和内容。');
    }
    final path = await _pickDesktop(
      extensions: imageOnly ? const ['png', 'jpg', 'jpeg', 'webp', 'gif'] : null,
    );
    if (path == null) return null;
    final file = File(path);
    final name = filename(file.uri.pathSegments.last);
    return OxWorkspaceFileKind.fromPath(name).isText
        ? OxPickedWorkspaceFile._(name, text: await _readText(file))
        : OxPickedWorkspaceFile._(name, path: path);
  }

  static Future<String?> _pickDesktop({List<String>? extensions}) async {
    if (!_desktopPicker) {
      throw const FormatException('当前平台没有文本文件选择器');
    }
    final paths = await _channel.invokeListMethod<String>('pickFiles', {
      'allowMultiple': false,
      'extensions': ?extensions,
    });
    return paths?.firstOrNull;
  }

  static Future<OxWorkspaceFile> _readText(File file) async {
    if (await FileSystemEntity.type(file.path) != FileSystemEntityType.file) {
      throw const FormatException('请选择可读取的普通文件');
    }
    final handle = await file.open();
    try {
      final size = await handle.length();
      if (size > maxBytes) throw const FormatException('文本文件超过 16 MiB');
      final buffer = BytesBuilder(copy: false);
      while (true) {
        final chunk = await handle.read(64 * 1024);
        if (chunk.isEmpty) break;
        if (buffer.length + chunk.length > maxBytes) {
          throw const FormatException('文本文件超过 16 MiB');
        }
        buffer.add(chunk);
      }
      if (await handle.length() != size ||
          (size > 0 && buffer.length != size)) {
        throw const FormatException('文件在读取时已变化，请重新选择');
      }
      return decode(file.uri.pathSegments.last, buffer.takeBytes());
    } finally {
      await handle.close();
    }
  }

  static Future<bool> save(
    String name,
    String content, {
    required bool bom,
  }) async {
    filename(name);
    final bytes = encode(content, bom: bom);
    if (defaultTargetPlatform == TargetPlatform.android) {
      return await _channel.invokeMethod<bool>('saveWorkspaceText', {
            'name': name,
            'bytes': bytes,
          }) ??
          false;
    }
    if (!_desktopPicker) {
      throw const FormatException('当前平台没有文本文件选择器');
    }
    final path = await _channel.invokeMethod<String>('saveFile', {
      'suggestedName': name,
    });
    if (path == null) return false;
    await OxLinuxDocumentWriter.write(path, bytes);
    return true;
  }

  static Future<bool> exportOriginal(
    String name,
    OxWorkspaceOriginal source,
    File verified,
  ) async {
    filename(name);
    if (_desktopPicker && (source.fromArchive || source.imported)) {
      final path = await _channel.invokeMethod<String>('saveFile', {
        'suggestedName': name,
      });
      if (path == null) return false;
      final staging = await File(path).parent.createTemp('.ox-document-');
      try {
        final prepared = '${staging.path}/original';
        await Isolate.run(() async {
          final output = await File(prepared).open(mode: FileMode.writeOnly);
          try {
            final digest = await readAttachmentDigest(
              path: verified.path,
              expectedBytes: source.byteCount,
              checkSize: (_) {},
              onChunk: output.writeFromSync,
            );
            if (digest != source.sha256) {
              throw const FormatException('原件已更改或无法读取。');
            }
            await output.flush();
          } finally {
            await output.close();
          }
        });
        await OxLinuxDocumentWriter.commitPrepared(path, prepared);
      } finally {
        await staging.delete(recursive: true);
      }
      return true;
    }
    if (defaultTargetPlatform != TargetPlatform.android) {
      throw const FormatException('原件保存在原 Android 设备。');
    }
    return await _channel.invokeMethod<bool>('exportWorkspaceOriginal', {
      'name': name,
      'sourceAgentId': source.sourceAgentId,
      'relativePath': source.relativePath,
      'byteCount': source.byteCount,
      'modifiedAt': ?source.modifiedAt,
      'sha256': ?source.sha256,
      if (source.fromArchive) 'fromArchive': true,
      if (source.imported) 'imported': true,
    }) ?? false;
  }
}
