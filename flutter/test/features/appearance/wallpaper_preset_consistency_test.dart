import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/app/ox_router.dart';
import 'package:orionekox/app/ox_shell.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/widgets/ox_image_tint.dart';
import 'package:orionekox/features/appearance/appearance_center_page.dart';
import 'package:orionekox/features/appearance/wallpaper_page.dart';
import 'package:orionekox/features/appearance/widgets/wallpaper_panel.dart';
import 'package:orionekox/features/appearance/widgets/wallpaper_preview.dart';

const _blue = '蓝色棱纹';
const _gray = '浅灰纹理';
const _solid = '纯色无图';
const _labels = {'纸张纹理', '深色渐变', _gray, _blue, _solid};
final _wallpaperPage = find.byType(WallpaperPage);
final _center = find.byType(AppearanceCenterPage);
final _panel = find.byType(WallpaperPanel);

class _Profile {
  _Profile()
    : root = Directory.systemTemp.createTempSync('ox-wallpaper-presets-') {
    addTearDown(() => root.deleteSync(recursive: true));
  }

  final Directory root;

  OxPersistenceService get disk =>
      OxPersistenceService(filePath: '${root.path}/state.json');

  OxAppProviders restore() {
    final app = OxAppProviders(persistence: disk)..restoreFromDisk();
    addTearDown(app.dispose);
    return app;
  }
}

void _viewport(WidgetTester tester) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(760, 930);
  addTearDown(tester.view.reset);
}

Future<OxRouter> _openWallpaper(WidgetTester tester, OxAppProviders app) async {
  final router = OxRouter()
    ..switchTab(OxMainTab.settings)
    ..pushSubRoute(OxSubRouteId.appearanceWallpaper);
  addTearDown(router.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: OxShell(router: router, providers: app),
    ),
  );
  await tester.pumpAndSettle();
  return router;
}

Future<void> _openRoute(
  WidgetTester tester,
  OxRouter router,
  OxSubRouteId route,
) async {
  router.pop();
  await tester.pumpAndSettle();
  router.pushSubRoute(route);
  await tester.pumpAndSettle();
}

Finder _presetCard(Finder scope, String label) => find.descendant(
  of: scope,
  matching: find.byWidgetPredicate(
    (widget) => widget is Semantics && widget.properties.label == label,
  ),
);

Future<void> _reveal(
  WidgetTester tester,
  Finder page,
  Finder target, {
  double step = 320,
}) async {
  final scroll = find.descendant(of: page, matching: find.byType(Scrollable));
  await tester.scrollUntilVisible(target, step, scrollable: scroll.first);
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  final visible = finder.hitTestable();
  expect(visible, findsOneWidget);
  await tester.tap(visible);
  await tester.pumpAndSettle();
}

void _expectSelection(WidgetTester tester, Finder scope, String? label) {
  final cards = tester.widgetList<Semantics>(
    find.descendant(
      of: scope,
      matching: find.byWidgetPredicate(
        (widget) =>
            widget is Semantics && _labels.contains(widget.properties.label),
      ),
    ),
  );
  expect(cards.map((card) => card.properties.label), unorderedEquals(_labels));
  expect(cards.map((card) => card.properties.button), everyElement(isTrue));
  expect(
    cards
        .where((card) => card.properties.selected == true)
        .map((card) => card.properties.label),
    [if (label != null) label],
  );
  if (label != null) {
    expect(
      find.descendant(
        of: _presetCard(scope, label),
        matching: find.byIcon(Icons.check_rounded),
      ),
      findsOneWidget,
    );
  }
}

Future<void> _unmount(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 4));
  await tester.pumpAndSettle();
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pumpAndSettle();
  expect(tester.takeException(), isNull);
}

Future<void> _waitForWallpaperTint(WidgetTester tester, File photo) async {
  final source = FileImage(photo);
  final tint = find.byWidgetPredicate(
    (widget) => widget is OxImageTint && widget.image == source,
  );
  final sampler = find.descendant(
    of: tint,
    matching: find.byType(FutureBuilder<Color?>),
  );
  final extraction = tester
      .widget<FutureBuilder<Color?>>(sampler.first)
      .future!;
  // 文件解码与取色在真实异步队列完成，再让测试时钟交付结果。
  Color? sampled;
  extraction.then((color) => sampled = color);
  for (var attempt = 0; attempt < 40 && sampled == null; attempt++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump();
  }
  expect(sampled, isNotNull);
}

