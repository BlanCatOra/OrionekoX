import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/ox_file_picker_service.dart';
import 'package:orionekox/core/services/ox_wallpaper_photo.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('壁纸通道在读完、解码失败和超限时释放私有副本，另选与取消均保留相册原图', () async {
    final root = Directory.systemTemp.createTempSync('ox-wallpaper-channel-');
    addTearDown(() => root.deleteSync(recursive: true));
    final album = File('test/fixtures/avatars/orientation-6.jpg')
        .copySync('${root.path}/雪原 | 黄昏.jpg');
    final original = album.readAsBytesSync();
    final scratch = Directory('${root.path}/cache')..createSync();
    const channel = MethodChannel('orionekox/file_picker');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final released = <String>[];
    var mode = 'photo';
    var copies = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'pickWallpaper') {
        if (mode == 'cancel') return null;
        final copy = File('${scratch.path}/photo-${++copies}.tmp');
        if (mode == 'damaged') {
          copy.writeAsBytesSync([0x89, 0x50, 0x4e, 0x47, 1, 2, 3, 4]);
        } else if (mode == 'large') {
          final handle = copy.openSync(mode: FileMode.write);
          handle.truncateSync(OxFilePickerService.maxAttachmentBytes + 1);
          handle.closeSync();
        } else {
          album.copySync(copy.path);
        }
        return {'name': '雪原 | 黄昏.jpg', 'path': copy.path};
      }
      expect(call.method, 'releaseAvatarSource');
      final copy = File(call.arguments['path'] as String);
      expect(copy.parent.path, scratch.path);
      released.add(copy.path);
      copy.deleteSync();
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final picker = OxFilePickerService(useDesktopPicker: false);
    final first = (await OxWallpaperPhoto.pick(picker))!;
    final second = (await OxWallpaperPhoto.pick(picker))!;
    expect(first.name, '雪原 | 黄昏.jpg');
    expect(second.name, first.name);
    expect(second.bytes, original);
    expect(scratch.listSync(), isEmpty);
    for (final invalid in ['damaged', 'large']) {
      mode = invalid;
      await expectLater(OxWallpaperPhoto.pick(picker), throwsFormatException);
      expect(scratch.listSync(), isEmpty);
    }
    mode = 'cancel';
    expect(await OxWallpaperPhoto.pick(picker), isNull);
    expect(released.toSet(), hasLength(4));
    expect(copies, 4);
    expect(released, hasLength(copies));
    final saved = await second.apply(
      '${root.path}/state',
      () => true,
      (_) => true,
    );
    expect(File(saved!).readAsBytesSync(), original);
    expect(album.readAsBytesSync(), original);
  });
}
