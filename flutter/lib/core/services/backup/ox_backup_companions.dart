import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../ox_wallpaper_photo.dart';
import '../../design_tokens/ox_skin_importer.dart';

/// 每张形象按内容摘要保存一份。旧备份的来源设备路径不参与本机文件读取。
class OxBackupCompanions {
  OxBackupCompanions(this.images, this.missing);
  final Map<String, Uint8List> images;
  final int missing;
  static const key = 'companionImages';
  static const _prefix = 'companion-asset:';
  static final _digest = RegExp(r'^[a-f0-9]{64}$');
  static const _totalLimit = 64 * 1024 * 1024;

  static Iterable<Map> _cards(Map data) sync* {
    if (data['homeAppsStore'] case {'apps': final List rows}) {
      yield* rows.whereType<Map>().where((r) => r['type'] == 'desktopPet');
    }
  }

  static bool hasPhotos(Map data) => _cards(data).any((card) =>
      card['content'] is String && (card['content'] as String).startsWith('image:'));

  static int embed(Map data, String? statePath) {
    final images = <String, String>{};
    final seen = <String, String>{};
    var missing = 0, total = 0;
    data.remove(key);
    for (final card in _cards(data)) {
      final content = card['content'];
      if (content is! String || !content.startsWith('image:')) continue;
      final path = content.substring(6);
      var digest = seen[path];
      if (digest == null) {
        final photo = OxWallpaperPhoto.readManagedForBackup(statePath, path, companion: true);
        if (photo != null) {
          digest = photo.digest;
          seen[path] = digest;
          if (!images.containsKey(digest)) {
            total += photo.bytes.length;
            if (total > _totalLimit) throw const FormatException('陪伴图片合计超过 64 MiB，请分批整理后再备份。');
            images[digest] = base64Encode(photo.bytes);
          }
        }
      }
      card['content'] = '$_prefix${digest ?? 'missing'}';
      if (digest == null) missing++;
    }
    if (images.isNotEmpty) data[key] = images;
    return missing;
  }

  static OxBackupCompanions inspect(Map data, Map current) {
    final assets = data.remove(key);
    if (assets != null && assets is! Map) throw const FormatException('陪伴图片记录无效。');
    final local = {for (final card in _cards(current)) card['id']: card['content']};
    final images = <String, Uint8List>{};
    var missing = 0, total = 0;
    for (final card in _cards(data)) {
      final content = card['content'];
      if (content is! String) continue;
      if (content.startsWith('image:') || content == '${_prefix}missing') {
        card['content'] = local[card['id']] ?? '';
        missing++;
      } else if (content.startsWith(_prefix)) {
        final digest = content.substring(_prefix.length);
        if (images.containsKey(digest)) continue;
        final encoded = assets is Map ? assets[digest] : null;
        if (!_digest.hasMatch(digest) || encoded is! String || encoded.length > ((OxWallpaperPhoto.maxBytes + 2) ~/ 3) * 4) {
          throw const FormatException('陪伴图片记录无效。');
        }
        final bytes = base64Decode(encoded);
        total += bytes.length;
        if (total > _totalLimit || bytes.length > OxWallpaperPhoto.maxBytes ||
            !OxSkinAssetAuditor.looksLikeWallpaper(bytes) || sha256.convert(bytes).toString() != digest) {
          throw const FormatException('陪伴图片校验失败。');
        }
        images[digest] = bytes;
      }
    }
    if (assets is Map && assets.length != images.length) throw const FormatException('陪伴图片与形象记录不匹配。');
    return OxBackupCompanions(images, missing);
  }

  Future<void> write(String? statePath, Map data, {
    required void Function(File) onCreated,
  }) async {
    if (images.isEmpty) return;
    if (statePath == null) throw const FileSystemException('无法打开陪伴资料目录。');
    final paths = <String, String>{};
    for (final card in _cards(data)) {
      final content = card['content'];
      if (content is! String || !content.startsWith(_prefix)) continue;
      final id = content.substring(_prefix.length);
      final bytes = images[id];
      if (bytes == null) throw const FormatException('陪伴图片缺少内容。');
      final path = paths[id] ??= await OxWallpaperPhoto.persist(
        statePath, bytes, companion: true, onCreated: onCreated,
      );
      card['content'] = 'image:$path';
    }
  }
}
