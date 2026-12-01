import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show StringCharacters;
import 'package:orionekox/core/services/agents/ox_character_card_png.dart';
import 'package:orionekox/core/services/ox_linux_document_writer.dart';

abstract final class OxCharacterCardDocuments {
  static const _channel = MethodChannel('orionekox/file_picker');

  static Future<OxCharacterCardFile?> open() async {
    final String? path;
    if (Platform.isAndroid) {
      path = await _channel.invokeMethod<String>('openCharacterCard');
    } else if (Platform.isLinux || Platform.isWindows) {
      final paths = await _channel.invokeListMethod<String>('pickFiles', {
        'allowMultiple': false,
        'extensions': ['json', 'png'],
      });
      path = paths?.firstOrNull;
    } else {
      throw const FileSystemException('当前平台无法打开角色卡选择器');
    }
    if (path == null || path.isEmpty) return null;
    final file = File(path);
    try {
      final handle = await file.open();
      try {
        final length = await handle.length();
        if (length > OxCharacterCardFile.maxBytes) {
          throw const FormatException('角色卡不能超过 8 MB');
        }
        final bytes = await handle.read(length);
        if (bytes.length != length || await handle.length() != length) {
          throw const FileSystemException('角色卡在读取期间发生变动，请重新选择');
        }
        return await OxCharacterCardFile.read(bytes);
      } finally {
        await handle.close();
      }
    } finally {
      if (Platform.isAndroid && await file.exists()) await file.delete();
    }
  }

  static Future<bool> save(
    String name,
    Uint8List bytes, {
    required bool png,
  }) async {
    final extension = png ? 'png' : 'json';
    final clean = name.replaceAll(RegExp(r'[\x00-\x1f/\\:*?"<>|]'), '_').trim();
    final base = StringBuffer();
    var length = 0;
    for (final glyph in clean.characters) {
      length += utf8.encode(glyph).length;
      if (length > 240) break;
      base.write(glyph);
    }
    final fileName = '${base.isEmpty ? 'character' : base}.$extension';
    if (Platform.isAndroid) {
      return await _channel.invokeMethod<bool>('saveCharacterCard', {
            'suggestedName': fileName,
            'png': png,
            'bytes': bytes,
          }) ??
          false;
    }
    if (!Platform.isLinux && !Platform.isWindows) {
      throw const FileSystemException('当前平台无法保存角色卡');
    }
    final path = await _channel.invokeMethod<String>('saveFile', {
      'suggestedName': fileName,
      'extensions': [extension],
    });
    if (path == null || path.isEmpty) return false;
    final target = File(path);
    final temp = await target.parent.createTemp('.ox-card-');
    try {
      final prepared = File('${temp.path}/card');
      await prepared.writeAsBytes(bytes, flush: true);
      await OxLinuxDocumentWriter.commitPrepared(target.path, prepared.path);
      return true;
    } finally {
      await temp.delete(recursive: true);
    }
  }
}
