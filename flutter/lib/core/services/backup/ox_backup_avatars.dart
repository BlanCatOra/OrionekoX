import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart' show getCrc32;
import 'package:flutter/foundation.dart' show listEquals;
import 'package:orionekox/core/services/ox_avatar_photo.dart';

typedef _AvatarField = ({String? agent, Map owner, String key});

Iterable<_AvatarField> _fields(Map data) sync* {
  if (data.containsKey('userAvatar')) {
    yield (agent: null, owner: data, key: 'userAvatar');
  }
  final agents = data['agents'];
  if (agents is List) {
    for (final owner in agents.whereType<Map>()) {
      if (owner.containsKey('avatar')) {
        yield (
          agent: owner['id']?.toString() ?? '',
          owner: owner,
          key: 'avatar',
        );
      }
    }
  }
}

/// 照片按资料所有者随快照携带，导入时只使用快照中的像素。
class OxBackupAvatars {
  const OxBackupAvatars(this.statePath);

  final String? statePath;
  static const _photoPrefix = 'data:image/png;base64,';
  static const _imagePrefix = 'image:';

  // 1024² RGBA PNG 的扫描线、压缩封装和颜色配置。
  static const _maxBytes =
      OxAvatarPhoto.maxOutputSide * OxAvatarPhoto.maxOutputSide * 5;

  /// 从受管头像目录读取已校验的裁剪像素。
  Uint8List? readManagedAvatar(String spec) {
    final state = statePath;
    if (state == null || !spec.startsWith(_imagePrefix)) return null;
    final root = Directory('$state.avatars').absolute;
    final path = spec.substring(_imagePrefix.length).trim();
    final file = File(path);
    final directory = file.parent;
    if (!file.isAbsolute ||
        directory.parent.path != root.path ||
        !RegExp(r'^avatar-[a-zA-Z0-9]+$').hasMatch(
          directory.uri.pathSegments.where((s) => s.isNotEmpty).last,
        ) ||
        file.path != '${directory.path}${Platform.pathSeparator}photo.png') {
      return null;
    }
    try {
      if (FileSystemEntity.typeSync(root.path, followLinks: false) !=
              FileSystemEntityType.directory ||
          FileSystemEntity.typeSync(directory.path, followLinks: false) !=
              FileSystemEntityType.directory ||
          FileSystemEntity.typeSync(path, followLinks: false) !=
              FileSystemEntityType.file ||
          file.lengthSync() > _maxBytes) {
        return null;
      }
      return _cropPixels(file.readAsBytesSync());
    } on FileSystemException {
      return null;
    } on FormatException {
      return null;
    }
  }

  bool hasPhotos(Map data) => _fields(data).any((slot) {
    final value = slot.owner[slot.key];
    if (value is! String) return false;
    final spec = value.trimLeft();
    return spec.startsWith(_imagePrefix) || spec.startsWith('data:');
  });

  int embed(Map data) {
    var missing = 0;
    for (final slot in _fields(data)) {
      final value = slot.owner[slot.key];
      if (value is! String) continue;
      final spec = value.trim();
      Uint8List? bytes;
      if (spec.startsWith(_imagePrefix)) {
        bytes = readManagedAvatar(spec);
      } else if (spec.startsWith('data:')) {
        if (spec.startsWith(_photoPrefix)) {
          try {
            bytes = _decode(spec.substring(_photoPrefix.length));
          } on FormatException {
            // 旧客户端可能把快照里的头像原文直接保存在资料中。
          }
        }
      } else {
        continue;
      }
      if (bytes == null) {
        slot.owner[slot.key] = _imagePrefix;
        missing++;
      } else {
        slot.owner[slot.key] = '$_photoPrefix${base64Encode(bytes)}';
      }
    }
    return missing;
  }

  OxBackupAvatarPlan inspect(Map data, Map current) {
    final slots = _fields(data);
    final local = {for (final f in _fields(current)) f.agent: f.owner[f.key]};
    final photos = <String?, Uint8List>{};
    var missing = 0;
    for (final slot in slots) {
      final agent = slot.agent;
      final value = slot.owner[slot.key];
      if (value == null) {
        slot.owner[slot.key] = '';
        continue;
      }
      if (value is! String) throw const FormatException('头像格式有误');
      final spec = value.trim();
      if (spec.startsWith(_imagePrefix)) {
        final previous = local[agent];
        if (previous is! String ||
            spec != previous.trim() ||
            readManagedAvatar(spec) == null) {
          missing++;
        }
        slot.owner[slot.key] = previous is String ? previous : '';
      } else if (spec.startsWith('data:')) {
        if (agent == '' ||
            !spec.startsWith(_photoPrefix) ||
            photos.containsKey(agent)) {
          throw const FormatException('头像格式或所属资料有误');
        }
        photos[agent] = _decode(spec.substring(_photoPrefix.length));
        slot.owner[slot.key] = local[agent] ?? '';
      }
    }
    return OxBackupAvatarPlan._(this, photos, local, missing);
  }

  static Uint8List _decode(String encoded) {
    if (encoded.isEmpty || encoded.length > ((_maxBytes + 2) ~/ 3) * 4) {
      throw const FormatException('头像数据为空或超过裁剪尺寸');
    }
    return _cropPixels(base64Decode(encoded));
  }

