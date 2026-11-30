import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/attachments/ox_workspace_vision_pixels.dart';

const _side = 224;
const _plane = _side * _side;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  setUp(() => root = Directory.systemTemp.createTempSync('ox-vision-pixels-'));
  tearDown(() => root.deleteSync(recursive: true));

  File original(List<int> bytes) =>
      File('${root.path}/original')..writeAsBytesSync(bytes);

  test('首帧采用直通道 RGB，按 CHW 输出并归一化', () async {
    final png = await _png(2, 1, [0, 128, 0, 128, 255, 0, 153, 255]);
    final pixels = await prepareWorkspaceVisionPixels(original(png));

    expect(pixels.length, 3 * _plane);
    expect(pixels.every((pixel) => pixel.abs() <= 1), isTrue);
    expect(_pixel(pixels, 0, 0), [-1, 1, -1]);
    expect(_pixel(pixels, 223, 223), [1, -1, closeTo(0.2, 1e-7)]);
  });

  test('矩形 PNG 的放大和缩小匹配 Pillow BILINEAR', () async {
    // Pillow 13.0.0 将下列 RGB 图像缩放到 224 × 224 后的逐像素摘要。
    const fixtures = [
      (
        73,
        359,
        '16057f226ff5b3dd5663a517467cf237b5de3dd049d57b05862ac3b31ac1ac89',
      ),
      (
        530,
        307,
        'a2500b2fb2503490752191c171e33f2970e4fe54b77cec7bc343439a81d35500',
      ),
    ];
    for (final (width, height, digest) in fixtures) {
      final rgba = Uint8List(width * height * 4);
      for (var y = 0; y < height; y++) {
        for (var x = 0; x < width; x++) {
          final i = (y * width + x) * 4;
          rgba[i] = (x * 69 + y * 131 + (x * y) % 197) & 255;
          rgba[i + 1] = (x * 142 + y * 43 + (x ^ y) * 13) & 255;
          rgba[i + 2] = (x * 19 + y * 95 + (x * y) % 223) & 255;
          rgba[i + 3] = 255;
        }
      }
      final png = await _png(width, height, rgba);
      final pixels = await prepareWorkspaceVisionPixels(original(png));
      final rgb = Uint8List(3 * _plane);
      for (var i = 0; i < _plane; i++) {
        for (var c = 0; c < 3; c++) {
          rgb[i * 3 + c] = ((pixels[c * _plane + i] + 1) * 127.5).round();
        }
      }
      expect(
        sha256.convert(rgb).toString(),
        digest,
        reason: '$width × $height',
      );
    }
  });

  test('JPEG 的 EXIF 方向在缩放前生效', () async {
    final pixels = await prepareWorkspaceVisionPixels(
      original(base64Decode(_rotatedJpeg)),
    );

    expect(_pixel(pixels, 32, 32), _nearColor(-1, -1, 1));
    expect(_pixel(pixels, 192, 32), _nearColor(1, -1, -1));
    expect(_pixel(pixels, 32, 192), _nearColor(1, 1, -1));
    expect(_pixel(pixels, 192, 192), _nearColor(-1, 1, -1));
  });

  test('内存 JPEG 帧和图片文件使用相同的 SigLIP 张量格式', () async {
    final jpeg = base64Decode(_rotatedJpeg);
    final pixels = await prepareWorkspaceVisionFramePixels(jpeg);
    expect(pixels.length, 3 * _plane);
    expect(pixels.every((value) => value.abs() <= 1), isTrue);
    expect(
      pixels,
      orderedEquals(await prepareWorkspaceVisionPixels(original(jpeg))),
    );
  });

  test('内存帧要求完整 JPEG，并限制字节数和尺寸', () async {
    final jpeg = base64Decode(_rotatedJpeg);
    final png = await _png(1, 1, [255, 255, 255, 255]);
    for (final invalid in [
      png,
      Uint8List.sublistView(jpeg, 0, jpeg.length - 2),
      Uint8List.fromList([0xff, 0xd8, 0xff, 0xd9, 0xff, 0xd9]),
    ]) {
      await expectLater(
        prepareWorkspaceVisionFramePixels(invalid),
        _formatError('无法解码'),
      );
    }
    await expectLater(
      prepareWorkspaceVisionFramePixels(Uint8List(256 * 1024 + 1)),
      _formatError('256 KiB'),
    );
    final sof = jpeg.indexOf(0xc0);
    expect(jpeg[sof - 1], 0xff);
    // 修改 SOF 中的宽度，验证解码像素前会校验尺寸。
    ByteData.sublistView(jpeg).setUint16(sof + 6, 961);
    await expectLater(
      prepareWorkspaceVisionFramePixels(jpeg),
      _formatError('960 像素'),
    );
  });

  test('动态 GIF 使用首帧', () async {
    const gif =
        'R0lGODlhAQABAIEAAP8AAAAAAAAAAAAAACH/C05FVFNDQVBFMi4wAwEAAAAh+QQACgAA'
        'ACwAAAAAAQABAAAIBAABBAQAIfkEAQoAAQAsAAAAAAEAAQCBAP8AAAAAAAAAAAAACAQA'
        'AQQEADs=';
    final pixels = await prepareWorkspaceVisionPixels(
      original(base64Decode(gif)),
    );
    expect(_pixel(pixels, 112, 112), [1, -1, -1]);
  });

  test('编码大小超限、像素超限和损坏文件返回明确错误', () async {
    final file = original([0]);
    final handle = await file.open(mode: FileMode.append);
    try {
      await handle.truncate(16 * 1024 * 1024 + 1);
    } finally {
      await handle.close();
    }
    await expectLater(
      prepareWorkspaceVisionPixels(file),
      _formatError('16 MiB'),
    );

    // 8193 × 1 的 PNG 压缩后仅 74 字节，仍触发像素检查。
    const wide =
        'iVBORw0KGgoAAAANSUhEUgAAIAEAAAABAQAAAACx8nbzAAAAEUlEQVR42mNgGAWjYBSM'
        'XAAABAIAAWlqySsAAAAASUVORK5CYII=';
    await expectLater(
      prepareWorkspaceVisionPixels(original(base64Decode(wide))),
      _formatError('像素'),
    );
    await expectLater(
      prepareWorkspaceVisionPixels(original([1, 2, 3])),
      _formatError('无法解码'),
    );
  });
}

