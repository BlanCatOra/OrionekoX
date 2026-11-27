import 'dart:convert';
import 'dart:io';
import 'dart:typed_data' show Endian;

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/design_tokens/ox_skin_document.dart';
import 'package:orionekox/core/design_tokens/ox_skin_importer.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/services/ox_wallpaper_photo.dart';
import 'package:orionekox/core/services/settings/ox_skin_transfer.dart';
import 'package:orionekox/core/services/settings/ox_theme_skin_service.dart';
import 'package:orionekox/features/appearance/appearance_state.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late String a, b;
  late OxThemeSkinService sender, receiver;
  final original = File('test/fixtures/avatars/orientation-6.jpg')
      .readAsBytesSync();
  const variant = OxThemeVariant.paperInk;
  Directory photos(String state) => Directory('$state.wallpapers');

  setUp(() {
    root = Directory.systemTemp.createTempSync('ox-skin-transfer-');
    a = '${root.path}/A/state.json';
    b = '${root.path}/B/state.json';
    sender = OxThemeSkinService.fromStatePath(a);
    receiver = OxThemeSkinService.fromStatePath(b);
  });
  tearDown(() {
    sender.dispose();
    receiver.dispose();
    root.deleteSync(recursive: true);
  });

  test('交付 JSON 后卸载来源，再预览、取消、保存和冷启动，保留接收端预设与扩展', () async {
    final from = await OxWallpaperPhoto.persist(a, original);
    final extra = {
      'unmappedRole': {
        'label': '春夜',
        'image': 'images/portrait.png',
        'flag': null,
      },
    };
    final config = OxAppearanceConfig.forVariant(variant)
        .copyWith(customWallpaperPath: from);
    final foreign = OxSkinDocument(extensions: extra);
    sender.saveCommitted(variant: variant, config: config, document: foreign);
    receiver.saveRevisionAsPreset(
      name: '院中',
      variant: variant,
      config: OxAppearanceConfig.forVariant(variant),
    );
    final before = jsonEncode(receiver.presets.single.toJson());
    final transfer = await sender.exportTheme();
    final wire = jsonDecode(transfer.json);
    expect(transfer.json, isNot(contains(root.path)));
    expect(
      base64Decode(
        (wire['shell']['background']['image'] as String).split(',').last,
      ),
      original,
    );
    File(a).parent.renameSync('${root.path}/offline');
    final preview = await receiver.importForPreview(transfer.json);
    expect(preview.wallpaper!.bytes, original);
    expect(photos(b).existsSync(), isFalse);
    expect(receiver.savedSnapshot, isNull);
    expect(jsonEncode(receiver.presets.single.toJson()), before);
    final retry = await receiver.importForPreview(transfer.json);
    final saved = await retry.wallpaper!.apply(
      b,
      () => true,
      (path) => receiver
          .saveCommitted(
            variant: retry.baseVariant,
            config: retry.config.copyWith(customWallpaperPath: path),
            document: retry.document,
          )
          .ok,
    );
    expect(File(saved!).parent.path, photos(b).path);
    final cold = OxThemeSkinService.fromStatePath(b)..restore();
    addTearDown(cold.dispose);
    expect(
      File(cold.savedSnapshot!.config.customWallpaperPath!).readAsBytesSync(),
      original,
    );
    final reexported = await cold.exportTheme();
    expect(
      jsonDecode(reexported.json)['extensions']['unmappedRole'],
      extra['unmappedRole'],
    );
    expect(
      jsonDecode(reexported.json)['shell']['background']['image'],
      wire['shell']['background']['image'],
    );
    expect(jsonEncode(cold.presets.single.toJson()), before);
  });

  test('有效外部照片、损坏的受管摘要和符号链接均不会借主题导出私有文件', () async {
    final outside = File('${root.path}/private.jpg')
      ..writeAsBytesSync(original);
    final config = OxAppearanceConfig.forVariant(variant).copyWith(
      customWallpaperPath: outside.path,
      customFontPath: '${root.path}/font.otf',
    );
    final result = await sender.exportTheme(
      config: config,
      document: OxSkinDocument(
        extensions: {
          'unavailableWallpaperImage': outside.path,
          'unavailableFontPath': '${root.path}/stale.ttf',
          'plugin': {'image': 'local-text-only'},
        },
      ),
    );
    expect(result.needsReselection, isTrue);
    expect(result.json, isNot(contains(root.path)));
    expect(result.json, contains('local-text-only'));
    final legacy = await receiver.importForPreview(
      jsonEncode({'backgroundImage': outside.path, 'customField': '保留'}),
    );
    expect(legacy.config.customWallpaperPath, isNull);
    expect(
      legacy.importResult!.unavailableAssets.single.requested,
      outside.path,
    );
    final managed = File(await OxWallpaperPhoto.persist(a, original));
    managed.writeAsBytesSync([0, 1, 2]);
    await expectLater(
      sender.exportSkinJson(
        config: config.copyWith(customWallpaperPath: managed.path),
      ),
      throwsA(isA<OxSkinImportException>()),
    );
    if (!Platform.isWindows) {
      managed.deleteSync();
      Link(managed.path).createSync(outside.path);
      await expectLater(
        sender.exportSkinJson(
          config: config.copyWith(customWallpaperPath: managed.path),
        ),
        throwsA(isA<OxSkinImportException>()),
      );
    }
    expect(outside.readAsBytesSync(), original);
    expect(photos(b).existsSync(), isFalse);
  });

  test('不完整图片、类型错配和未知 data URI 均不改动生效配置', () async {
    for (final uri in [
      'data:image/jpeg;base64,!!!!',
      'data:image/png;base64,${base64Encode(original)}',
      'data:,',
      'data:image/png;base64,iVBORw0KGgo=',
    ]) {
      final text = jsonEncode({
        'schema': 'oxskin/1',
        'target': 'oxui',
        'shell': {
          'background': {'image': uri},
        },
      });
      await expectLater(
        receiver.importForPreview(text),
        throwsA(isA<OxSkinImportException>()),
      );
    }
    expect(receiver.savedSnapshot, isNull);
    expect(photos(b).existsSync(), isFalse);
  });

  test('近 16 MiB 原始图片可通过系统 JSON 文件往返，剪贴板保留小文本用途', () async {
    const w = 2048, h = 2730, header = 54;
    final data = Uint8List(header + w * h * 3);
    final bmp = ByteData.sublistView(data);
    bmp.setUint16(0, 0x424d);
    bmp.setUint32(2, data.length, Endian.little);
    bmp.setUint32(10, header, Endian.little);
    bmp.setUint32(14, 40, Endian.little);
    bmp.setInt32(18, w, Endian.little);
    bmp.setInt32(22, h, Endian.little);
    bmp.setUint16(26, 1, Endian.little);
    bmp.setUint16(28, 24, Endian.little);
    final hash = sha256.convert(data);
    final owned = await OxWallpaperPhoto.persist(a, data);
    final transfer = await sender.exportTheme(
      config: OxAppearanceConfig.forVariant(variant)
          .copyWith(customWallpaperPath: owned),
    );
    expect(transfer.canCopy, isFalse);
    expect(transfer.json.length, greaterThan(OxSkinTransfer.maxTextBytes));
    final doc = File('${root.path}/near-limit.json');
    await doc.writeAsString(transfer.json);
    const picker = MethodChannel('orionekox/file_picker');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(picker, (call) async {
      expect(call.method, 'pickFiles');
      expect(call.arguments, {
        'allowMultiple': false,
        'extensions': ['json'],
      });
      return [doc.path];
    });
    addTearDown(() => messenger.setMockMethodCallHandler(picker, null));
    final read = (await receiver.pickImportJson())!;
    final imported = await receiver.importForPreview(read);
    expect(sha256.convert(imported.wallpaper!.bytes), hash);
    expect(photos(b).existsSync(), isFalse);
  }, skip: !Platform.isLinux);
}
