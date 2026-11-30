import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:crypto/crypto.dart';
import 'package:orionekox/core/design_tokens/ox_skin_importer.dart';

typedef OxSkinFonts = ({OxSkinFont? chat, OxSkinFont? code});
typedef OxSkinFontFamilies = ({String? chat, String? code});

/// 字体预览使用内存字节。保存后从受管目录按摘要恢复同一个字体家族。
final class OxSkinFont {
  const OxSkinFont._(this._bytes, this.digest);

  final Uint8List _bytes;
  final String digest;
  String get family => 'OxThemeFont-$digest';

  static final _inMemory = <String, Future<void>>{};
  static final _managedFamilies = <String, String>{};
  static final _shaName = RegExp(r'^[0-9a-f]{64}\.font$');
  static const _fontSize = OxSkinAssetAuditor.maxFontBytes;

  static String? familyAtPath(String? path) => _managedFamilies[path];

  static Future<OxSkinFont> preview(Uint8List bytes) async {
    if (bytes.length > _fontSize) {
      throw const OxSkinImportException('主题包中的字体超过 8 MiB。');
    }
    final snapshot = Uint8List.fromList(bytes).asUnmodifiableView();
    final digest = await Isolate.run(() {
      if (!validBytes(snapshot)) {
        throw const OxSkinImportException('主题包中的字体格式无效。');
      }
      return sha256.convert(snapshot).toString();
    });
    final font = OxSkinFont._(snapshot, digest);
    await font._register();
    return font;
  }

  Future<void> _register() async {
    final loading = _inMemory.putIfAbsent(
      digest,
      () => ui.loadFontFromList(_bytes, fontFamily: family),
    );
    try {
      await loading;
    } catch (_) {
      _inMemory.remove(digest);
      throw const OxSkinImportException('主题包中的字体无法加载。');
    }
  }

  static Directory _root(String statePath) =>
      Directory('$statePath.theme-fonts').absolute;

  static bool isManagedPath(String? statePath, String? path) =>
      _managedLocation(statePath, path) != null;

  static ({Directory root, File file, String digest})? _managedLocation(
    String? statePath,
    String? path,
  ) {
    if (statePath == null ||
        statePath.isEmpty ||
        path == null ||
        path.isEmpty) {
      return null;
    }
    final root = _root(statePath);
    final file = File(path);
    final directory = file.parent;
    final name = path.split(Platform.pathSeparator).last;
    if (directory.parent.path != root.path ||
        !directory.path
            .split(Platform.pathSeparator)
            .last
            .startsWith('import-') ||
        !_shaName.hasMatch(name) ||
        path != '${directory.path}${Platform.pathSeparator}$name') {
      return null;
    }
    return (root: root, file: file, digest: name.substring(0, 64));
  }

  static ({String digest, Uint8List bytes})? readManagedForBackup(
    String? statePath,
    String? path,
  ) {
    final source = _managedLocation(statePath, path);
    if (source == null) return null;
    try {
      final file = source.file;
      if (FileSystemEntity.typeSync(source.root.path, followLinks: false) !=
              FileSystemEntityType.directory ||
          FileSystemEntity.typeSync(file.parent.path, followLinks: false) !=
              FileSystemEntityType.directory ||
          FileSystemEntity.typeSync(file.path, followLinks: false) !=
              FileSystemEntityType.file) {
        return null;
      }
      final input = file.openSync();
      try {
        final size = input.lengthSync();
        if (size < 12 || size > _fontSize) return null;
        final bytes = input.readSync(size + 1);
        if (bytes.length != size ||
            !validBytes(bytes) ||
            sha256.convert(bytes).toString() != source.digest) {
          return null;
        }
        return (digest: source.digest, bytes: bytes);
      } finally {
        input.closeSync();
      }
    } on FileSystemException {
      return null;
    }
  }

