import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:orionekox/core/design_tokens/ox_skin_importer.dart';
import 'package:orionekox/core/services/ox_file_picker_service.dart';
import 'package:orionekox/core/services/ox_wallpaper_photo.dart';

/// 快照以图像内容标识壁纸，本机选择器路径只在设备上使用。
class OxBackupWallpaper {
  const OxBackupWallpaper(this.statePath);

  final String? statePath;
  static const imageKey = 'wallpaperImage';
  static const _pathKey = 'customWallpaperPath';
  static const _maxBytes = OxFilePickerService.maxAttachmentBytes;
  static final _digest = RegExp(r'^[0-9a-f]{64}$');

  static bool hasPhoto(Map data) =>
      data[_pathKey] is String && (data[_pathKey] as String).isNotEmpty;

  ({String digest, Uint8List bytes})? _readManaged(String path) {
    final state = statePath;
    if (state == null || state.isEmpty || !path.endsWith('.img')) return null;
    final root = Directory('$state.wallpapers').absolute;
    final file = File(path);
    final name = file.uri.pathSegments.last;
    final digest = name.substring(0, name.length - 4);
    if (!_digest.hasMatch(digest) ||
        path != '${root.path}${Platform.pathSeparator}$name') {
      return null;
    }
    try {
      if (FileSystemEntity.typeSync(root.path, followLinks: false) !=
              FileSystemEntityType.directory ||
          FileSystemEntity.typeSync(path, followLinks: false) !=
              FileSystemEntityType.file) {
        return null;
      }
      final stream = file.openSync();
      try {
        final size = stream.lengthSync();
        if (size <= 0 || size > _maxBytes) return null;
        final bytes = stream.readSync(size + 1);
        if (bytes.length != size ||
            !OxSkinAssetAuditor.looksLikeWallpaper(bytes) ||
            sha256.convert(bytes).toString() != digest) {
          return null;
        }
        return (digest: digest, bytes: bytes);
      } finally {
        stream.closeSync();
      }
    } on FileSystemException {
      return null;
    }
  }

  bool containsCurrentImage(Map current, OxBackupWallpaperPlan plan) {
    final digest = plan.digest;
    final path = current[_pathKey];
    if (digest == null ||
        path is! String ||
        !path.endsWith('${Platform.pathSeparator}$digest.img')) {
      return false;
    }
    return _readManaged(path)?.digest == digest;
  }

  bool embed(Map data) {
    data.remove(imageKey);
    if (!data.containsKey(_pathKey)) return false;
    final path = data.remove(_pathKey);
    if (path == null || path == '') {
      data[_pathKey] = '';
      return false;
    }
    final image = path is String ? _readManaged(path) : null;
    if (image == null) {
      data[imageKey] = {'missing': true};
      return true;
    }
    data[imageKey] = {
      'sha256': image.digest,
      'data': base64Encode(image.bytes),
    };
    return false;
  }

  static OxBackupWallpaperPlan inspect(Map data) {
    final storedPath = data[_pathKey];
    if (storedPath != null && storedPath is! String) {
      throw const FormatException('壁纸记录格式有误');
    }
    if (!data.containsKey(imageKey)) {
      if (storedPath is String && storedPath.isNotEmpty) {
        data.remove(_pathKey);
        // 旧快照只记录来源设备的路径。
        data.remove('wallpaperPreset');
        return const OxBackupWallpaperPlan(missing: true);
      }
      return const OxBackupWallpaperPlan();
    }

    final asset = data.remove(imageKey);
    const invalid = FormatException('备份中的壁纸数据无效');
    if (asset is! Map || data.containsKey(_pathKey)) throw invalid;
    if (asset.length == 1 && asset['missing'] == true) {
      data.remove('wallpaperPreset');
      return const OxBackupWallpaperPlan(missing: true);
    }
    final digest = asset['sha256'];
    final encoded = asset['data'];
    if (asset.length != 2 ||
        digest is! String ||
        !_digest.hasMatch(digest) ||
        encoded is! String ||
        encoded.isEmpty ||
        encoded.length > ((_maxBytes + 2) ~/ 3) * 4) {
      throw invalid;
    }
    final bytes = base64Decode(encoded);
    if (bytes.length > _maxBytes ||
        !OxSkinAssetAuditor.looksLikeWallpaper(bytes) ||
        sha256.convert(bytes).toString() != digest) {
      throw invalid;
    }
    return OxBackupWallpaperPlan(bytes: bytes, digest: digest);
  }
}

class OxBackupWallpaperPlan {
  const OxBackupWallpaperPlan({this.bytes, this.digest, this.missing = false});
  final Uint8List? bytes;
  final String? digest;
  final bool missing;

  bool get hasImage => bytes != null;

  Future<void> validate() async {
    final content = bytes;
    if (content != null) await OxWallpaperPhoto.validate(content);
  }

  Future<void> write(String? statePath, Map<String, dynamic> merged) async {
    final content = bytes;
    if (content == null) return;
    if (statePath == null) throw const FileSystemException('无法打开本机壁纸目录');
    merged['customWallpaperPath'] = await OxWallpaperPhoto.persist(
      statePath,
      content,
    );
  }
}
