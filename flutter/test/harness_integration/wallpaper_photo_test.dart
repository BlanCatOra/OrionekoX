import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/ox_file_picker_service.dart';
import 'package:orionekox/core/services/ox_wallpaper_photo.dart';

class _Picker extends OxFilePickerService {
  _Picker(this.result);

  final OxFilePickResult result;

  @override
  Future<OxFilePickResult> pickImages({
    bool allowMultiple = false,
    bool avatar = false,
  }) async {
    expect(allowMultiple, isFalse);
    return result;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory root;
  late String state;
  late Directory managed;
  final photo = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAIAAAACCAIAAAD91JpzAAAAEklEQVR4nGM8N7WMgYGBiQEMABauAd23znCQAAAAAElFTkSuQmCC',
  );

  setUp(() {
    root = Directory.systemTemp.createTempSync('ox-wallpaper-');
    state = '${root.path}/state.json';
    managed = Directory('$state.wallpapers');
  });
  tearDown(() => root.deleteSync(recursive: true));

  Future<OxWallpaperPhoto> pick(File file) async {
    return (await OxWallpaperPhoto.pick(
      _Picker(
        OxFilePickResult(
          outcome: OxPickOutcome.selected,
          files: [
            OxPickedFile(
              path: file.path,
              name: file.uri.pathSegments.last,
              sizeBytes: 1,
            ),
          ],
        ),
      ),
    ))!;
  }

  test('校验五种受支持图片，拒绝伪装、过大尺寸和过长动画', () async {
    final gif = base64Decode(
      'R0lGODdhAgACAIEAAM6VdgAAAAAAAAAAACwAAAAAAgACAAAIBgABCAQQEAA7',
    );
    for (final bytes in [
      photo,
      gif,
      base64Decode(
        'Qk1GAAAAAAAAADYAAAAoAAAAAgAAAAIAAAABABgAAAAAABAAAADEDgAAxA4AAAAAAAAAAAAAdpXOdpXOAAB2lc52lc4AAA==',
      ),
      base64Decode(
        'UklGRjYAAABXRUJQVlA4ICoAAACQAQCdASoCAAIAAUAmJZgCdLoAA5gA/u69n/FtI6FTq/+CC2o9MOfQAAA=',
      ),
      File('test/fixtures/avatars/orientation-6.jpg').readAsBytesSync(),
    ]) {
      await OxWallpaperPhoto.validate(bytes);
    }
    final wide = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAIAEAAAABCAIAAAAW69wJAAAANElEQVR4nO3BQQEAAAQEsFNaE7VkEsJ3W+10AAAAAAAAAAAAAAAAAAAAAAAAAAAAAACAfB0ugAHbaw/0kwAAAABJRU5ErkJggg==',
    );
    await expectLater(
      OxWallpaperPhoto.validate(wide),
      throwsA(
        isA<FormatException>().having((e) => e.message, '尺寸限制', contains('尺寸')),
      ),
    );
    final offset = gif.indexOf(0x2c);
    final frame = gif.sublist(offset, gif.length - 1);
    final animated = Uint8List.fromList([
      ...gif.take(offset),
      for (var i = 0; i < 361; i++) ...frame,
      0x3b,
    ]);
    await expectLater(
      OxWallpaperPhoto.validate(animated),
      throwsA(
        isA<FormatException>().having((e) => e.message, '帧数限制', contains('动画')),
      ),
    );
    for (final bytes in [
      Uint8List.fromList(utf8.encode('普通文本')),
      Uint8List.fromList(photo.take(16).toList()),
    ]) {
      await expectLater(
        OxWallpaperPhoto.persist(state, bytes),
        throwsFormatException,
      );
    }
    expect(managed.existsSync(), isFalse);
  });

  test('流式读取忽略选择器的过期长度，取消和读取失败均不保存', () async {
    final picker = _Picker(
      const OxFilePickResult(outcome: OxPickOutcome.cancelled),
    );
    expect(await OxWallpaperPhoto.pick(picker), isNull);
    final large = File('${root.path}/large.png');
    final handle = large.openSync(mode: FileMode.write);
    handle.truncateSync(OxWallpaperPhoto.maxBytes + 1);
    handle.closeSync();
    await expectLater(
      pick(large),
      throwsA(
        isA<FormatException>().having(
          (e) => e.message,
          '文件上限',
          contains('16 MiB'),
        ),
      ),
    );
    await expectLater(
      pick(File('${root.path}/missing.png')),
      throwsFormatException,
    );
    expect(managed.existsSync(), isFalse);
  });

  test('Linux 原生选择按名单返回路径，退出选择器保留原文件', () async {
    const channel = MethodChannel('orionekox/file_picker');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final original = File('${root.path}/两张 | 夏日.png')..writeAsBytesSync(photo);
    final service = OxFilePickerService(useDesktopPicker: true);
    List<String>? selection = [original.path];
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'pickImages');
      expect(call.arguments, {'allowMultiple': false});
      return selection;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final selected = (await OxWallpaperPhoto.pick(service))!;
    expect(selected.name, '两张 | 夏日.png');
    expect(selected.bytes, photo);
    expect(() => selected.bytes[0] = 0, throwsUnsupportedError);
    selection = null;
    expect(await OxWallpaperPhoto.pick(service), isNull);
    expect(original.readAsBytesSync(), photo);
    expect(managed.existsSync(), isFalse);
  });

  test('提交使用预览字节，撤销或更新草稿时保留现有共享图片', () async {
    final file = File('${root.path}/岩石 | 海岸.png')..writeAsBytesSync(photo);
    final draft = await pick(file);
    file.deleteSync();
    var checks = 0;
    expect(
      await draft.apply(state, () => ++checks == 1, (_) => fail('草稿已撤销')),
      isNull,
    );
    expect(managed.existsSync(), isFalse);
    expect(await draft.apply(state, () => true, (_) => false), isNull);
    expect(managed.listSync(), isEmpty);
    String? published;
    final target = await draft.apply(state, () => true, (path) {
      published = path;
      return true;
    });
    expect(published, '${managed.path}/${sha256.convert(photo)}.img');
    expect(target, published);
    expect(await draft.apply(state, () => true, (_) => false), isNull);
    expect(managed.listSync().single.path, published);
    expect(File(published!).readAsBytesSync(), photo);
  });

  test('同时写入按原始内容去重，原子修复同名损坏文件', () async {
    final paths = await Future.wait([
      OxWallpaperPhoto.persist(state, photo),
      OxWallpaperPhoto.persist(state, photo),
    ]);
    expect(paths.toSet(), hasLength(1));
    final canonical = File(paths.first);
    final modified = Uint8List.fromList(photo)..last = 0;
    canonical.writeAsBytesSync(modified);
    final input = Uint8List.fromList(photo);
    final saving = OxWallpaperPhoto.persist(state, input);
    input[0] = 0;
    expect(await saving, canonical.path);
    expect(managed.listSync().single.path, canonical.path);
    expect(canonical.readAsBytesSync(), photo);
  });

  test('受管目录不可链接到其他目录', () async {
    final elsewhere = Directory('${root.path}/other')..createSync();
    Link(managed.path).createSync(elsewhere.path);
    await expectLater(
      OxWallpaperPhoto.persist(state, photo),
      throwsA(isA<FileSystemException>()),
    );
    expect(elsewhere.listSync(), isEmpty);
  }, skip: Platform.isWindows);
}