  static Future<bool> restoreManaged(String? statePath, String? path) async {
    final source = _managedLocation(statePath, path);
    if (source == null || _managedFamilies.containsKey(source.file.path)) {
      return false;
    }
    final file = source.file;
    try {
      if (await FileSystemEntity.type(source.root.path, followLinks: false) !=
              FileSystemEntityType.directory ||
          await FileSystemEntity.type(file.parent.path, followLinks: false) !=
              FileSystemEntityType.directory ||
          await FileSystemEntity.type(file.path, followLinks: false) !=
              FileSystemEntityType.file) {
        return false;
      }
      final data = BytesBuilder(copy: false);
      await for (final block in file.openRead(0, _fontSize + 1)) {
        if (data.length + block.length > _fontSize) return false;
        data.add(block);
      }
      final bytes = data.takeBytes();
      if (await Isolate.run(() => sha256.convert(bytes).toString()) !=
          source.digest) {
        return false;
      }
      final font = await preview(bytes);
      _managedFamilies[file.path] = font.family;
      return true;
    } on FileSystemException {
      return false;
    } on OxSkinImportException {
      return false;
    }
  }

  static bool validBytes(Uint8List bytes) {
    if (bytes.length < 12 || bytes.length > _fontSize) return false;
    final data = ByteData.sublistView(bytes);
    final length = data.lengthInBytes;
    bool face(int start) {
      if (start > length - 12 ||
          !const {
            0x00010000,
            0x4f54544f,
            0x74727565,
          }.contains(data.getUint32(start))) {
        return false;
      }
      final tables = data.getUint16(start + 4);
      final end = start + 12 + 16 * tables;
      if (tables == 0 || end > length) return false;
      var cmap = false;
      for (var row = start + 12; row < end; row += 16) {
        final offset = data.getUint32(row + 8);
        final size = data.getUint32(row + 12);
        if (offset > length || size > length - offset) return false;
        if (data.getUint32(row) == 0x636d6170 && size >= 4) cmap = true;
      }
      return cmap;
    }

    if (data.getUint32(0) != 0x74746366) return face(0);
    final count = data.getUint32(8);
    if (!const {0x00010000, 0x00020000}.contains(data.getUint32(4)) ||
        count == 0 ||
        count > (length - 12) ~/ 4) {
      return false;
    }
    // 校验 TTC 的首个字体和其余字体索引的范围。
    for (var i = 0; i < count; i++) {
      if (data.getUint32(12 + i * 4) > length - 12) return false;
    }
    return face(data.getUint32(12));
  }
}

/// 一次确认保存使用独立目录，写入失败时只回收本次写入的字体。
final class OxStagedSkinFonts {
  OxStagedSkinFonts._(this._directory, this.chatPath, this.codePath);

  final Directory _directory;
  final String? chatPath;
  final String? codePath;

  static Future<OxStagedSkinFonts> write(
    String? statePath,
    OxSkinFonts fonts,
  ) async {
    if (statePath == null || statePath.isEmpty) {
      throw const FileSystemException('字体存储目录不可用。');
    }
    final root = OxSkinFont._root(statePath);
    await root.create(recursive: true);
    if (await FileSystemEntity.type(root.path, followLinks: false) !=
        FileSystemEntityType.directory) {
      throw const FileSystemException('字体存储目录不可用。');
    }
    final directory = await root.createTemp('import-');
    final paths = <String, String>{};
    Future<String?> writeFont(OxSkinFont? font) async {
      if (font == null) return null;
      final known = paths[font.digest];
      if (known != null) return known;
      final file = File(
        '${directory.path}${Platform.pathSeparator}${font.digest}.font',
      );
      await file.writeAsBytes(font._bytes, flush: true);
      OxSkinFont._managedFamilies[file.path] = font.family;
      return paths[font.digest] = file.path;
    }

    try {
      final chat = await writeFont(fonts.chat);
      final code = await writeFont(fonts.code);
      return OxStagedSkinFonts._(directory, chat, code);
    } catch (_) {
      for (final path in paths.values) {
        OxSkinFont._managedFamilies.remove(path);
      }
      await directory.delete(recursive: true);
      rethrow;
    }
  }

  Future<void> rollback() async {
    OxSkinFont._managedFamilies.remove(chatPath);
    OxSkinFont._managedFamilies.remove(codePath);
    await _directory.delete(recursive: true);
  }
}
