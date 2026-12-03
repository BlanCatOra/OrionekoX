import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_appearance_types.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/ox_wallpaper_photo.dart';
import 'package:orionekox/core/services/settings/ox_theme_skin_service.dart';
import 'package:orionekox/core/widgets/ox_button.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/features/appearance/appearance_center_page.dart';
import 'package:orionekox/features/appearance/widgets/wallpaper_panel.dart';

const _base = OxThemeVariant.paperInk;
const _error = '无法清除本地外观方案。当前设置已保留。';
const _success = '已恢复默认外观';
final _wallpaper = find.byType(WallpaperPanel);

class _SkinStore extends OxFileSkinStore {
  _SkinStore(super.rootDir);

  bool rejectClear = true;
  int clearAttempts = 0;

  @override
  bool clearCurrent() {
    clearAttempts++;
    return !rejectClear && super.clearCurrent();
  }
}

Future<void> _tap(WidgetTester tester, Finder target) async {
  final hit = target.hitTestable();
  expect(hit, findsOneWidget);
  await tester.tap(hit);
  await tester.pumpAndSettle();
}

Finder _button(String label) =>
    find.widgetWithText(OxButton, label).hitTestable();

void main() {
  testWidgets('恢复继承失败保留已保存方案和壁纸草稿，同一面板可重试', (tester) async {
    tester.view.physicalSize = const Size(760, 930);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final folder = Directory.systemTemp.createTempSync('ox-appearance-reset-');
    addTearDown(() => folder.deleteSync(recursive: true));
    final disk = OxPersistenceService(filePath: '${folder.path}/state.json');
    final providers = OxAppProviders(persistence: disk)..restoreFromDisk();
    addTearDown(providers.dispose);
    final controller = providers.themeController;
    final store = _SkinStore(Directory('${folder.path}/oxskin'));
    final service = OxThemeSkinService(store: store, statePath: disk.filePath)
      ..restore(controller: controller);
    addTearDown(service.dispose);

    final custom = OxAppearanceConfig.forVariant(_base).copyWith(
      accentHex: 0xFF3D5A80,
      fontScale: 1.15,
      motionScale: 1.25,
      wallpaperPreset: '浅灰纹理',
    );
    final saved = service.saveCommitted(
      variant: _base,
      config: custom,
      controller: controller,
    );
    expect(saved.ok, isTrue);
    providers.applySkinWallpaper(custom);
    final skinFile = File('${store.rootDir.path}/oxui.json');
    final mainFile = File(disk.filePath);
    final originalSkin = skinFile.readAsStringSync();
    final originalState = mainFile.readAsStringSync();
    final published = <OxAppearanceConfig>[];
    final motions = <OxMotionConfig>[];

    await tester.pumpWidget(
      MaterialApp(
        home: OxThemeHost(
          controller: controller,
          child: AppearanceCenterPage(
            themeController: controller,
            providers: providers,
            skinService: service,
            onConfigCommitted: (config) {
              published.add(config);
              providers.applySkinWallpaper(config);
            },
            onMotionChanged: (motion) {
              motions.add(motion);
              expect(providers.updateMotion(motion), isTrue);
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 通过外观页接收已解码的合成选图，保留真实的壁纸草稿状态。
    final image = File('test/fixtures/avatars/orientation-6.jpg')
        .readAsBytesSync();
    final photo = (await tester.runAsync(
      () => OxWallpaperPhoto.fromTheme(image),
    ))!;
    if (_wallpaper.evaluate().isEmpty) {
      await tester.scrollUntilVisible(
        _wallpaper,
        260,
        scrollable: find.byType(Scrollable).first,
      );
    }
    tester.widget<WallpaperPanel>(_wallpaper).onPhoto!(photo);
    await tester.pumpAndSettle();
    expect(tester.widget<WallpaperPanel>(_wallpaper).photo, same(photo));
    expect(find.text('未保存草稿'), findsOneWidget);

    Future<ModalRoute<dynamic>> open() async {
      await _tap(tester, find.text('恢复继承'));
      final confirm = _button('恢复默认');
      expect(confirm, findsOneWidget);
      expect(find.text('恢复默认外观'), findsOneWidget);
      expect(find.textContaining('配色、字号、壁纸和动效'), findsOneWidget);
      expect(find.textContaining('当前草稿也会清除'), findsOneWidget);
      return ModalRoute.of(tester.element(confirm))!;
    }

    Future<void> fail(ModalRoute<dynamic> route, int attempts) async {
      await _tap(tester, _button('恢复默认'));
      expect(store.clearAttempts, attempts);
      final retry = _button('重试');
      expect(retry, findsOneWidget);
      expect(ModalRoute.of(tester.element(retry)), same(route));
      final error = find.text(_error);
      expect(error, findsOneWidget);
      expect(
        find.ancestor(
          of: error,
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is Semantics && widget.properties.liveRegion == true,
          ),
        ),
        findsOneWidget,
      );
      expect(find.text(_success), findsNothing);
      expect(service.savedSnapshot, same(saved.snapshot));
      expect(controller.committedConfig, same(saved.snapshot!.config));
      expect(controller.tokens.colors.accent, const Color(0xFF3D5A80));
      expect(providers.themeFontScale, 1.15);
      expect(providers.wallpaperPreset, custom.wallpaperPreset);
      expect(providers.motion.durationScale, 1.25);
      expect(skinFile.readAsStringSync(), originalSkin);
      expect(mainFile.readAsStringSync(), originalState);
      expect(published, isEmpty);
      expect(motions, isEmpty);
    }

    await fail(await open(), 1);
    await _tap(tester, _button('取消'));
    expect(find.text(_error), findsNothing);
    expect(find.text('恢复默认外观'), findsNothing);
    expect(tester.widget<WallpaperPanel>(_wallpaper).photo, same(photo));
    expect(find.text('未保存草稿'), findsOneWidget);
    expect(find.text('保存方案').hitTestable(), findsOneWidget);

    await fail(await open(), 2);
    store.rejectClear = false;
    await _tap(tester, _button('重试'));
    final defaults = OxAppearanceConfig.forVariant(_base);
    expect(store.clearAttempts, 3);
    expect(find.text(_error), findsNothing);
    expect(find.text('恢复默认外观'), findsNothing);
    expect(find.text(_success), findsOneWidget);
    expect(find.text('保存方案'), findsNothing);
    expect(tester.widget<WallpaperPanel>(_wallpaper).photo, isNull);
    expect(controller.hasCommittedSkin, isFalse);
    expect(service.savedSnapshot, isNull);
    expect(skinFile.existsSync(), isFalse);
    expect(published, [defaults]);
    expect(motions, [defaults.motionConfig()]);

    final cold = OxAppProviders(
      persistence: OxPersistenceService(filePath: disk.filePath),
    )..restoreFromDisk();
    addTearDown(cold.dispose);
    expect(cold.themeController.value, _base);
    expect(cold.themeController.hasCommittedSkin, isFalse);
    expect(cold.themeFontScale, defaults.fontScale);
    expect(cold.wallpaperPreset, defaults.wallpaperPreset);
    expect(cold.motion, defaults.motionConfig());
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
