import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/ox_file_picker_service.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/widgets/ox_button.dart';
import 'package:orionekox/features/appearance/wallpaper_page.dart';

class _PhotoPicker extends OxFilePickerService {
  _PhotoPicker(this.file) : super(useDesktopPicker: false);
  final File file;

  @override
  Future<OxFilePickResult> pickWallpaperSource() async => OxFilePickResult(
    outcome: OxPickOutcome.selected,
    files: [
      OxPickedFile(
        path: file.path,
        name: '海岸.jpg',
        sizeBytes: file.lengthSync(),
      ),
    ],
  );
}

void main() {
  testWidgets('主状态写入失败时仍可预览原草稿，重试后冷开才使用新壁纸', (tester) async {
    final dir = Directory.systemTemp.createTempSync('ox-wallpaper-commit-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final path = '${dir.path}/state.json';
    final disk = OxPersistenceService(filePath: path);
    disk.saveSync({
      'wallpaperPreset': '素白',
      'customWallpaperPath': '',
      'localDocument': '沿海步道',
    });
    final originalDisk = File(path).readAsBytesSync();
    final root = OxAppProviders(persistence: disk)..restoreFromDisk();
    addTearDown(root.dispose);
    final picture = File('test/fixtures/avatars/orientation-6.jpg')
        .copySync('${dir.path}/sea.jpg');
    await tester.pumpWidget(
      MaterialApp(
        home: OxThemeHost(
          controller: root.themeController,
          child: Scaffold(
            body: WallpaperPage(
              providers: root,
              filePicker: _PhotoPicker(picture),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    Future<void> press(String label) async {
      final button = tester.widget<OxButton>(
        find.widgetWithText(OxButton, label),
      );
      await tester.runAsync(button.onPressed! as Future<void> Function());
      await tester.pumpAndSettle();
    }

    await press('选择壁纸图片');
    expect(find.text('海岸.jpg'), findsOneWidget);
    final lock = File('$path.lock');
    final oldLock = lock.renameSync('$path.lock.original');
    final deny = Directory(lock.path)..createSync();
    await press('应用');
    expect(root.customWallpaperPath, isEmpty);
    expect(find.text('已应用自定义壁纸'), findsNothing);
    expect(find.text('壁纸设置未保存，请重试。'), findsOneWidget);
    expect(find.text('海岸.jpg'), findsOneWidget);
    expect(File(path).readAsBytesSync(), originalDisk);
    final managed = Directory('$path.wallpapers');
    expect(managed.listSync().whereType<File>(), isEmpty);

    deny.deleteSync();
    oldLock.renameSync(lock.path);
    await press('应用');
    expect(find.text('已应用自定义壁纸'), findsOneWidget);
    expect(find.text('海岸.jpg'), findsNothing);
    final cold = OxPersistenceService(filePath: path).loadSync();
    expect(cold['localDocument'], '沿海步道');
    expect(cold['customWallpaperPath'], root.customWallpaperPath);
    expect(
      File(root.customWallpaperPath).readAsBytesSync(),
      picture.readAsBytesSync(),
    );
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox.shrink());
  });

  test('从自定义图片切换到预设时两项设置一起提交', () {
    final dir = Directory.systemTemp.createTempSync('ox-wallpaper-preset-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final path = '${dir.path}/state.json';
    final disk = OxPersistenceService(filePath: path);
    disk.saveSync({
      'wallpaperPreset': '素白',
      'customWallpaperPath': 'old.img',
      'unrelated': 'keep',
    });
    final root = OxAppProviders(persistence: disk)..restoreFromDisk();
    addTearDown(root.dispose);
    final lock = File('$path.lock');
    final oldLock = lock.renameSync('$path.lock.original');
    final deny = Directory(lock.path)..createSync();
    expect(root.selectBuiltInWallpaper('点阵'), isFalse);
    expect(root.customWallpaperPath, 'old.img');
    expect(root.wallpaperPreset, '素白');
    deny.deleteSync();
    oldLock.renameSync(lock.path);
    expect(root.selectBuiltInWallpaper('点阵'), isTrue);
    final cold = OxPersistenceService(filePath: path).loadSync();
    expect(cold['customWallpaperPath'], '');
    expect(cold['wallpaperPreset'], '点阵');
    expect(cold['unrelated'], 'keep');
  });
  test('保存壁纸时保留另一个窗口刚写入的草稿', () {
    final dir = Directory.systemTemp.createTempSync('ox-wallpaper-windows-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final path = '${dir.path}/state.json';
    final first = OxPersistenceService(filePath: path);
    first.saveSync({
      'chatDrafts': {'east': '第一段'},
      'customWallpaperPath': '',
    });
    final app = OxAppProviders(persistence: first)..restoreFromDisk();
    addTearDown(app.dispose);

    final second = OxPersistenceService(filePath: path);
    second.saveSync({
      ...second.loadSync(),
      'chatDrafts': {'east': '下一段', 'west': '沿河'},
    });
    expect(app.selectBuiltInWallpaper('点阵'), isTrue);

    final fresh = OxPersistenceService(filePath: path).loadSync();
    expect(fresh['chatDrafts'], {'east': '下一段', 'west': '沿河'});
    expect(fresh['wallpaperPreset'], '点阵');
    expect(fresh['customWallpaperPath'], '');
  });
}
