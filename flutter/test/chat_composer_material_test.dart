import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_contrast_audit.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_v4_effects.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';
import 'package:ox_glass/ox_glass.dart'
    show OxRefractiveBackdrop, oxGlassEnabled;

void main() {
  for (final theme in [OxThemes.paperInk, OxThemes.obsidianGlass]) {
    testWidgets('${theme.id} 输入胶囊和附件面板实时采样背景', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);
      final savedGlass = oxGlassEnabled;
      addTearDown(() => oxGlassEnabled = savedGlass);
      oxGlassEnabled = true;
      final providers = OxAppProviders();
      final runtime = OxChatRuntimeController(
        appProviders: providers,
        seedInitialDemo: false,
      );
      runtime.messages.add(OxChatMessage(id: 'one', isUser: true, text: '你好'));
      final shifted = ValueNotifier(false);
      final capture = GlobalKey();
      addTearDown(shifted.dispose);
      addTearDown(providers.dispose);
      addTearDown(runtime.dispose);

      Widget page({bool photo = false}) => MaterialApp(
        home: Scaffold(
          body: RepaintBoundary(
            key: capture,
            child: Stack(
              fit: StackFit.expand,
              children: [
                ValueListenableBuilder<bool>(
                  valueListenable: shifted,
                  builder: (_, reverse, _) => Row(
                    children: [
                      for (final white in [reverse, !reverse])
                        Expanded(
                          child: ColoredBox(
                            color: white ? Colors.white : Colors.black,
                            child: const SizedBox.expand(),
                          ),
                        ),
                    ],
                  ),
                ),
                OxThemeScope(
                  tokens: theme,
                  child: OxGlobalWallpaperScope(
                    active: true,
                    hasPhoto: photo,
                    child: ChatWorkbenchPage(
                      providers: providers,
                      runtime: runtime,
                      showTopBar: false,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );

      Future<
        ({
          int capsule,
          int capsuleGutter,
          int tray,
          int trayGutter,
          Color reading,
        })
      >
      sample() async {
        final field = tester.getRect(find.byType(TextField).last);
        final tray = tester.getRect(find.byType(OxAnchoredReveal));
        final boundary =
            capture.currentContext!.findRenderObject()!
                as RenderRepaintBoundary;
        final values = await tester.runAsync(() async {
          final frame = await boundary.toImage(pixelRatio: 1);
          try {
            final pixels = (await frame.toByteData(
              format: ui.ImageByteFormat.rawRgba,
            ))!;
            int red(Offset point) => pixels.getUint8(
              (point.dy.floor() * frame.width + point.dx.floor()) * 4,
            );
            final readingIndex = (180 * frame.width + 5) * 4;
            return (
              capsule: red(Offset(field.right - 12, field.center.dy)),
              capsuleGutter: red(Offset(5, field.center.dy)),
              tray: red(Offset(tray.right - 12, tray.bottom - 24)),
              trayGutter: red(Offset(5, tray.bottom - 24)),
              reading: Color.fromARGB(
                255,
                pixels.getUint8(readingIndex),
                pixels.getUint8(readingIndex + 1),
                pixels.getUint8(readingIndex + 2),
              ),
            );
          } finally {
            frame.dispose();
          }
        });
        return values!;
      }

      await tester.pumpWidget(page());
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel('添加附件'));
      await tester.pumpAndSettle();
      expect(find.byType(OxRefractiveBackdrop), findsNWidgets(2));
      final first = await sample();
      shifted.value = true;
      await tester.pumpAndSettle();
      final second = await sample();
      expect(
        (first.capsule - second.capsule).abs(),
        greaterThan(25),
        reason: '输入框内部应采样移动后的底图',
      );
      expect(
        (first.capsuleGutter - second.capsuleGutter).abs(),
        greaterThan(210),
        reason: '胶囊边缘外保留壁纸的明暗',
      );
      expect((first.tray - second.tray).abs(), greaterThan(25));
      expect((first.trayGutter - second.trayGutter).abs(), greaterThan(210));

      oxGlassEnabled = false;
      await tester.pumpWidget(page());
      await tester.pumpAndSettle();
      expect(find.byType(OxRefractiveBackdrop), findsNothing);
      final solid = await sample();
      shifted.value = false;
      await tester.pumpAndSettle();
      final moved = await sample();
      expect((solid.capsule - moved.capsule).abs(), lessThanOrEqualTo(1));
      expect((solid.tray - moved.tray).abs(), lessThanOrEqualTo(1));
      expect((solid.trayGutter - moved.trayGutter).abs(), greaterThan(210));

      oxGlassEnabled = true;
      providers.updateHighContrast(true);
      await tester.pumpWidget(page());
      await tester.pumpAndSettle();
      expect(find.byType(OxRefractiveBackdrop), findsNothing);
      final contrast = await sample();
      shifted.value = true;
      await tester.pumpAndSettle();
      final movedContrast = await sample();
      expect(
        (contrast.capsule - movedContrast.capsule).abs(),
        lessThanOrEqualTo(1),
      );
      expect((contrast.tray - movedContrast.tray).abs(), lessThanOrEqualTo(1));
      expect(
        (first.reading.r - second.reading.r).abs(),
        greaterThan(210 / 255),
      );

      await tester.pumpWidget(page(photo: true));
      await tester.pumpAndSettle();
      expect((await sample()).reading, theme.colors.readingSurface);

      providers.updateHighContrast(false);
      await tester.pumpAndSettle();
      final lightPhoto = await sample();
      shifted.value = false;
      await tester.pumpAndSettle();
      final darkPhoto = await sample();
      for (final frame in [lightPhoto, darkPhoto]) {
        expect(
          OxContrastAudit.contrastRatio(
            theme.colors.contentPrimary,
            frame.reading,
          ),
          greaterThanOrEqualTo(4.5),
        );
      }
      expect(
        (lightPhoto.reading.r - darkPhoto.reading.r).abs(),
        greaterThan(32 / 255),
      );
      expect(
        (lightPhoto.trayGutter - darkPhoto.trayGutter).abs(),
        greaterThan(210),
      );
    });
  }
}
