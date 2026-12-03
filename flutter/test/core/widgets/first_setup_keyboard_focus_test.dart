import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_contrast_audit.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/widgets/ox_button.dart';
import 'package:orionekox/features/onboarding/first_setup_page.dart';

void main() {
  for (final (name, tokens) in [
    ('亮色', OxThemes.paperInk),
    ('暗色', OxThemes.paperInkDark),
  ]) {
    testWidgets('首启$name主操作的键盘焦点有连续可见的轮廓', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(840, 640);
      addTearDown(tester.view.reset);
      final providers = OxAppProviders();
      addTearDown(providers.dispose);
      final capture = GlobalKey();
      await tester.pumpWidget(
        MaterialApp(
          home: OxThemeScope(
            tokens: tokens,
            child: RepaintBoundary(
              key: capture,
              child: FirstSetupPage(providers: providers),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final button = find.byWidgetPredicate(
        (w) => w is OxButton && w.label == '现在配置',
      );
      final box = tester.getRect(button);
      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(capture),
      );
      final origin = boundary.localToGlobal(Offset.zero);
      final rect = box.shift(-origin);
      Future<Uint8List> pixels() async {
        final image = await boundary.toImage();
        try {
          final data = (await image.toByteData(
            format: ui.ImageByteFormat.rawRgba,
          ))!;
          return data.buffer.asUint8List(
            data.offsetInBytes,
            data.lengthInBytes,
          );
        } finally {
          image.dispose();
        }
      }

      final before = (await tester.runAsync(pixels))!;
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      expect(tester.getRect(button), box);
      final after = (await tester.runAsync(pixels))!;
      final stride = boundary.size.width.round();
      var visible = 0;
      for (int y = rect.top.floor(); y < rect.bottom.ceil(); y++) {
        for (int x = rect.left.floor(); x < rect.right.ceil(); x++) {
          final i = 4 * (y * stride + x);
          Color at(Uint8List data) =>
              Color.fromARGB(255, data[i], data[i + 1], data[i + 2]);
          if (before[i] == after[i] &&
              before[i + 1] == after[i + 1] &&
              before[i + 2] == after[i + 2])
            continue;
          if (OxContrastAudit.contrastRatio(at(after), at(before)) >= 3)
            visible++;
        }
      }
      expect(
        visible,
        greaterThanOrEqualTo((4 * (rect.width + rect.height)).ceil()),
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(button, findsNothing);
    }, variant: TargetPlatformVariant.only(TargetPlatform.linux));
  }
}
