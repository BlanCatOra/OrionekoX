import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../attachments/ox_image_mime.dart';

enum OxPhoneDisplayCaptureKind {
  view('查看'),
  readback('动作回读'),
  relocation('重新定位');

  const OxPhoneDisplayCaptureKind(this.label);
  final String label;
}

class OxPhoneDisplayCaptureSource {
  const OxPhoneDisplayCaptureSource({
    required this.appId,
    required this.appLabel,
    required this.kind,
  });

  final String appId;
  final String appLabel;
  final OxPhoneDisplayCaptureKind kind;

  Map<String, String> _toJson() => {
    'appId': appId,
    'appLabel': appLabel,
    'kind': kind.name,
  };

  static OxPhoneDisplayCaptureSource? _restore(Object? data) {
    if (data
        case {
          'appId': String appId,
          'appLabel': String appLabel,
          'kind': String name,
        }
        when appId.trim().isNotEmpty && appLabel.trim().isNotEmpty) {
      final kind = OxPhoneDisplayCaptureKind.values
          .where((item) => item.name == name)
          .firstOrNull;
      if (kind != null) {
        return OxPhoneDisplayCaptureSource(
          appId: appId,
          appLabel: appLabel,
          kind: kind,
        );
      }
    }
    return null;
  }
}

class OxPhoneDisplayCapture {
  const OxPhoneDisplayCapture({
    required this.id,
    required this.file,
    required this.savedAt,
    required this.size,
    this.source,
  });

  final String id;
  final File file;
  final DateTime savedAt;
  final int size;
  final OxPhoneDisplayCaptureSource? source;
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
  File _metadata(String id) => File.fromUri(_folder.uri.resolve('$id.json'));

  String? _captureId(File file, String extension) {
    final name = file.uri.pathSegments.last;
    if (!name.endsWith(extension)) return null;
    final id = name.substring(0, name.length - extension.length);
    return _id.hasMatch(id) ? id : null;
  }

  Future<OxPhoneDisplayCaptureSource?> _readSource(String id) async {
    final metadata = _metadata(id);
    try {
      if (await FileSystemEntity.type(metadata.path, followLinks: false) !=
          FileSystemEntityType.file) {
        return null;
      }
      return OxPhoneDisplayCaptureSource._restore(
        jsonDecode(await metadata.readAsString()),
      );
    } on FormatException {
      return null;
    } on FileSystemException {
      return null;
    }
  }

  Future<void> save(
    Uint8List jpeg, {
    OxPhoneDisplayCaptureSource? source,
  }) async {
    if (oxImageMime(jpeg) != 'image/jpeg') {
      throw const FormatException('无法保存副屏截图，JPEG 无效。');
    }
    final bytes = Uint8List.fromList(jpeg);
    await _serial(() async {
      final id = sha256.convert(bytes).toString();
      final destination = _file(id);
      await _folder.create(recursive: true);
      await File.fromUri(_folder.uri.resolve('.nomedia')).create();
      if (await destination.exists()) return;
      final stage = await _folder.createTemp(_stagingPrefix);
      try {
        final temp = File.fromUri(stage.uri.resolve('capture.tmp'));
        await temp.writeAsBytes(bytes, flush: true);
        if (source != null) {
          final metadata = File.fromUri(stage.uri.resolve('source.tmp'));
          await metadata.writeAsString(
            jsonEncode(source._toJson()),
            flush: true,
          );
          await metadata.rename(_metadata(id).path);
        } else {
          await _deleteFile(_metadata(id));
        }
        await temp.rename(destination.path);
      } finally {
        await stage.delete(recursive: true);
      }
    });
  }

  Future<List<OxPhoneDisplayCapture>> list() => _serial(_readList);

  Future<List<OxPhoneDisplayCapture>> _readList() async {
    final captures = <OxPhoneDisplayCapture>[];
    if (!await _folder.exists()) return captures;
    await for (final entity in _folder.list(followLinks: false)) {
      if (entity is! File) continue;
      final id = _captureId(entity, '.jpg');
      if (id == null) continue;
      final info = await entity.stat();
      if (info.type != FileSystemEntityType.file) continue;
      captures.add(
        OxPhoneDisplayCapture(
          id: id,
          file: entity,
          savedAt: info.modified,
          size: info.size,
          source: await _readSource(id),
        ),
      );
    }
    captures.sort((a, b) {
      final date = b.savedAt.compareTo(a.savedAt);
      return date == 0 ? a.id.compareTo(b.id) : date;
    });
    return captures;
  }

  Future<void> _deleteFile(File file) async {
    if (await FileSystemEntity.type(file.path, followLinks: false) ==
        FileSystemEntityType.file) {
      await file.delete();
    }
  }

  Future<void> _remove(String id) async {
    await _deleteFile(_file(id));
    await _deleteFile(_metadata(id));
  }

  Future<void> remove(String id) => _serial(() async {
    if (!_id.hasMatch(id)) throw const FormatException('副屏截图标识无效。');
    await _remove(id);
  });

  Future<void> clear({String? appId}) => _serial(() async {
    if (!await _folder.exists()) return;
    if (appId != null) {
      for (final capture in await _readList()) {
        if (capture.source?.appId == appId) await _remove(capture.id);
      }
      return;
    }
    await for (final entity in _folder.list(followLinks: false)) {
      if (entity is File &&
          (_captureId(entity, '.jpg') != null ||
              _captureId(entity, '.json') != null)) {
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
