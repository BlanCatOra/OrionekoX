import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/design_tokens/ox_appearance_types.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/services/backup/ox_backup_wallpaper.dart';
import 'package:orionekox/core/services/settings/ox_legacy_skin_presets.dart';
import 'package:orionekox/core/services/settings/ox_skin_fonts.dart';
import 'package:orionekox/core/services/settings/ox_theme_skin_service.dart';

const stateKey = OxLegacySkinPresets.stateKey;
const appFiles = '/data/user/0/io.github.blancatora.orionekox/files';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late Directory files;
  late String statePath;

  setUp(() {
    root = Directory.systemTemp.createTempSync('ox-legacy-appearance-');
    files = Directory('${root.path}/source/files')..createSync(recursive: true);
    statePath = '${root.path}/current/state.json';
  });
  tearDown(() => root.deleteSync(recursive: true));

  File put(String name, Object value) {
    final file = File('${files.path}/$name')..createSync(recursive: true);
    if (value is List<int>) {
      file.writeAsBytesSync(value);
    } else {
      file.writeAsStringSync(jsonEncode(value));
    }
    return file;
  }

  test('旧快照按确证归属保存为可选预设，缺件不影响配置', () async {
    final image = File('test/fixtures/avatars/orientation-6.jpg')
        .readAsBytesSync();
    put('oxagents/river/agent.json', {'id': 'river', 'name': 'River'});
    put('oxagents/river/background.jpg', image);
    put('oxagents/invalid/background.png', <int>[1, 2, 3]);
    put('ox_chat_dialogs/dialog_-82.json', {
      'mode': 'custom',
      'backgroundMode': 'image',
      'backgroundImage': '$appFiles/oxagents/river/background.jpg',
      'backgroundArgb': -15263459,
      'outBubbleArgb': 0xff225d60,
      'fontPath': '$appFiles/oxfonts/chat_absent.ttf',
      'codeFontPath': '/unrelated/folder/code.ttf',
    });
    put('ox_chat_dialogs/dialog_31.json', {
      'mode': 'custom',
      'backgroundArgb': 0xff39595d,
      'backgroundImage': '/unrelated/files/oxagents/river/background.jpg',
    });
    put('ox_chat_dialogs/chat_31.json', {'backgroundArgb': 0xff6f969a});
    var input = files;
    if (!Platform.isWindows) {
      final sourceAlias = Link('${root.path}/source-alias')
        ..createSync(files.path);
      input = Directory(sourceAlias.path);
      Link('${files.path}/ox_chat_dialogs/dialog_90.json')
          .createSync('${files.path}/ox_chat_dialogs/dialog_31.json');
    }
    final plan = await OxLegacySkinPresets.read(
      files: input,
      globalPreferences: {
        'mode': 'custom',
        'background_mode': 'gradient',
        'background': 0xff29413f,
        'background2': 0xff3c645d,
        'gradient_index': 1,
        'font_scale': 1.2,
        'text_color': 0,
        'foreground': 'unrelated',
      },
    );
    expect(plan.count, 4);
    expect(plan.unavailableAssets, 4);
    expect(Directory('$statePath.wallpapers').existsSync(), isFalse);
    final service = OxThemeSkinService.fromStatePath(statePath);
    addTearDown(service.dispose);
    const variant = OxThemeVariant.paperInk;
    final before = service.saveCommitted(
      variant: variant,
      config: OxAppearanceConfig.forVariant(variant)
          .copyWith(accentHex: 0xff097a6d),
    );
    final controller = OxThemeController();
    addTearDown(controller.dispose);
    final merged = <String, dynamic>{'wallpaperPreset': '早春'};
    final stage = await plan.stage(statePath: statePath, merged: merged);
    expect(stage.added, 4);
    expect(stage.unavailableAssets, 4);
    expect(service.presets, isEmpty);
    final fresh = OxThemeSkinService.fromStatePath(statePath)
      ..restore(controller: controller, legacyPresets: merged[stateKey]);
    addTearDown(fresh.dispose);
    expect(
      fresh.savedSnapshot!.config.accentHex,
      before.snapshot!.config.accentHex,
    );
    expect(merged['wallpaperPreset'], '早春');
    final global = fresh.presets.singleWhere((row) => row.name == '旧版全局外观');
    expect(global.config.canvasHex, 0xff29413f);
    expect(global.config.canvasSecondaryHex, 0xff3c645d);
    expect(global.config.fontScale, 1.2);
    expect(
      global.config.inkHex,
      OxAppearanceConfig.forVariant(global.baseVariant).inkHex,
    );
    final group = fresh.presets.singleWhere((row) => row.name == '旧版对话 -82');
    expect(group.config.bubbleOutHex, 0xff225d60);
    expect(group.config.customWallpaperPath, isNotNull);
    expect(group.config.customFontPath, isNull);
    final owner = fresh.presets.singleWhere(
      (row) => row.name == '旧版 Agent 壁纸 · River',
    );
    expect(owner.config.customWallpaperPath, group.config.customWallpaperPath);
    expect(File(owner.config.customWallpaperPath!).readAsBytesSync(), image);
    final ambiguous = fresh.presets.singleWhere((row) => row.name == '旧版对话 31');
    expect(ambiguous.config.customWallpaperPath, isNull);
    expect(ambiguous.config.canvasHex, 0xff39595d);
    expect(jsonEncode(merged), isNot(contains(appFiles)));
    expect(jsonEncode(merged), isNot(contains('/unrelated')));
    final active = <String, dynamic>{
      'customWallpaperPath': owner.config.customWallpaperPath,
    };
    expect(OxBackupWallpaper(statePath).embed(active), isFalse);
    expect(
      base64Decode((active['wallpaperImage'] as Map)['data'] as String),
      image,
    );
    final repeat = await plan.stage(statePath: statePath, merged: merged);
    expect(repeat.added, 0);

    expect(fresh.deletePreset(group.id), isTrue);
    fresh.restore(controller: controller, legacyPresets: merged[stateKey]);
    expect(fresh.presets.map((preset) => preset.id), isNot(contains(group.id)));
    expect(
      fresh.snapshotLegacyPresets().any((preset) => preset['id'] == group.id),
      isFalse,
    );
    expect(fresh.savedSnapshot!.config.accentHex, 0xff097a6d);
  });

  test('受管预设可便携导出，坏原件单独标记，失败回收本批文件', () async {
    final wallpaper = File('test/fixtures/avatars/orientation-6.jpg')
        .readAsBytesSync();
    final font = File('assets/fonts/IBMPlexSans-Regular.ttf').readAsBytesSync();
    put('oxagents/river/background.jpg', wallpaper);
    put('oxfonts/chat_123.ttf', font);
    put('ox_chat_dialogs/dialog_8.json', {
      'mode': 'custom',
      'backgroundMode': 'image',
      'backgroundImage': '$appFiles/oxagents/river/background.jpg',
      'fontPath': '$appFiles/oxfonts/chat_123.ttf',
      'codeFontPath': '$appFiles/oxfonts/chat_123.ttf',
      'outBubbleArgb': 0xff22664a,
    });
    final plan = await OxLegacySkinPresets.read(
      files: files,
      globalPreferences: const {},
    );
    final state = <String, dynamic>{};
    final stage = await plan.stage(statePath: statePath, merged: state);
    expect(stage.added, 2);
    expect(stage.unavailableAssets, 0);
    final service = OxThemeSkinService.fromStatePath(statePath)
      ..restore(legacyPresets: state[stateKey]);
    addTearDown(service.dispose);
    final snapshot = service.snapshotLegacyPresets();
    final dialog = service.presets.first;
    expect(OxSkinFont.familyAtPath(dialog.config.customFontPath), isNotNull);
    expect(dialog.config.customCodeFontPath, dialog.config.customFontPath);
    final wire = (await Isolate.run(
      () => OxLegacySkinPresets.exportForBackup(snapshot, statePath: statePath),
    ))!;
    expect((wire['files'] as Map).length, 2);
    expect(jsonEncode(wire), isNot(contains(root.path)));
    expect(OxLegacySkinPresets.fromBackup(wire).count, 2);
    final limit = OxLegacySkinPresets.exportForBackup(
      snapshot,
      statePath: statePath,
      maxAssetBytes: 0,
    )!;
    expect(limit['files'], isEmpty);
    expect(OxLegacySkinPresets.fromBackup(limit).unavailableAssets, 4);
    final port = OxLegacySkinPresets.fromBackup(wire);
    final anotherState = <String, dynamic>{'current': 'Local palette'};
    final another = '${root.path}/portable/state.json';
    final staged = await port.stage(statePath: another, merged: anotherState);
    final presets = OxLegacySkinPresets.stored(
      anotherState[stateKey],
      statePath: another,
    ).toList();
    expect(
      File(presets.first.config.customWallpaperPath!).readAsBytesSync(),
      wallpaper,
    );
    expect(File(presets.first.config.customFontPath!).readAsBytesSync(), font);
    expect(presets.first.config.bubbleOutHex, 0xff22664a);
    await staged.rollback();
    await staged.rollback();
    expect(anotherState, {'current': 'Local palette'});
    expect(Directory('$another.wallpapers').listSync(recursive: true), isEmpty);
    expect(
      Directory('$another.theme-fonts').listSync(recursive: true),
      isEmpty,
    );
    expect(
      File(dialog.config.customWallpaperPath!).readAsBytesSync(),
      wallpaper,
    );

    final tampered = jsonDecode(jsonEncode(wire)) as Map;
    final photo = (tampered['items'] as List).first['wallpaper'];
    (tampered['files'] as Map)[photo] = 'invalid bytes';
    final damaged = OxLegacySkinPresets.fromBackup(tampered);
    expect(damaged.count, 2);
    expect(damaged.unavailableAssets, 2);
    final recovered = <String, dynamic>{};
    final stageDamaged = await damaged.stage(
      statePath: another,
      merged: recovered,
    );
    final fallback = OxLegacySkinPresets.stored(
      recovered[stateKey],
      statePath: another,
    ).first;
    expect(fallback.config.customWallpaperPath, isNull);
    expect(fallback.config.bubbleOutHex, 0xff22664a);
    expect(File(fallback.config.customCodeFontPath!).readAsBytesSync(), font);
    await stageDamaged.rollback();
    await stage.rollback();
  });
}