  static Uint8List _cropPixels(Uint8List bytes) {
    const invalid = FormatException('头像不是完整的裁剪 PNG');
    if (bytes.length < 57 ||
        bytes.length > _maxBytes ||
        !listEquals(Uint8List.sublistView(bytes, 0, 8), [
          137,
          80,
          78,
          71,
          13,
          10,
          26,
          10,
        ])) {
      throw invalid;
    }
    final values = ByteData.sublistView(bytes);
    var hasPixels = false;
    var channels = 0;
    var retainedFrom = 0;
    BytesBuilder? cleaned;
    final compressed = BytesBuilder(copy: false);
    late _PngRows rows;
    for (var at = 8; at + 12 <= bytes.length;) {
      final length = values.getUint32(at);
      final end = at + 8 + length;
      if (end + 4 > bytes.length ||
          getCrc32(Uint8List.sublistView(bytes, at + 4, end)) !=
              values.getUint32(end)) {
        throw invalid;
      }
      final type = ascii.decode(Uint8List.sublistView(bytes, at + 4, at + 8));
      if (at == 8) {
        if (type != 'IHDR' || length != 13) throw invalid;
        final side = values.getUint32(at + 8);
        channels = switch (bytes[at + 17]) {
          0 => 1,
          2 => 3,
          4 => 2,
          6 => 4,
          _ => 0,
        };
        if (side < 1 ||
            side > OxAvatarPhoto.maxOutputSide ||
            values.getUint32(at + 12) != side ||
            bytes[at + 16] != 8 ||
            channels == 0 ||
            bytes[at + 18] != 0 ||
            bytes[at + 19] != 0 ||
            bytes[at + 20] != 0) {
          throw invalid;
        }
        rows = _PngRows(side * channels + 1, side);
      } else if (type == 'IDAT') {
        compressed.add(Uint8List.sublistView(bytes, at + 8, end));
        hasPixels |= length > 0;
      } else if (type == 'IEND') {
        if (!hasPixels || length != 0 || end + 4 != bytes.length) throw invalid;
        try {
          ZLibDecoder().startChunkedConversion(rows)
            ..add(compressed.takeBytes())
            ..close();
        } on IOException {
          throw invalid;
        }
        if (cleaned == null) return bytes;
        cleaned.add(Uint8List.sublistView(bytes, retainedFrom));
        return cleaned.takeBytes();
      } else {
        final preserved = switch (type) {
          'sBIT' =>
            length == channels &&
                bytes
                    .sublist(at + 8, end)
                    .every((value) => value >= 1 && value <= 8),
          'sRGB' => length == 1 && bytes[at + 8] <= 3,
          'gAMA' => length == 4 && values.getUint32(at + 8) > 0,
          'cHRM' => length == 32,
          'tRNS' =>
            (channels == 1 && length == 2) || (channels == 3 && length == 6),
          _ => false,
        };
        if (!preserved) {
          // 快照只保留裁剪图的像素、颜色和透明度。
          if (type == 'tRNS' ||
              type == 'iCCP' ||
              type == 'acTL' ||
              (bytes[at + 4] & 0x20) == 0 && type != 'PLTE') {
            throw invalid;
          }
          (cleaned ??= BytesBuilder(
            copy: false,
          )).add(Uint8List.sublistView(bytes, retainedFrom, at));
          retainedFrom = end + 4;
        }
      }
      at = end + 4;
    }
    throw invalid;
  }
}

/// 验证 PNG 扫描行，同时限制压缩内容膨胀后的大小。
class _PngRows implements Sink<List<int>> {
  _PngRows(this.stride, this.height);
  final int stride;
  final int height;
  int received = 0;

  @override
  void add(List<int> bytes) {
    if (received + bytes.length > stride * height) {
      throw const FormatException('头像像素大小与尺寸不符');
    }
    for (
      var i = (stride - received % stride) % stride;
      i < bytes.length;
      i += stride
    ) {
      if (bytes[i] > 4) throw const FormatException('头像像素无法解码');
    }
    received += bytes.length;
  }

  @override
  void close() {
    if (received != stride * height) throw const FormatException('头像像素不完整');
  }
}

class OxBackupAvatarPlan {
  OxBackupAvatarPlan._(this._store, this._photos, this._local, this.missing);
  final OxBackupAvatars _store;
  final Map<String?, Uint8List> _photos;
  final Map<String?, dynamic> _local;
  final int missing;
  int get count => _photos.length;
  final _created = <Directory>[];

  Future<void> write(Map<String, dynamic> merged) async {
    if (_photos.isEmpty) return;
    final statePath = _store.statePath;
    if (statePath == null) throw const FileSystemException('无法打开本机头像资料目录');
    final type = FileSystemEntity.typeSync(
      '$statePath.avatars',
      followLinks: false,
    );
    if (type != FileSystemEntityType.directory &&
        type != FileSystemEntityType.notFound) {
      throw const FileSystemException('本机头像目录不可写');
    }
    for (final slot in _fields(merged)) {
      final bytes = _photos[slot.agent];
      if (bytes == null) continue;
      final old = _local[slot.agent];
      if (old is String && listEquals(_store.readManagedAvatar(old), bytes)) {
        slot.owner[slot.key] = old;
      } else {
        final spec = await OxAvatarChoice.photo(bytes).persist(statePath);
        _created.add(
          File(spec.substring(OxBackupAvatars._imagePrefix.length)).parent,
        );
        slot.owner[slot.key] = spec;
      }
    }
  }

  Future<void> rollback() async {
    for (final dir in _created) {
      if (await dir.exists()) await dir.delete(recursive: true);
    }
  }
}
