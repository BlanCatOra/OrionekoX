import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:orionekox/core/services/ox_persistence_service.dart';

/// 头像草稿只在提交资料时写入持久目录。
class OxAvatarChoice {
  const OxAvatarChoice(this.spec) : png = null;
  const OxAvatarChoice.photo(this.png) : spec = '';

  final String spec;
  final Uint8List? png;

  bool get isEmpty => spec.isEmpty && png == null;

  Future<bool> commit(
    String? statePath,
    FutureOr<bool> Function(String) apply,
  ) async {
    final value = await persist(statePath);
    var accepted = false;
    try {
      accepted = await apply(value);
      return accepted;
    } finally {
      if (!accepted && png != null) {
        final directory = File(value.substring('image:'.length)).parent;
        if (await directory.exists()) await directory.delete(recursive: true);
      }
    }
  }

  Future<String> persist(String? statePath) async {
    final bytes = png;
    if (bytes == null) return spec;
    if (statePath == null && Platform.isAndroid) {
      final files = await OxPersistenceService.queryNativeFilesDir();
      if (files == null) throw const FileSystemException('无法打开头像目录');
      statePath = '$files/orionekox_state.json';
    }
    final root = Directory(
      '${statePath ?? OxPersistenceService.resolveDefaultStatePath()}.avatars',
    );
    await root.create(recursive: true);
    final destination = await root.createTemp('avatar-');
    final image = File('${destination.path}/photo.png');
    try {
      await image.writeAsBytes(bytes, flush: true);
      return 'image:${image.path}';
    } on FileSystemException {
      if (await destination.exists()) await destination.delete(recursive: true);
      rethrow;
    }
  }
}

abstract final class OxAvatarPhoto {
  static const maxOutputSide = 1024;
  static const maxDecodeSide = 4096;
  static const maxDecodePixels = 4 * 1024 * 1024;

  static Future<ui.Image> read(String path) async =>
      _decode(await ui.ImmutableBuffer.fromFilePath(path));

  static Future<ui.Image> decode(Uint8List bytes) async =>
      _decode(await ui.ImmutableBuffer.fromUint8List(bytes));

  static Future<ui.Image> _decode(ui.ImmutableBuffer buffer) async {
    try {
      final descriptor = await ui.ImageDescriptor.encoded(buffer);
      try {
        final w = descriptor.width;
        final h = descriptor.height;
        final factor = math.min(
          1.0,
          math.min(
            maxDecodeSide / math.max(w, h),
            math.sqrt(maxDecodePixels / (w * h)),
          ),
        );
        final codec = await descriptor.instantiateCodec(
          targetWidth: math.max(1, (w * factor).floor()),
          targetHeight: math.max(1, (h * factor).floor()),
        );
        try {
          return (await codec.getNextFrame()).image;
        } finally {
          codec.dispose();
        }
      } finally {
        descriptor.dispose();
      }
    } finally {
      buffer.dispose();
    }
  }

  static ui.Rect cropRect(ui.Size size, ui.Offset center, double zoom) {
    final side = size.shortestSide / zoom.clamp(1.0, 4.0);
    final x = (center.dx - side / 2).clamp(0.0, size.width - side);
    final y = (center.dy - side / 2).clamp(0.0, size.height - side);
    return ui.Rect.fromLTWH(x, y, side, side);
  }

  static void paint(
    ui.Canvas canvas,
    ui.Image image,
    ui.Rect source,
    ui.Size viewport,
  ) {
    canvas.drawImageRect(
      image,
      source,
      ui.Offset.zero & viewport,
      ui.Paint()..filterQuality = ui.FilterQuality.medium,
    );
  }

  static Future<Uint8List> render(ui.Image image, ui.Rect source) async {
    final side = math.max(1, math.min(maxOutputSide, source.width.round()));
    final recorder = ui.PictureRecorder();
    paint(ui.Canvas(recorder), image, source, ui.Size.square(side.toDouble()));
    final picture = recorder.endRecording();
    try {
      final output = await picture.toImage(side, side);
      try {
        final data = await output.toByteData(format: ui.ImageByteFormat.png);
        if (data == null) throw StateError('无法保存头像图像');
        return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
      } finally {
        output.dispose();
      }
    } finally {
      picture.dispose();
    }
  }
}
