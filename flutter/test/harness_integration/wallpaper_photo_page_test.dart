import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/ox_file_picker_service.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/appearance/wallpaper_page.dart';
import 'package:orionekox/features/appearance/widgets/wallpaper_preview.dart';

class _Picker extends OxFilePickerService {
  final requests = <Completer<OxFilePickResult>>[];

  @override
  Future<OxFilePickResult> pickImages({
    bool allowMultiple = false,
    bool avatar = false,
  }) {
    expect(allowMultiple, isFalse);
    final result = Completer<OxFilePickResult>();
    requests.add(result);
    return result.future;
  }
}

void main() {
  testWidgets('预览与窗口采用相同的居中裁切，旋转及窄卡片仍保持取景', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final bytes = File('test/fixtures/avatars/orientation-6.jpg')
        .readAsBytesSync();
    for (final (viewport, cardWidth) in [
      (const Size(1000, 800), 852.0),
      (const Size(360, 800), 310.0),
      (const Size(900, 400), 140.0),
    ]) {
      tester.view.physicalSize = viewport;
      await tester.pumpWidget(
        MaterialApp(
          home: Center(
            child: SizedBox(
              width: cardWidth,
              child: WallpaperPreview(bytes: bytes),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final finder = find.byType(Image);
      final size = tester.getSize(finder);
      final image = tester.widget<Image>(finder);
      expect(image.fit, BoxFit.cover);
      expect(image.alignment, Alignment.center);
      expect(size.width, lessThanOrEqualTo(cardWidth));
      expect(size.aspectRatio, closeTo(viewport.aspectRatio, 0.0001));
    }
  });

  testWidgets('取消壁纸草稿后忽略迟到的选图，重新选择后可独立应用', (tester) async {
    final root = Directory.systemTemp.createTempSync('ox-wallpaper-page-');
    final state = '${root.path}/state.json';
    final providers = OxAppProviders(
      persistence: OxPersistenceService(filePath: state),
    );
    final source = File('test/fixtures/avatars/orientation-6.jpg')
        .copySync('${root.path}/海边 | 秋.jpg');
    final bytes = source.readAsBytesSync();
    final picker = _Picker();
    final selection = OxFilePickResult(
      outcome: OxPickOutcome.selected,
      files: [
        OxPickedFile(
          path: source.path,
          name: '海边 | 秋.jpg',
          sizeBytes: bytes.length,
        ),
      ],
    );
    addTearDown(() {
      providers.dispose();
      root.deleteSync(recursive: true);
    });
    tester.view.physicalSize = const Size(360, 850);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: OxThemeHost(
          controller: providers.themeController,
          child: WallpaperPage(providers: providers, filePicker: picker),
        ),
      ),
    );
    await tester.pumpAndSettle();

    OxButton button(String label) =>
        tester.widget<OxButton>(find.widgetWithText(OxButton, label));
    Future<void> Function() action(String label) =>
        button(label).onPressed! as Future<void> Function();
    Future<void> choose() async {
      final start = action('选择壁纸图片');
      await tester.runAsync(() async {
        final selecting = start();
        picker.requests.last.complete(selection);
        await selecting;
      });
      await tester.pump();
    }

    await choose();
    expect(find.text('海边 | 秋.jpg'), findsOneWidget);
    final again = action('选择壁纸图片');
    late Future<void> delayed;
    await tester.runAsync(() async {
      delayed = again();
    });
    await tester.pump();
    expect(button('选择壁纸图片').onPressed, isNull);
    await tester.tap(find.text('取消'));
    await tester.pump();
    await tester.runAsync(() async {
      picker.requests.last.complete(selection);
      await delayed;
    });
    await tester.pump();
    expect(find.text('海边 | 秋.jpg'), findsNothing);
    expect(providers.customWallpaperPath, isEmpty);
    expect(Directory('$state.wallpapers').existsSync(), isFalse);
    expect(source.readAsBytesSync(), bytes);

    await choose();
    source.deleteSync();
    await tester.runAsync(action('应用'));
    await tester.pump();
    expect(
      Directory('$state.wallpapers').listSync().single.path,
      providers.customWallpaperPath,
    );
    expect(File(providers.customWallpaperPath).readAsBytesSync(), bytes);
    expect(find.text('清除自定义图'), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
    expect(tester.takeException(), isNull);
  });
}
