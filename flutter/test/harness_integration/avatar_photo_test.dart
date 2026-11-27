import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/ox_avatar_photo.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<List<int>> pixel(ui.Image image, int x, int y) async {
    final bytes = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
    final offset = (y * image.width + x) * 4;
    return [for (var i = 0; i < 3; i++) bytes.getUint8(offset + i)];
  }

  void color(List<int> actual, List<int> target) {
    for (var c = 0; c < 3; c++) {
      expect(actual[c], closeTo(target[c], 12));
    }
  }

  test('EXIF 旋转与镜像在预览和所选区域的实际 PNG 中一致', () async {
    const path = 'test/fixtures/avatars/';
    final rotated = await OxAvatarPhoto.read('${path}orientation-6.jpg');
    addTearDown(rotated.dispose);
    expect([rotated.width, rotated.height], [80, 40]);
    color(await pixel(rotated, 8, 8), [0, 0, 255]);
    color(await pixel(rotated, 70, 32), [0, 128, 0]);
    final mirror = await OxAvatarPhoto.read('${path}orientation-2.jpg');
    addTearDown(mirror.dispose);
    expect([mirror.width, mirror.height], [40, 80]);
    color(await pixel(mirror, 5, 8), [0, 128, 0]);
    color(await pixel(mirror, 33, 70), [0, 0, 255]);
    final region = OxAvatarPhoto.cropRect(
      const ui.Size(80, 40),
      const ui.Offset(74, 7),
      2,
    );
    expect(region, const ui.Rect.fromLTWH(60, 0, 20, 20));
    final selected = OxAvatarChoice.photo(
      await OxAvatarPhoto.render(rotated, region),
    );
    final root = Directory.systemTemp.createTempSync('ox-crop-');
    addTearDown(() => root.deleteSync(recursive: true));
    final state = '${root.path}/state.json';
    String? saved;
    expect(
      await selected.commit(state, (value) {
        saved = value;
        return true;
      }),
      isTrue,
    );
    final file = File(saved!.substring(6));
    expect(file.path, startsWith('$state.avatars/'));
    final result = await OxAvatarPhoto.read(file.path);
    addTearDown(result.dispose);
    expect([result.width, result.height], [20, 20]);
    color(await pixel(result, 10, 10), [255, 0, 0]);
    expect(await selected.commit(state, (_) => false), isFalse);
    expect(Directory('$state.avatars').listSync().length, 1);
    expect(file.existsSync(), isTrue);
  });

  test('全图和放大后在极端拖动时均保持正方形且完全在源图以内', () {
    for (final size in [
      const ui.Size(12000, 900),
      const ui.Size(350, 8800),
      const ui.Size(600, 600),
    ]) {
      for (final zoom in [.1, 1.0, 2.3, 4.0, 9.0]) {
        for (final center in [
          const ui.Offset(-20000, -20000),
          const ui.Offset(600, 700),
          const ui.Offset(80000, 80000),
        ]) {
          final r = OxAvatarPhoto.cropRect(size, center, zoom);
          expect(r.width, closeTo(r.height, .0001));
          expect(r.left, greaterThanOrEqualTo(0));
          expect(r.top, greaterThanOrEqualTo(0));
          expect(r.right, lessThanOrEqualTo(size.width));
          expect(r.bottom, lessThanOrEqualTo(size.height));
        }
      }
    }
  });
}