List<double> _pixel(Float32List pixels, int x, int y) {
  final i = y * _side + x;
  return [pixels[i], pixels[_plane + i], pixels[2 * _plane + i]];
}

List<Matcher> _nearColor(int red, int green, int blue) => [
  closeTo(red, 0.04),
  closeTo(green, 0.04),
  closeTo(blue, 0.04),
];

Matcher _formatError(String message) => throwsA(
  isA<FormatException>().having(
    (error) => error.message,
    'message',
    contains(message),
  ),
);

Future<Uint8List> _png(int width, int height, List<int> rgba) async {
  final buffer = await ui.ImmutableBuffer.fromUint8List(
    rgba is Uint8List ? rgba : Uint8List.fromList(rgba),
  );
  final descriptor = ui.ImageDescriptor.raw(
    buffer,
    width: width,
    height: height,
    pixelFormat: ui.PixelFormat.rgba8888,
  );
  final codec = await descriptor.instantiateCodec();
  final image = (await codec.getNextFrame()).image;
  try {
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    return Uint8List.sublistView(png!);
  } finally {
    image.dispose();
    codec.dispose();
    descriptor.dispose();
    buffer.dispose();
  }
}

// 32 × 16 的 JPEG，原始四角依次为红、绿、蓝、黄，EXIF Orientation 为 6。
const _rotatedJpeg =
    '/9j/4AAQSkZJRgABAQAAAQABAAD/4QAiRXhpZgAATU0AKgAAAAgAAQESAAMAAAABAAYAAAAA'
    'AAD/2wBDAAIBAQEBAQIBAQECAgICAgQDAgICAgUEBAMEBgUGBgYFBgYGBwkIBgcJBwYGCAsI'
    'CQoKCgoKBggLDAsKDAkKCgr/2wBDAQICAgICAgUDAwUKBwYHCgoKCgoKCgoKCgoKCgoKCgoK'
    'CgoKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCgoKCgr/wAARCAAQACADAREAAhEBAxEB/8QA'
    'FwABAQEBAAAAAAAAAAAAAAAAAAkICv/EABQQAQAAAAAAAAAAAAAAAAAAAAD/xAAXAQEBAQEA'
    'AAAAAAAAAAAAAAAACAoJ/8QAFBEBAAAAAAAAAAAAAAAAAAAAAP/aAAwDAQACEQMRAD8AxelN'
    '38AUoS2wrgINtpjqwA7FGANVAD//2Q==';
