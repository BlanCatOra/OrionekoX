import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/backup/ox_backup_service.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/ox_wallpaper_photo.dart';
import 'package:orionekox/core/services/home_apps/ox_home_apps_store.dart';

const _image =
    'iVBORw0KGgoAAAANSUhEUgAAAAgAAAAICAIAAABLbSncAAAAIElEQVR4nGN0KW9kwAaYsIoSIXFwQhd2CfuCMmrZgQkAPbQETBr7MykAAAAASUVORK5CYII=';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late OxAppProviders source, other;
  String path(String name) => '${root.path}/$name/state.json';
  OxAppProviders open(String name) =>
      OxAppProviders(persistence: OxPersistenceService(filePath: path(name)));
  setUp(() {
    root = Directory.systemTemp.createTempSync('wallpaper-backup-');
    source = open('source');
    other = open('other');
  });
  tearDown(() {
    source.dispose();
    other.dispose();
    root.deleteSync(recursive: true);
  });

  test('陪伴全量备份带走图像，异机恢复后按最后一处引用回收', () async {
    final bytes = base64Decode(_image);
    final selected = await OxWallpaperPhoto.persist(path('source'), bytes, companion: true);
    for (final id in ['moon', 'sun']) {
      source.homeAppsStore.add(OxHomeApp(id:id, type:OxHomeAppType.desktopPet, title:id, content:'image:$selected'));
    }
    source.persistNow();
    final document = await source.backupService.exportDocument(OxBackupScope.all);
    expect(document.missingCompanionPhotos, 0);
    expect(document.json, isNot(contains(selected)));
    expect(jsonDecode(document.json)['data']['companionImages'], hasLength(1));
    await File(selected).delete();
    final preview = await other.backupService.preflightDocument(document.json);
    expect(preview.ok, isTrue, reason:preview.message);
    await other.importBackupJson(document.json);
    final cards = other.homeAppsStore.apps;
    expect(cards, hasLength(2));
    expect(cards.first.content, equals(cards.last.content));
    final managed = File(cards.first.content.substring(6));
    expect(managed.readAsBytesSync(), bytes);
    expect(managed.path, startsWith('${path('other')}.companions'));
    other.homeAppsStore.remove('sun');
    other.persistNow();
    expect(managed.existsSync(), isTrue);
    other.homeAppsStore.remove('moon');
    other.persistNow();
    expect(managed.existsSync(), isFalse);
  });

  for (final scope in [OxBackupScope.settingsOnly, OxBackupScope.all]) {
    test('${scope.label}带走壁纸像素、各页强度与作用范围', () async {
      other.updateWallpaperBlurRadius(2);
      other.updateWallpaperBlurRadius(0);
      await other.flushPersistence(throwOnError: true);
      final bytes = base64Decode(_image);
      final selected = await OxWallpaperPhoto.persist(path('source'), bytes);
      source.updateCustomWallpaperPath(selected);
      source.setWallpaperScope('chat');
      source.updatePageBackgroundIntensity('terminal', 0.3);
      source.updateWallpaperBlurRadius(4);
      final document = await source.backupService.exportDocument(scope);
      final data = jsonDecode(document.json)['data'] as Map;
      expect(data.containsKey('customWallpaperPath'), isFalse);
      expect(document.json, isNot(contains('${root.path}/source')));
      final image = data['wallpaperImage'] as Map;
      expect(image['sha256'], sha256.convert(bytes).toString());
      expect(base64Decode(image['data'] as String), bytes);
      await File(selected).delete();
      final preview = await other.backupService.preflightDocument(
        document.json,
      );
      expect(preview.ok, isTrue, reason: preview.message);
      expect(preview.hasWallpaper, isTrue);
      if (scope == OxBackupScope.settingsOnly) {
        expect(preview.settingsOnly, isTrue);
        expect(preview.conflicts, 4);
        expect(preview.entries, data.length);
      }
      expect(Directory('${path('other')}.wallpapers').existsSync(), isFalse);
      await other.importBackupJson(document.json);
      final restored = other.customWallpaperPath;
      expect(restored, startsWith('${path('other')}.wallpapers/'));
      expect(File(restored).readAsBytesSync(), bytes);
      final cold = open('other')..restoreFromDisk();
      addTearDown(cold.dispose);
      expect(cold.customWallpaperPath, restored);
      expect(cold.wallpaperScope, 'chat');
      expect(cold.pageBackgroundIntensity('terminal'), 0.3);
      expect(cold.wallpaperBlurRadius, 4);
      if (scope == OxBackupScope.settingsOnly) {
        final repeat = await other.backupService.preflightDocument(
          document.json,
        );
        expect(repeat.conflicts, 0);
        await File(restored).delete();
        final missing = await other.backupService.preflightDocument(
          document.json,
        );
        expect(missing.conflicts, 1);
      }
      await other.importBackupJson(document.json);
      expect(other.customWallpaperPath, restored);
      expect(File(restored).parent.listSync().whereType<File>(), hasLength(1));
    });
  }

  test('旧快照、失效源与越界文件名均保留目标设备当前壁纸', () async {
    final selected = await OxWallpaperPhoto.persist(
      path('other'),
      base64Decode(_image),
    );
    other.updateCustomWallpaperPath(selected);
    other.updateWallpaperPreset('纸张纹理');
    final foreign = File('${root.path}/old.png')
      ..writeAsBytesSync(base64Decode(_image));
    final managed = Directory('${path('source')}.wallpapers')
      ..createSync(recursive: true);
    final link = Link(
      '${managed.path}/${sha256.convert(foreign.readAsBytesSync())}.img',
    )..createSync(foreign.path);
    for (final entry in [
      foreign.path,
      link.path,
      '${managed.path}/other.img',
    ]) {
      source.updateCustomWallpaperPath(entry);
      final document = await source.backupService.exportDocument(
        OxBackupScope.settingsOnly,
      );
      expect(document.missingWallpaper, isTrue);
      expect(document.json, isNot(contains(entry)));
      expect(document.json, isNot(contains(_image)));
      await other.importBackupJson(document.json);
      expect(other.customWallpaperPath, selected);
    }
    final legacy = jsonEncode({
      'format': 'orionekox.backup',
      'scope': 'all',
      'data': {'customWallpaperPath': foreign.path, 'wallpaperPreset': '相册自选'},
    });
    expect(other.backupService.preflight(legacy).missingWallpaper, isTrue);
    await other.importBackupJson(legacy);
    expect(other.customWallpaperPath, selected);
    expect(other.wallpaperPreset, '纸张纹理');
  });

  test('损坏图片与摘要不一致在确认前被拒绝且不写文件', () async {
    final bytes = Uint8List.fromList([137, 80, 78, 71, 13, 10, 26, 10, 1, 2]);
    for (final hash in [sha256.convert(bytes).toString(), '0' * 64]) {
      final document = jsonEncode({
        'format': 'orionekox.backup',
        'scope': 'settingsOnly',
        'data': {
          'wallpaperImage': {'sha256': hash, 'data': base64Encode(bytes)},
        },
      });
      final result = await other.backupService.preflightDocument(document);
      expect(result.ok, isFalse);
      await expectLater(
        other.importBackupJson(document),
        throwsFormatException,
      );
      expect(other.customWallpaperPath, isEmpty);
      expect(Directory('${path('other')}.wallpapers').existsSync(), isFalse);
    }
  });

  test('指定 Agent 快照仅包含该 Agent 的资料；明确清除壁纸可随设置迁移', () async {
    final bytes = base64Decode(_image);
    other.updateCustomWallpaperPath(
      await OxWallpaperPhoto.persist(path('other'), bytes),
    );
    source.updateCustomWallpaperPath(
      await OxWallpaperPhoto.persist(path('source'), bytes),
    );
    final agent = await source.backupService.exportDocument(
      OxBackupScope.selectedAgent,
      agentId: 'ox',
    );
    expect(
      (jsonDecode(agent.json)['data'] as Map).containsKey('wallpaperImage'),
      isFalse,
    );
    await other.importBackupJson(agent.json);
    expect(other.customWallpaperPath, isNotEmpty);
    source.updateCustomWallpaperPath('');
    final clear = await source.backupService.exportDocument(
      OxBackupScope.settingsOnly,
    );
    await other.importBackupJson(clear.json);
    expect(other.customWallpaperPath, isEmpty);
  });
}
