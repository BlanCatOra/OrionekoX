import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart' as zip;
import 'package:orionekox/core/design_tokens/ox_skin_importer.dart';

typedef OxLegacyThemeArchive = ({
  String json,
  Uint8List? wallpaper,
  Uint8List? chatFont,
  Uint8List? codeFont,
});

const _maxArchiveBytes = 32 * 1024 * 1024;
const _maxThemeBytes = 512 * 1024;
const _maxAssetBytes = 8 * 1024 * 1024;
const _invalidArchive = OxSkinImportException('主题包损坏或包含无效的资源条目。');
final _backgroundName = RegExp(r'^background\.[^/\\\x00-\x1f\x7f]+$');
final _unsafeEntry = RegExp(r'[\\\x00-\x1f\x7f:]');

/// 从旧版主题包读取配置和列入清单的资源，保持原始字节以供预览。
OxLegacyThemeArchive oxReadLegacyThemeArchive(Uint8List bytes) {
  if (bytes.length > _maxArchiveBytes) {
    throw const OxSkinImportException('旧版主题包不能超过 32 MiB。');
  }
  final input = zip.InputMemoryStream(bytes);
  try {
    final directory = zip.ZipDirectory();
    final headers = <String, zip.ZipFileHeader>{};
    for (final header in directory.headers(input, verify: true)) {
      final name = header.filename;
      final mode = (header.externalFileAttributes >> 16) & 0xf000;
      if (headers.length == 30 ||
          headers.containsKey(name) ||
          _unsafeEntry.hasMatch(name) ||
          name
              .split('/')
              .any((part) => part.isEmpty || part == '.' || part == '..') ||
          (mode != 0 && mode != 0x8000) ||
          (header.generalPurposeBitFlag & 1) != 0) {
        throw _invalidArchive;
      }
      headers[name] = header;
    }
    Uint8List read(String name, int limit) {
      final header = headers[name];
      final file = header?.file;
      if (header == null ||
          file == null ||
          file.filename != name ||
          (file.flags & 1) != 0 ||
          !const {0, 8}.contains(header.compressionMethod) ||
          header.uncompressedSize != file.uncompressedSize ||
          file.uncompressedSize < 1 ||
          file.uncompressedSize > limit) {
        throw _invalidArchive;
      }
      file.throwOnError = true;
      final output = zip.OutputMemoryStream(size: file.uncompressedSize);
      file.decompress(output);
      final data = output.getBytes();
      if (data.length != file.uncompressedSize) throw _invalidArchive;
      return data;
    }

    if (!headers.containsKey('theme.json')) {
      throw const OxSkinImportException('旧版主题包缺少 theme.json。');
    }
    final root = jsonDecode(utf8.decode(read('theme.json', _maxThemeBytes)));
    if (root is! Map<String, dynamic> || root.containsKey('schema')) {
      throw _invalidArchive;
    }
    final assets = root['assets'];
    if (root.containsKey('assets') && assets is! Map<String, dynamic>) {
      throw _invalidArchive;
    }
    Uint8List? asset(String role, bool Function(String) matches) {
      if (assets is Map<String, dynamic>) {
        if (!assets.containsKey(role)) return null;
        final name = assets[role];
        if (name is! String || !matches(name)) throw _invalidArchive;
        return read(name, _maxAssetBytes);
      }
      final names = headers.keys.where(matches).toList();
      if (names.length > 1) throw _invalidArchive;
      return names.isEmpty ? null : read(names.single, _maxAssetBytes);
    }

    final wallpaper = asset('background', _backgroundName.hasMatch);
    final chatFont = asset('font', (name) => name == 'chat-font.ttf');
    final codeFont = asset('codeFont', (name) => name == 'code-font.ttf');
    final source = <String, dynamic>{...root};
    for (final key in ['values', 'orionekoTheme', 'orionekoGlobalTheme']) {
      if (source[key] case final Map<String, dynamic> values) {
        source[key] = _portableFields(values, wallpaper != null);
      }
    }
    return (
      json: jsonEncode(_portableFields(source, wallpaper != null)),
      wallpaper: wallpaper,
      chatFont: chatFont,
      codeFont: codeFont,
    );
  } on OxSkinImportException {
    rethrow;
  } on FormatException {
    throw _invalidArchive;
  } on RangeError {
    throw _invalidArchive;
  } finally {
    input.close();
  }
}

Map<String, dynamic> _portableFields(Map<String, dynamic> source, bool photo) {
  final fields = {...source};
  for (final key in const [
    'backgroundImage',
    'background_image',
    'wallpaperImage',
    'customWallpaperPath',
    'fontPath',
    'font_path',
    'customFontPath',
    'codeFontPath',
    'code_font_path',
    'customCodeFontPath',
  ]) {
    fields.remove(key);
  }
  for (final key in const ['textArgb', 'borderArgb']) {
    if (fields[key] == 0) fields.remove(key);
  }
  if (photo) {
    fields['backgroundMode'] = 'image';
  } else if ((fields['backgroundMode'] ?? fields['background_mode']) ==
      'image') {
    fields['backgroundMode'] = 'solid';
  }
  return fields;
}
