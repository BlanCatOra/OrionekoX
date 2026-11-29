import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../attachments/ox_image_mime.dart';

class OxPhoneDisplayCapture {
  const OxPhoneDisplayCapture({
    required this.id,
    required this.file,
    required this.savedAt,
    required this.size,
  });

  final String id;
  final File file;
  final DateTime savedAt;
  final int size;
}

/// 副屏截图存放在应用私有工作区，按 JPEG 内容去重。
class OxPhoneDisplayCaptureStore {
  OxPhoneDisplayCaptureStore.fromStatePath(String statePath)
    : _folder = Directory.fromUri(
        File(statePath).absolute.parent.uri.resolve('workspace/phone-display/'),
      );

  static final _id = RegExp(r'^[0-9a-f]{64}$');
  static const _stagingPrefix = '.pending-';
  static final _pending = <String, Future<void>>{};
  final Directory _folder;

  Future<T> _serial<T>(Future<T> Function() operation) async {
    final path = _folder.path;
    final prior = _pending[path];
    final done = Completer<void>();
    _pending[path] = done.future;
    try {
      if (prior != null) await prior;
      return await operation();
    } finally {
      done.complete();
      if (identical(_pending[path], done.future)) _pending.remove(path);
    }
  }

  File _file(String id) => File.fromUri(_folder.uri.resolve('$id.jpg'));

  String? _captureId(File file) {
    final name = file.uri.pathSegments.last;
    if (!name.endsWith('.jpg')) return null;
    final id = name.substring(0, name.length - 4);
    return _id.hasMatch(id) ? id : null;
  }

  Future<void> save(Uint8List jpeg) async {
    if (oxImageMime(jpeg) != 'image/jpeg') {
      throw const FormatException('无法保存副屏截图，JPEG 无效。');
    }
    final bytes = Uint8List.fromList(jpeg);
    await _serial(() async {
      final destination = _file(sha256.convert(bytes).toString());
      await _folder.create(recursive: true);
      await File.fromUri(_folder.uri.resolve('.nomedia')).create();
      if (await destination.exists()) return;
      final stage = await _folder.createTemp(_stagingPrefix);
      try {
        final temp = File.fromUri(stage.uri.resolve('capture.tmp'));
        await temp.writeAsBytes(bytes, flush: true);
        await temp.rename(destination.path);
      } finally {
        await stage.delete(recursive: true);
      }
    });
  }

  Future<List<OxPhoneDisplayCapture>> list() => _serial(() async {
    final captures = <OxPhoneDisplayCapture>[];
    if (!await _folder.exists()) return captures;
    await for (final entity in _folder.list(followLinks: false)) {
      if (entity is! File) continue;
      final id = _captureId(entity);
      if (id == null) continue;
      final info = await entity.stat();
      if (info.type != FileSystemEntityType.file) continue;
      captures.add(
        OxPhoneDisplayCapture(
          id: id,
          file: entity,
          savedAt: info.modified,
          size: info.size,
        ),
      );
    }
    captures.sort((a, b) {
      final date = b.savedAt.compareTo(a.savedAt);
      return date == 0 ? a.id.compareTo(b.id) : date;
    });
    return captures;
  });

  Future<void> remove(String id) => _serial(() async {
    if (!_id.hasMatch(id)) throw const FormatException('副屏截图标识无效。');
    final file = _file(id);
    if (await FileSystemEntity.type(file.path, followLinks: false) ==
        FileSystemEntityType.file) {
      await file.delete();
    }
  });

  Future<void> clear() => _serial(() async {
    if (!await _folder.exists()) return;
    await for (final entity in _folder.list(followLinks: false)) {
      if (entity is File && _captureId(entity) != null) {
        await entity.delete();
      }
      if (entity is Directory &&
          entity.uri.pathSegments
              .where((part) => part.isNotEmpty)
              .last
              .startsWith(_stagingPrefix)) {
        await entity.delete(recursive: true);
      }
    }
  });
}
