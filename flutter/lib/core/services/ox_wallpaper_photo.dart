import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:crypto/crypto.dart';
import 'package:orionekox/core/design_tokens/ox_skin_importer.dart';
import 'package:orionekox/core/services/ox_file_picker_service.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';

/// 已解码验证的选图草稿。选择与预览期间仅持有原文件的只读字节。
class OxWallpaperPhoto {
  OxWallpaperPhoto._(this.sourcePath, this.name, this.bytes);

  final String sourcePath;
  final String name;
  final Uint8List bytes;

  static const maxBytes = OxFilePickerService.maxAttachmentBytes;
  static const maxSide = 8192;
  static const maxPixels = 12 * 1024 * 1024;
  static const _maxAnimatedPixels = 64 * 1024 * 1024;
  static const presetDirectoryPrefix = 'preset-import-';
  static final _digestName = RegExp(r'^[a-f0-9]{64}\.img$');
  static final _presetDirectory = RegExp(
    '^$presetDirectoryPrefix[a-zA-Z0-9_-]+\$',
  );

  static Future<OxWallpaperPhoto?> pick(OxFilePickerService picker) async {
    final result = await picker.pickWallpaperSource();
    if (result.outcome == OxPickOutcome.cancelled &&
        (result.message == null || result.message!.isEmpty)) {
      return null;
    }
    if (result.outcome == OxPickOutcome.overSizeLimit) {
      throw const FormatException('壁纸图片不能超过 16 MiB。');
    }
    if (result.outcome != OxPickOutcome.selected || result.files.isEmpty) {
      throw FormatException(result.message ?? '无法打开所选图片。');
    }
    final source = result.files.first;
    late final Uint8List bytes;
    try {
      final file = File(source.path);
      if (await FileSystemEntity.type(file.path) != FileSystemEntityType.file) {
        throw const FormatException('所选图片已不可读取。');
      }
      bytes = (await _readBounded(file)).asUnmodifiableView();
    } finally {
      await source.releaseAfterRead?.call();
    }
    await validate(bytes);
    return OxWallpaperPhoto._(source.path, source.name, bytes);
  }

  static Future<Uint8List> _readBounded(File file) async {
    final builder = BytesBuilder(copy: false);
    await for (final block in file.openRead(0, maxBytes + 1)) {
      if (builder.length + block.length > maxBytes) {
        throw const FormatException('壁纸图片不能超过 16 MiB。');
      }
      builder.add(block);
    }
    return builder.takeBytes();
  }

  static Future<OxWallpaperPhoto> fromTheme(Uint8List bytes) async {
    if (bytes.length > maxBytes) {
      throw const FormatException('壁纸图片不能超过 16 MiB。');
    }
    final snapshot = Uint8List.fromList(bytes).asUnmodifiableView();
    await validate(snapshot);
    return OxWallpaperPhoto._('', '主题壁纸', snapshot);
  }

  /// 读取当前资料库中按原始内容摘要命名的壁纸，用于用户主动导出。
  static Future<Uint8List?> readManaged(String? statePath, String path) async {
    final source = managedLocation(statePath, path);
    if (source == null) return null;
    if (await FileSystemEntity.type(source.root, followLinks: false) !=
            FileSystemEntityType.directory ||
        await FileSystemEntity.type(source.directory, followLinks: false) !=
            FileSystemEntityType.directory ||
        await FileSystemEntity.type(path, followLinks: false) !=
            FileSystemEntityType.file) {
      throw const FormatException('壁纸文件已丢失或更改，请重新选图。');
    }
    final data = await _readBounded(File(path));
    final digest = await Isolate.run(() => sha256.convert(data).toString());
    if (digest != source.digest) {
      throw const FormatException('壁纸文件已更改，请重新选图。');
    }
    await validate(data);
    return data;
  }

  static ({String root, String directory, String digest})? managedLocation(
    String? statePath,
    String path, {bool companion = false}
  ) {
    if (statePath == null || statePath.isEmpty || path.isEmpty) return null;
    final root = Directory(companion ? '$statePath.companions' : '$statePath.wallpapers').absolute.path;
    final file = File(path);
    final directory = file.parent;
    final name = path.split(Platform.pathSeparator).last;
    if (!_digestName.hasMatch(name) ||
        path != '${directory.path}${Platform.pathSeparator}$name') {
      return null;
    }
    if (directory.path != root &&
        (companion || directory.parent.path != root ||
            !_presetDirectory.hasMatch(
              directory.uri.pathSegments.where((p) => p.isNotEmpty).last,
            ))) {
      return null;
    }
    return (
      root: root,
      directory: directory.path,
      digest: name.substring(0, 64),
    );
  }

  static ({String digest, Uint8List bytes})? readManagedForBackup(
    String? statePath,
    String path, {bool companion = false}
  ) {
    final source = managedLocation(statePath, path, companion: companion);
    if (source == null) return null;
    try {
      if (FileSystemEntity.typeSync(source.root, followLinks: false) !=
              FileSystemEntityType.directory ||
          FileSystemEntity.typeSync(source.directory, followLinks: false) !=
              FileSystemEntityType.directory ||
          FileSystemEntity.typeSync(path, followLinks: false) !=
              FileSystemEntityType.file) {
        return null;
      }
      final file = File(path).openSync();
      try {
        final size = file.lengthSync();
        if (size <= 0 || size > maxBytes) return null;
        final bytes = file.readSync(size + 1);
        if (bytes.length != size ||
            !OxSkinAssetAuditor.looksLikeWallpaper(bytes) ||
            sha256.convert(bytes).toString() != source.digest) {
          return null;
        }
        return (digest: source.digest, bytes: bytes);
      } finally {
        file.closeSync();
      }
    } on FileSystemException {
      return null;
    }
  }

