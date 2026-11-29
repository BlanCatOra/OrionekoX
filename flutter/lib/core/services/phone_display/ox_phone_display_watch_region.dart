import 'dart:typed_data';
import 'dart:ui' as ui;

/// 比较归一化观察区的原始像素，解码失败时由调用方返回当前画面。
Future<bool> oxPhoneDisplayRegionUnchanged(
  Uint8List reference,
  Uint8List current,
  ui.Rect region,
) async {
  ui.Image? before;
  ui.Image? after;
  try {
    before = await _decode(reference);
    after = await _decode(current);
    final width = before.width;
    final height = before.height;
    if (width != after.width || height != after.height) return false;
    final first = await before.toByteData();
    final second = await after.toByteData();
    if (first == null || second == null) return false;

    final left = (region.left * width).floor();
    final right = (region.right * width).ceil();
    final top = (region.top * height).floor();
    final bottom = (region.bottom * height).ceil();
    for (var y = top; y < bottom; y++) {
      final start = (y * width + left) * 4;
      final end = (y * width + right) * 4;
      for (var offset = start; offset < end; offset += 4) {
        if (first.getUint32(offset) != second.getUint32(offset)) return false;
      }
    }
    return true;
  } on Exception {
    return false;
  } finally {
    before?.dispose();
    after?.dispose();
  }
}

Future<ui.Image> _decode(Uint8List bytes) async {
  final codec = await ui.instantiateImageCodec(bytes);
  try {
    return (await codec.getNextFrame()).image;
  } finally {
    codec.dispose();
  }
}
