import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:orionekox/core/design_tokens/ox_skin_document.dart';
import 'package:orionekox/core/design_tokens/ox_skin_importer.dart';
import 'package:orionekox/core/services/ox_wallpaper_photo.dart';

class OxSkinExport {
  const OxSkinExport(
    this.json, {
    this.imageBytes = 0,
    this.needsReselection = false,
  });
  final String json;
  final int imageBytes;
  final bool needsReselection;

  bool get canCopy => json.length <= OxSkinTransfer.maxClipboardChars;
}

/// oxskin/1 在 shell.background.image 中使用标准图片 data URI 传递原始文件。
abstract final class OxSkinTransfer {
  static const maxTextBytes = 16 * 1024 * 1024;
  static const maxClipboardChars = 128 * 1024;
  static const maxEncodedBytes = ((OxWallpaperPhoto.maxBytes + 2) ~/ 3) * 4;
  static const maxFileBytes = maxTextBytes + maxEncodedBytes;

  static Future<({String json, OxWallpaperPhoto? photo})> prepareImport(
    String raw,
  ) async {
    if (raw.length > maxFileBytes) throw const OxSkinImportException('主题文件过大。');
    final result = raw.length > 32768
        ? await Isolate.run(() => _unpack(raw))
        : _unpack(raw);
    final bytes = result.bytes;
    if (bytes == null) return (json: result.json, photo: null);
    try {
      return (
        json: result.json,
        photo: await OxWallpaperPhoto.fromTheme(bytes),
      );
    } on FormatException catch (error) {
      throw OxSkinImportException(error.message);
    }
  }

  static ({String json, Uint8List? bytes}) _unpack(String raw) {
    final sourceSize = utf8.encode(raw).length;
    if (sourceSize > maxFileBytes) throw const OxSkinImportException('主题文件过大。');
    final Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException {
      throw const OxSkinImportException('JSON 语法损坏，无法解析主题配置');
    }
    final shell =
        decoded is Map && decoded['schema'] == OxSkinDocument.schemaVersion
        ? decoded['shell']
        : null;
    final background = shell is Map ? shell['background'] : null;
    final image = background is Map ? background['image'] : null;
    if (image is! String || !image.startsWith('data:')) {
      if (sourceSize > maxTextBytes) {
        throw const OxSkinImportException('主题文本超过 16 MiB。');
      }
      return (json: raw, bytes: null);
    }
    final comma = image.indexOf(',');
    if (comma < 13 || comma > 40 || !image.startsWith(';base64,', comma - 7)) {
      throw const OxSkinImportException('主题中的壁纸编码无效。');
    }
    final encodedSize = image.length - comma - 1;
    if (encodedSize > maxEncodedBytes ||
        sourceSize - encodedSize > maxTextBytes) {
      throw const OxSkinImportException('主题中的壁纸或配置超过大小上限。');
    }
    try {
      final body = base64Decode(image.substring(comma + 1));
      final mime = OxSkinAssetAuditor.wallpaperMime(body);
      if (mime == null ||
          image.substring(5, comma - 7) != mime ||
          body.length > OxWallpaperPhoto.maxBytes) {
        throw const FormatException();
      }
      background.remove('image');
      return (json: jsonEncode(decoded), bytes: body);
    } on FormatException {
      throw const OxSkinImportException('主题中的壁纸格式或编码无效。');
    }
  }

  static Future<OxSkinExport> export(
    OxSkinDocument doc, {
    String? statePath,
    OxWallpaperPhoto? photo,
    bool pretty = true,
  }) async {
    final shell = OxSkinMerger.deepCopyMap(doc.shell);
    final bg = shell['background'];
    final oldPath = bg is Map ? bg.remove('image') : null;
    Uint8List? bytes = photo?.bytes;
    if (bytes == null && oldPath is String && oldPath.isNotEmpty) {
      try {
        bytes = await OxWallpaperPhoto.readManaged(statePath, oldPath);
      } on FormatException catch (error) {
        throw OxSkinImportException(error.message);
      }
    }
    final missing = doc.extensions['unavailableWallpaperImage'];
    final reselection =
        bytes == null &&
        ((oldPath is String && oldPath.isNotEmpty) ||
            (missing is String && missing.isNotEmpty));
    if (bg is Map && bytes == null && bg['mode'] == 'image') bg.remove('mode');
    shell.remove('fontPath');
    shell.remove('codeFontPath');
    final ext = OxSkinMerger.deepCopyMap(doc.extensions)
      ..remove('unavailableWallpaperImage')
      ..remove('unavailableFontPath')
      ..remove('unavailableCodeFontPath');
    final data = doc.copyWith(shell: shell, extensions: ext).toJson();
    final image = bytes;
    final String json;
    if (image == null) {
      json = _encode(data, null, pretty);
    } else {
      json = await Isolate.run(() => _encode(data, image, pretty));
    }
    return OxSkinExport(
      json,
      imageBytes: image?.length ?? 0,
      needsReselection: reselection,
    );
  }

  static String _encode(
    Map<String, dynamic> root,
    Uint8List? image,
    bool pretty,
  ) {
    var encodedSize = 0;
    if (image != null) {
      final mime = OxSkinAssetAuditor.wallpaperMime(image)!;
      final shell = root['shell'] as Map;
      final bg =
          shell.putIfAbsent('background', () => <String, dynamic>{}) as Map;
      final encoded = base64Encode(image);
      encodedSize = encoded.length;
      bg['mode'] = 'image';
      bg['image'] = 'data:$mime;base64,$encoded';
    }
    final json = pretty
        ? const JsonEncoder.withIndent('  ').convert(root)
        : jsonEncode(root);
    if (utf8.encode(json).length - encodedSize > maxTextBytes) {
      throw const OxSkinImportException('主题文本超过 16 MiB。');
    }
    return json;
  }
}
