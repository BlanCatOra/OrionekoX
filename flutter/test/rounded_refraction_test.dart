import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ox_glass/ox_glass.dart';

const _screen = Size(320, 190);
const _asset = 'packages/ox_glass/shaders/rounded_refraction.frag';

Future<ui.Image> _ruler({int dx = 0, int dy = 0}) {
  final width = _screen.width.toInt();
  final height = _screen.height.toInt();
  final pixels = Uint8List(width * height * 4);
  int ramp(int v) => ((v % 100) - 50).abs() * 5;
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      final i = (y * width + x) * 4;
      pixels[i] = ramp(x - dx);
      pixels[i + 1] = ramp(y - dy);
      pixels[i + 3] = 255;
    }
  }
  final result = Completer<ui.Image>();
  ui.decodeImageFromPixels(
    pixels,
    width,
    height,
    ui.PixelFormat.rgba8888,
    result.complete,
  );
  return result.future;
}

class _Frame {
  const _Frame(this.bytes, this.width, this.scale);
  final Uint8List bytes;
  final int width;
  final double scale;

  int channel(Offset point, int channel) =>
      bytes[((point.dy * scale).floor() * width + (point.dx * scale).floor()) *
              4 +
          channel];
}

void main() {
  for (final scale in [1.0, 2.625]) {
    testWidgets('圆角折射随底图移动，中心、外侧和前景字形逐像素保持 · DPR $scale', (tester) async {
      tester.view.devicePixelRatio = scale;
      tester.view.physicalSize = _screen * scale;
      addTearDown(tester.view.reset);
      final supported = ui.ImageFilter.isShaderFilterSupported;
      if (supported) {
        final program = await tester.runAsync(
          () => ui.FragmentProgram.fromAsset(_asset),
        );
        expect(program, isNotNull);
      }
      final texture = (await tester.runAsync(_ruler))!;
      final moved = (await tester.runAsync(() => _ruler(dx: 13, dy: 17)))!;
      addTearDown(texture.dispose);
      addTearDown(moved.dispose);

      final capture = GlobalKey();
      const bounds = Rect.fromLTWH(43, 71, 202, 64);
      const painted = SizedBox.expand(
        child: Align(
          alignment: Alignment.topCenter,
          child: Text(
            'Aa',
            style: TextStyle(fontSize: 14, color: Color(0xff0000ff)),
          ),
        ),
      );

      Future<_Frame> draw({
        required bool refract,
        required ui.Image background,
        Rect box = bounds,
        double radius = 26,
        double? captureScale,
        double? sheetProgress,
        Offset translation = Offset.zero,
      }) async {
        final pixelRatio = captureScale ?? scale;
        final pane = sheetProgress != null
            ? OxGlassScope(
                mode: refract ? OxBackdropMode.refractive : OxBackdropMode.blur,
                child: OxGlassReveal(
                  progress: sheetProgress,
                  child: const OxFrostedSheetSurface(
                    borderRadius: BorderRadius.only(
                      topLeft: Radius.circular(24),
                      topRight: Radius.circular(13),
                    ),
                    blurSigma: 5.5,
                    tintColor: Color(0x8afcf9f2),
                    fallbackColor: Color(0xfffcf9f2),
                    borderColor: Color(0x00000000),
                    highlightColor: Color(0x00000000),
                    shadowColor: Color(0x00000000),
                    child: painted,
                  ),
                ),
              )
            : refract
            ? OxRefractiveBackdrop(
                radius: radius,
                blurSigma: 5.5,
                child: painted,
              )
            : ClipRRect(
                borderRadius: BorderRadius.circular(radius),
                child: BackdropFilter(
                  filter: ui.ImageFilter.blur(sigmaX: 5.5, sigmaY: 5.5),
                  child: painted,
                ),
              );
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: RepaintBoundary(
              key: capture,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  RawImage(
                    image: background,
                    fit: BoxFit.fill,
                    filterQuality: FilterQuality.low,
                  ),
                  Positioned.fromRect(
                    rect: box,
                    child: Transform.translate(offset: translation, child: pane),
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final filters = tester.widgetList<BackdropFilter>(
          find.byType(BackdropFilter),
        );
        expect(
          filters.any(
            (filter) =>
                filter.filterConfig?.debugShortDescription ==
                'rounded refraction',
          ),
          refract && supported && sheetProgress != 0,
        );
        final boundary =
            capture.currentContext!.findRenderObject()!
                as RenderRepaintBoundary;
        return (await tester.runAsync(() async {
          final image = await boundary.toImage(pixelRatio: pixelRatio);
          try {
            final data = await image.toByteData(
              format: ui.ImageByteFormat.rawRgba,
            );
            return _Frame(data!.buffer.asUint8List(), image.width, pixelRatio);
          } finally {
            image.dispose();
          }
        }))!;
      }

      final plain = await draw(refract: false, background: texture);
      final lens = await draw(refract: true, background: texture);
      final translated = await draw(refract: true, background: moved);

      const sheet = Rect.fromLTWH(36, 54, 220, 80);
      for (final translation in [Offset.zero, const Offset(0, 12)]) {
        final box = sheet.shift(translation);
        final still = await draw(
          refract: false,
          background: texture,
          box: sheet,
          sheetProgress: 0.62,
          translation: translation,
        );
        final revealed = await draw(
          refract: true,
          background: texture,
          box: sheet,
          sheetProgress: 0.62,
          translation: translation,
        );
        if (!supported) {
          expect(revealed.bytes, orderedEquals(still.bytes));
          continue;
        }
        final top = Offset(box.left + 55, box.top + 4);
        final bottom = Offset(box.left + 68, box.bottom - 4);
        final center = Offset(box.center.dx, box.center.dy + 7);
        expect(revealed.channel(top, 1) - still.channel(top, 1), greaterThan(3));
        expect(revealed.channel(bottom, 1) - still.channel(bottom, 1), greaterThan(3));
        for (var channel = 0; channel < 4; channel++) {
          expect(revealed.channel(center, channel), still.channel(center, channel));
        }
      }

      if (!supported) {
        expect(lens.bytes, orderedEquals(plain.bytes));
        expect(
          translated.channel(const Offset(107, 74), 1),
          isNot(lens.channel(const Offset(107, 74), 1)),
        );
        return;
      }

      // 绿通道标注纵坐标，红通道标注横坐标。比较位于同一条法线上的底图采样。
      void expectInward(
        _Frame original,
        _Frame refracted,
        Offset at,
        Offset inward,
        int channel,
      ) {
        final observed = refracted.channel(at, channel);
        final straight = original.channel(at, channel);
        final curved = original.channel(at + inward, channel);
        expect((observed - straight).abs(), greaterThan(10));
        expect((observed - curved).abs(), lessThanOrEqualTo(4));
      }

      expectInward(plain, lens, const Offset(107, 74), const Offset(0, 4), 1);
      expectInward(plain, lens, const Offset(160, 131), const Offset(0, -4), 1);
      expectInward(plain, lens, const Offset(241, 106), const Offset(-4, 0), 0);
      final corner = const Offset(51, 81);
      expect(
        lens.channel(corner, 1) - plain.channel(corner, 1),
        greaterThan(6),
      );
      expect(
        (lens.channel(corner, 0) - plain.channel(corner, 0)).abs(),
        greaterThan(1),
      );
      expect(
        (translated.channel(const Offset(107, 74), 1) -
                lens.channel(const Offset(107, 74), 1))
            .abs(),
        greaterThan(50),
      );

      var glyphPixels = 0;
      var glyphDifferences = 0;
      var centerDelta = 0;
      var exteriorDelta = 0;
      for (var p = 0; p < plain.bytes.length; p += 4) {
        final x = ((p ~/ 4) % plain.width + 0.5) / scale;
        final y = ((p ~/ 4) ~/ plain.width + 0.5) / scale;
        if (plain.bytes[p + 2] > 160) glyphPixels++;
        if (plain.bytes[p + 2] != lens.bytes[p + 2] ||
            lens.bytes[p + 2] != translated.bytes[p + 2]) {
          glyphDifferences++;
        }
        final center = x > 78 && x < 210 && y > 88 && y < 118;
        final outside = !bounds.inflate(1).contains(Offset(x, y));
        if (center || outside) {
          for (var c = 0; c < 4; c++) {
            final delta = (plain.bytes[p + c] - lens.bytes[p + c]).abs();
            if (center && delta > centerDelta) centerDelta = delta;
            if (outside && delta > exteriorDelta) exteriorDelta = delta;
          }
        }
      }
      expect(glyphPixels, greaterThan(25));
      expect(glyphDifferences, 0);
      expect(centerDelta, lessThanOrEqualTo(1));
      expect(exteriorDelta, 0);
      expect(tester.hasRunningAnimations, isFalse);

      for (final snapshotScale in [scale * 0.5, scale * 1.5]) {
        final small = await draw(
          refract: true,
          background: texture,
          captureScale: snapshotScale,
        );
        final original = await draw(
          refract: false,
          background: texture,
          captureScale: snapshotScale,
        );
        final at = const Offset(107, 74);
        expect(
          (small.channel(at, 1) - original.channel(at, 1)).abs(),
          lessThanOrEqualTo(1),
        );
      }
      const multiline = Rect.fromLTWH(18, 33, 263, 88);
      final resized = await draw(
        refract: true,
        background: texture,
        box: multiline,
        radius: 22,
      );
      final resizedPlain = await draw(
        refract: false,
        background: texture,
        box: multiline,
        radius: 22,
      );
      expectInward(
        resizedPlain,
        resized,
        const Offset(92, 36),
        const Offset(0, 4),
        1,
      );
    });
  }
}