void main() {
  testWidgets('两个壁纸入口回显同一预设，外观中心按方案保存并可冷开', (tester) async {
    _viewport(tester);
    final profile = _Profile();
    final app = profile.restore();
    final router = await _openWallpaper(tester, app);
    final blue = _presetCard(_wallpaperPage, _blue);
    await _reveal(tester, _wallpaperPage, blue);
    await _tap(tester, blue);
    _expectSelection(tester, _wallpaperPage, _blue);
    expect(profile.disk.loadSync()?['wallpaperPreset'], _blue);

    await _openRoute(tester, router, OxSubRouteId.appearanceCenter);
    final gray = _presetCard(_panel, _gray);
    await _reveal(tester, _center, gray);
    _expectSelection(tester, _panel, _blue);
    await _tap(tester, gray);
    await _reveal(tester, _center, gray);
    _expectSelection(tester, _panel, _gray);
    expect(app.wallpaperPreset, _blue);
    expect(profile.disk.loadSync()?['wallpaperPreset'], _blue);
    await _tap(tester, find.text('取消'));
    await _reveal(tester, _center, gray, step: -320);
    _expectSelection(tester, _panel, _blue);

    await _tap(tester, gray);
    await _tap(tester, find.text('保存方案'));
    expect(app.wallpaperPreset, _gray);
    expect(profile.disk.loadSync()?['wallpaperPreset'], _gray);
    await _openRoute(tester, router, OxSubRouteId.appearanceWallpaper);
    await _reveal(tester, _wallpaperPage, _presetCard(_wallpaperPage, _gray));
    _expectSelection(tester, _wallpaperPage, _gray);
    expect(find.text('当前使用内置预设：$_gray'), findsOneWidget);
    await _unmount(tester);

    final cold = profile.restore();
    final coldRouter = await _openWallpaper(tester, cold);
    await _reveal(tester, _wallpaperPage, _presetCard(_wallpaperPage, _gray));
    _expectSelection(tester, _wallpaperPage, _gray);
    await _openRoute(tester, coldRouter, OxSubRouteId.appearanceCenter);
    await _reveal(tester, _center, gray);
    _expectSelection(tester, _panel, _gray);
    await _unmount(tester);
  });

  testWidgets('旧预设在窄窗大字下可触达，深浅切换保留当前预设和中心草稿', (tester) async {
    _viewport(tester);
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    final profile = _Profile();
    const alias = '纯色无背景';
    profile.disk.saveSync({'wallpaperPreset': alias});
    final app = profile.restore();
    final router = await _openWallpaper(tester, app);
    tester.view.physicalSize = const Size(320, 930);
    tester.platformDispatcher.textScaleFactorTestValue = 1.8;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpAndSettle();
    final solid = _presetCard(_wallpaperPage, _solid);
    await _reveal(tester, _wallpaperPage, solid);
    _expectSelection(tester, _wallpaperPage, _solid);
    expect(solid.hitTestable(), findsOneWidget);
    expect(tester.getSize(solid).height, greaterThanOrEqualTo(44));
    expect(OxThemeScope.of(tester.element(solid)).brightness, Brightness.light);
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    await tester.pumpAndSettle();
    expect(OxThemeScope.of(tester.element(solid)).brightness, Brightness.dark);
    _expectSelection(tester, _wallpaperPage, _solid);
    expect(profile.disk.loadSync()?['wallpaperPreset'], alias);
    expect(tester.takeException(), isNull);

    tester.view.physicalSize = const Size(760, 930);
    tester.platformDispatcher.clearTextScaleFactorTestValue();
    await tester.pumpAndSettle();
    await _openRoute(tester, router, OxSubRouteId.appearanceCenter);
    final gray = _presetCard(_panel, _gray);
    await _reveal(tester, _center, gray);
    _expectSelection(tester, _panel, _solid);
    await _tap(tester, gray);
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
    await tester.pumpAndSettle();
    await _reveal(tester, _center, gray);
    expect(OxThemeScope.of(tester.element(gray)).brightness, Brightness.light);
    _expectSelection(tester, _panel, _gray);
    expect(profile.disk.loadSync()?['wallpaperPreset'], alias);
    await _tap(tester, find.text('取消'));
    await _reveal(tester, _center, gray, step: -320);
    _expectSelection(tester, _panel, _solid);
    await _unmount(tester);
  });

  testWidgets('当前自定义图片盖过预设，取消预设草稿后恢复图片并通过冷读', (tester) async {
    _viewport(tester);
    final profile = _Profile();
    final photo = File('test/fixtures/avatars/orientation-6.jpg')
        .copySync('${profile.root.path}/wallpaper.jpg');
    final bytes = photo.readAsBytesSync();
    profile.disk.saveSync({
      'wallpaperPreset': _blue,
      'customWallpaperPath': photo.path,
    });
    final app = profile.restore();
    final router = await _openWallpaper(tester, app);
    await _waitForWallpaperTint(tester, photo);
    final blue = _presetCard(_wallpaperPage, _blue);
    await _reveal(tester, _wallpaperPage, blue);
    _expectSelection(tester, _wallpaperPage, null);
    expect(find.text('自定义图片'), findsOneWidget);
    expect(
      tester.widget<WallpaperPreview>(find.byType(WallpaperPreview)).path,
      photo.path,
    );

    await _openRoute(tester, router, OxSubRouteId.appearanceCenter);
    final gray = _presetCard(_panel, _gray);
    await _reveal(tester, _center, gray);
    _expectSelection(tester, _panel, null);
    expect(
      tester.widget<WallpaperPanel>(_panel).config.customWallpaperPath,
      photo.path,
    );
    await _tap(tester, gray);
    await _reveal(tester, _center, gray);
    _expectSelection(tester, _panel, _gray);
    expect(
      tester.widget<WallpaperPanel>(_panel).config.customWallpaperPath,
      isNull,
    );
    expect(app.customWallpaperPath, photo.path);
    expect(profile.disk.loadSync()?['customWallpaperPath'], photo.path);
    await _tap(tester, find.text('取消'));
    await _reveal(tester, _center, gray, step: -320);
    _expectSelection(tester, _panel, null);
    expect(
      tester.widget<WallpaperPanel>(_panel).config.customWallpaperPath,
      photo.path,
    );
    await _unmount(tester);

    final cold = profile.restore();
    await _openWallpaper(tester, cold);
    await _waitForWallpaperTint(tester, photo);
    await _reveal(tester, _wallpaperPage, blue);
    _expectSelection(tester, _wallpaperPage, null);
    expect(cold.wallpaperPreset, _blue);
    expect(cold.customWallpaperPath, photo.path);
    expect(photo.readAsBytesSync(), bytes);
    await _unmount(tester);
  });
}
