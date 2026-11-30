import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import '../ox_file_picker_service.dart';
import 'ox_image_mime.dart';

const _side = 224;
const _maxSide = 8192;
const _maxPixels = 12 * 1024 * 1024;
const _maxBytes = OxFilePickerService.maxAttachmentBytes;
const _maxFrameBytes = 256 * 1024;
const _maxFrameSide = 960;
const _unreadable = FormatException('无法读取图片，请重新选择。');
const _invalidImage = FormatException('图片无法解码，请检查文件是否完整。');
const _invalidFrame = FormatException('无法解码视频帧。');

/// 将图片的首帧按显示方向转换为 SigLIP 2 的 RGB 张量。
/// 输出按 CHW 排列，形状为 3 × 224 × 224，数值范围为 [-1, 1]。
Future<Float32List> prepareWorkspaceVisionPixels(File source) async =>
    _preparePixels(await _decode(await _readImageFile(source)));

/// 将内存中的视频 JPEG 帧转换为同一格式的 RGB 张量。
Future<Float32List> prepareWorkspaceVisionFramePixels(Uint8List jpeg) async =>
    _preparePixels(await decodeWorkspaceVideoJpeg(jpeg));

/// 校验本机视频帧的编码类型及字节上限。
void checkWorkspaceVideoJpeg(Uint8List jpeg) {
  if (jpeg.length > _maxFrameBytes) {
    throw const FormatException('视频帧不能超过 256 KiB。');
  }
  if (jpeg.length < 5 ||
      oxImageMime(jpeg) != 'image/jpeg' ||
      jpeg[jpeg.length - 2] != 0xff ||
      jpeg.last != 0xd9) {
    throw _invalidFrame;
  }
}

/// 按显示方向解码受限 JPEG 帧。调用方负责释放返回的图像。
Future<ui.Image> decodeWorkspaceVideoJpeg(Uint8List jpeg) async {
  checkWorkspaceVideoJpeg(jpeg);
  return _decode(jpeg, videoFrame: true);
}

Future<Float32List> _preparePixels(ui.Image image) async {
  final width = image.width;
  final height = image.height;
  final ByteData? data;
  try {
    data = await image.toByteData(format: ui.ImageByteFormat.rawStraightRgba);
  } on Exception {
    throw _invalidImage;
  } finally {
    image.dispose();
  }
  if (data == null || data.lengthInBytes != width * height * 4) {
    throw _invalidImage;
  }
  final pixels = TransferableTypedData.fromList([Uint8List.sublistView(data)]);
  return Isolate.run(
    () =>
        _resizeAndNormalize(pixels.materialize().asUint8List(), width, height),
  );
}

Future<Uint8List> _readImageFile(File source) async {
  try {
    final before = await source.stat();
    if (before.type != FileSystemEntityType.file || before.size <= 0) {
      throw _unreadable;
    }
    if (before.size > _maxBytes) {
      throw const FormatException('图片文件不能超过 16 MiB。');
    }
    final handle = await source.open();
    try {
      final bytes = await handle.read(before.size + 1);
      final after = await source.stat();
      if (bytes.length != before.size ||
          after.type != before.type ||
          after.size != before.size ||
          after.modified != before.modified ||
          after.changed != before.changed) {
        throw const FormatException('图片在读取时已改变，请重新选择。');
      }
      return bytes;
    } finally {
      await handle.close();
    }
  } on FileSystemException {
    throw _unreadable;
  }
}

Future<ui.Image> _decode(Uint8List bytes, {bool videoFrame = false}) async {
  ui.ImmutableBuffer? buffer;
  ui.ImageDescriptor? descriptor;
  ui.Codec? codec;
  try {
    buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    descriptor = await ui.ImageDescriptor.encoded(buffer);
    _checkDimensions(descriptor.width, descriptor.height, videoFrame);
    codec = await descriptor.instantiateCodec();
    // Flutter 解码时应用 EXIF 方向。模型使用图像解码出的 RGB 分量。
    final image = (await codec.getNextFrame()).image;
    try {
      _checkDimensions(image.width, image.height, videoFrame);
      return image;
    } on FormatException {
      image.dispose();
      rethrow;
    }
  } on FormatException {
    rethrow;
  } on Exception {
    throw videoFrame ? _invalidFrame : _invalidImage;
  } finally {
    codec?.dispose();
    descriptor?.dispose();
    buffer?.dispose();
  }
}

