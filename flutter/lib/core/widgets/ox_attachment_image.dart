import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show SynchronousFuture;
import 'package:flutter/painting.dart';
import 'package:orionekox/core/services/attachments/ox_attachment_text.dart';

enum OxImageReadError implements Exception {
  changed('原图已更改'),
  missing('找不到原图'),
  tooManyPixels('图片尺寸过大'),
  tooLarge('图片超过 16 MiB');

  const OxImageReadError(this.label);
  final String label;
}

/// Cache only a decoded frame. A different attachment at the same path never
/// shares this cache entry, and the cache key holds no encoded image bytes.
class OxAttachmentImage extends ImageProvider<OxAttachmentImage> {
  const OxAttachmentImage(
    this.path,
    this.digest,
    this.size, {
    this.full = false,
  });
  final String path;
  final String digest;
  final int size;
  final bool full;

  @override
  Future<OxAttachmentImage> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(
    OxAttachmentImage key,
    ImageDecoderCallback decode,
  ) => MultiFrameImageStreamCompleter(codec: _decode(decode), scale: 1);

  // Read and hash off the UI isolate. Serializing codec setup avoids holding
  // many compressed buffers while scrolling through attachments.
  static Future<void>? _pending;

  Future<ui.Codec> _decode(ImageDecoderCallback decode) async {
    final previous = _pending;
    final done = Completer<void>();
    _pending = done.future;
    try {
      if (previous != null) await previous;
      final bytes = await Isolate.run(_read);
      return await decode(
        await ui.ImmutableBuffer.fromUint8List(bytes),
        getTargetSize: (w, h) {
          if (w * h > 64 * 1024 * 1024) throw OxImageReadError.tooManyPixels;
          final edge = full ? 4096 : 480;
          if (math.max(w, h) <= edge) {
            return ui.TargetImageSize(width: w, height: h);
          }
          return w >= h
              ? ui.TargetImageSize(
                  width: edge,
                  height: math.max(1, h * edge ~/ w),
                )
              : ui.TargetImageSize(
                  width: math.max(1, w * edge ~/ h),
                  height: edge,
                );
        },
      );
    } catch (_) {
      PaintingBinding.instance.imageCache.evict(this);
      rethrow;
    } finally {
      if (identical(_pending, done.future)) _pending = null;
      done.complete();
    }
  }

  Uint8List _read() {
    final file = File(path);
    if (file.statSync().type != FileSystemEntityType.file) {
      throw OxImageReadError.missing;
    }
    final handle = file.openSync();
    try {
      final length = handle.lengthSync();
      if (size >= 0 && length != size) throw OxImageReadError.changed;
      if (length > OxAttachmentText.limit) throw OxImageReadError.tooLarge;
      final data = handle.readSync(length);
      if (data.length != length ||
          handle.readByteSync() != -1 ||
          sha256.convert(data).toString() != digest) {
        throw OxImageReadError.changed;
      }
      return data;
    } finally {
      handle.closeSync();
    }
  }

  @override
  bool operator ==(Object other) =>
      other is OxAttachmentImage &&
      other.path == path &&
      other.digest == digest &&
      other.size == size &&
      other.full == full;

  @override
  int get hashCode => Object.hash(path, digest, size, full);
}
