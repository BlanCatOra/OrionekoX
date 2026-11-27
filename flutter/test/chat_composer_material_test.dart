import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';
import 'package:ox_glass/ox_glass.dart' show OxRefractiveBackdrop, oxGlassEnabled;

void main() {
  for (final theme in [OxThemes.paperInk, OxThemes.obsidianGlass]) {
    testWidgets('${theme.id} 输入胶囊随底图移动，外侧保留壁纸', (tester) async {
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

      Widget page() => MaterialApp(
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
                  child: ChatWorkbenchPage(
                    providers: providers,
                    runtime: runtime,
                    showTopBar: false,
                  ),
                ),
              ],
            ),
          ),
        ),
      );

      Future<({int inside, int outside})> sample() async {
        final field = tester.getRect(find.byType(TextField).last);
        final inside = Offset(field.right - 12, field.center.dy);
        final outside = Offset(5, field.center.dy);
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
            return (inside: red(inside), outside: red(outside));
          } finally {
            frame.dispose();
          }
        });
        return values!;
      }

      await tester.pumpWidget(page());
      await tester.pumpAndSettle();
      expect(find.byType(OxRefractiveBackdrop), findsOneWidget);
      final first = await sample();
      shifted.value = true;
      await tester.pumpAndSettle();
      final second = await sample();
      expect(
        (first.inside - second.inside).abs(),
        greaterThan(25),
        reason: '输入框内部应采样移动后的底图',
      );
      expect(
        (first.outside - second.outside).abs(),
        greaterThan(210),
        reason: '胶囊边缘外保留壁纸的明暗',
      );

      oxGlassEnabled = false;
      await tester.pumpWidget(page());
      await tester.pumpAndSettle();
      expect(find.byType(OxRefractiveBackdrop), findsNothing);
      final solid = await sample();
      shifted.value = false;
      await tester.pumpAndSettle();
      final moved = await sample();
      expect((solid.inside - moved.inside).abs(), lessThanOrEqualTo(1));
      expect((solid.outside - moved.outside).abs(), greaterThan(210));

      oxGlassEnabled = true;
      providers.updateHighContrast(true);
      await tester.pumpWidget(page());
      await tester.pumpAndSettle();
      expect(find.byType(OxRefractiveBackdrop), findsNothing);
      final contrast = await sample();
      shifted.value = true;
      await tester.pumpAndSettle();
      expect(
        (contrast.inside - (await sample()).inside).abs(),
        lessThanOrEqualTo(1),
      );
    });
  }
}