  static Future<void> validate(Uint8List bytes) async {
    if (bytes.length > maxBytes) {
      throw const FormatException('壁纸图片不能超过 16 MiB。');
    }
    if (!OxSkinAssetAuditor.looksLikeWallpaper(bytes)) {
      throw const FormatException('请选择 PNG、JPEG、WebP、GIF 或 BMP 图片。');
    }
    ui.ImmutableBuffer? buffer;
    ui.ImageDescriptor? descriptor;
    ui.Codec? codec;
    try {
      buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
      descriptor = await ui.ImageDescriptor.encoded(buffer);
      final w = descriptor.width;
      final h = descriptor.height;
      if (w <= 0 || h <= 0 || w > maxSide || h > maxSide || w * h > maxPixels) {
        throw const FormatException('壁纸尺寸过大，请缩小图片后再选择。');
      }
      codec = await descriptor.instantiateCodec();
      final frames = codec.frameCount;
      if (frames < 1 || frames > 360 || w * h * frames > _maxAnimatedPixels) {
        throw const FormatException('动画壁纸过大，请缩短动画或选择静态图片。');
      }
      for (var i = 0; i < frames; i++) {
        (await codec.getNextFrame()).image.dispose();
      }
    } on FormatException {
      rethrow;
    } catch (_) {
      throw const FormatException('图片无法解码，请检查文件是否完整。');
    } finally {
      codec?.dispose();
      descriptor?.dispose();
      buffer?.dispose();
    }
  }

  /// 备份恢复与设置页共用相同的原始字节、摘要和目标目录。
  static Future<String> persist(
    String statePath,
    Uint8List bytes, {
    bool companion = false,
    void Function(File)? onCreated,
  }) async {
    if (bytes.length > maxBytes) {
      throw const FormatException('壁纸图片不能超过 16 MiB。');
    }
    final copy = Uint8List.fromList(bytes);
    await validate(copy);
    return (await _write(statePath, copy, () => true,
      companion: companion, onCreated: onCreated))!;
  }

  /// 检查草稿仍属于当前页面，再将图片和对应的设置一起提交。
  Future<String?> apply(
    String? statePath,
    bool Function() current,
    bool Function(String) publish, {
    bool companion = false,
  }) async {
    if (statePath == null && Platform.isAndroid) {
      final dir = await OxPersistenceService.queryNativeFilesDir();
      if (dir == null) throw const FileSystemException('壁纸目录不可用。');
      statePath = '$dir/orionekox_state.json';
    }
    return _write(
      statePath ?? OxPersistenceService.resolveDefaultStatePath(),
      bytes,
      current,
      publish: publish,
      companion: companion,
    );
  }

  static Future<String?> _write(
    String statePath,
    Uint8List bytes,
    bool Function() current, {
    bool Function(String)? publish,
    bool companion = false,
    void Function(File)? onCreated,
  }) async {
    if (statePath.isEmpty) throw const FileSystemException('壁纸目录不可用。');
    if (!current()) return null;
    final hash = await Isolate.run(() => sha256.convert(bytes).toString());
    if (!current()) return null;
    final root = Directory(companion ? '$statePath.companions' : '$statePath.wallpapers');
    await root.create(recursive: true);
    if (await FileSystemEntity.type(root.path, followLinks: false) !=
        FileSystemEntityType.directory) {
      throw const FileSystemException('壁纸目录不可用。');
    }
    final output = File('${root.path}${Platform.pathSeparator}$hash.img');
    final type = await FileSystemEntity.type(output.path, followLinks: false);
    if (type == FileSystemEntityType.file &&
        await output.length() == bytes.length) {
      final existing = await sha256
          .bind(output.openRead(0, bytes.length + 1))
          .first;
      if (existing.toString() == hash) {
        return current() && (publish?.call(output.path) ?? true)
            ? output.path
            : null;
      }
    }
    if (!current()) return null;
    final temp = await root.createTemp('.wallpaper-');
    try {
      final staged = File('${temp.path}${Platform.pathSeparator}image');
      await staged.writeAsBytes(bytes, flush: true);
      if (!current()) return null;
      final created = FileSystemEntity.typeSync(output.path, followLinks: false) ==
          FileSystemEntityType.notFound;
      if (onCreated != null && !created) {
        throw const FileSystemException('无法核对已有图片，请检查图片文件后重试。');
      }
      staged.renameSync(output.path);
      var accepted = false;
      try {
        accepted = publish?.call(output.path) ?? true;
        if (accepted && created) onCreated?.call(output);
        return accepted ? output.path : null;
      } finally {
        if (!accepted && created) output.deleteSync();
      }
    } finally {
      if (temp.existsSync()) temp.deleteSync(recursive: true);
    }
  }
}