void _checkDimensions(int width, int height, bool videoFrame) {
  final maxSide = videoFrame ? _maxFrameSide : _maxSide;
  if (width <= 0 ||
      height <= 0 ||
      width > maxSide ||
      height > maxSide ||
      width * height > _maxPixels) {
    if (videoFrame) {
      throw const FormatException('视频帧的宽或高不能超过 960 像素。');
    }
    throw const FormatException('图片像素超过检索上限，请缩小图片后再试。');
  }
}

const _weightBits = 22;
const _weightUnit = 1 << _weightBits;

// SigLIP 2 的 resample=2 对应 Pillow BILINEAR。缩小时扩大三角核，
// 让目标像素覆盖的原图像素参与插值，并在图像边缘重新归一化权重。
List<({int first, Int32List weights})> _bilinearKernels(int sourceSize) {
  final scale = sourceSize / _side;
  final radius = math.max(1.0, scale);
  final inverseRadius = 1 / radius;
  return List.generate(_side, (index) {
    final center = (index + 0.5) * scale - 0.5;
    final first = math.max(0, (center - radius).ceil());
    final last = math.min(sourceSize - 1, (center + radius).floor());
    final samples = List.generate(last - first + 1, (offset) {
      final distance = ((first + offset - center) * inverseRadius).abs();
      return math.max(0.0, 1 - distance);
    });
    final sum = samples.fold(0.0, (sum, weight) => sum + weight);
    final weights = Int32List(samples.length);
    for (var i = 0; i < samples.length; i++) {
      weights[i] = (samples[i] / sum * _weightUnit).round();
    }
    return (first: first, weights: weights);
  });
}

// 沿一个方向缩放并舍入到 8 位 RGB，供另一方向继续采样。
Uint8List _resizeAxis(
  Uint8List input,
  int width,
  int height,
  int channels, {
  required bool vertical,
}) {
  final kernels = _bilinearKernels(vertical ? height : width);
  final targetWidth = vertical ? width : _side;
  final targetHeight = vertical ? _side : height;
  final sampleStride = channels * (vertical ? width : 1);
  final rowStride = vertical ? 0 : width * channels;
  final columnStride = vertical ? channels : 0;
  final output = Uint8List(targetWidth * targetHeight * 3);
  for (var y = 0; y < targetHeight; y++) {
    final row = y * rowStride;
    for (var x = 0; x < targetWidth; x++) {
      final (:first, :weights) = kernels[vertical ? y : x];
      var position = row + x * columnStride + first * sampleStride;
      var red = _weightUnit ~/ 2;
      var green = _weightUnit ~/ 2;
      var blue = _weightUnit ~/ 2;
      for (final weight in weights) {
        red += input[position] * weight;
        green += input[position + 1] * weight;
        blue += input[position + 2] * weight;
        position += sampleStride;
      }
      final target = (y * targetWidth + x) * 3;
      output[target] = red >> _weightBits;
      output[target + 1] = green >> _weightBits;
      output[target + 2] = blue >> _weightBits;
    }
  }
  return output;
}

Float32List _resizeAndNormalize(Uint8List rgba, int width, int height) {
  // Pillow 13 在高度降幅大于宽度降幅两倍时先缩小高度。
  final verticalFirst = height > _side && height - _side > 2 * (width - _side);
  final first = _resizeAxis(rgba, width, height, 4, vertical: verticalFirst);
  final rgb = _resizeAxis(
    first,
    verticalFirst ? width : _side,
    verticalFirst ? _side : height,
    3,
    vertical: !verticalFirst,
  );
  const plane = _side * _side;
  final output = Float32List(3 * plane);
  for (var i = 0; i < plane; i++) {
    final pixel = i * 3;
    output[i] = rgb[pixel] * (2 / 255) - 1;
    output[plane + i] = rgb[pixel + 1] * (2 / 255) - 1;
    output[2 * plane + i] = rgb[pixel + 2] * (2 / 255) - 1;
  }
  return output;
}
