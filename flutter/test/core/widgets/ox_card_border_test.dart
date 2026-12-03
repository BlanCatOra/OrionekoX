import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/widgets/ox_card.dart';

Future<ByteData> _frame(
  WidgetTester tester,
  OxThemeTokens theme,
  double width,
  double scale,
) async {
  final key = GlobalKey();
  await tester.pumpWidget(
    Directionality(
      textDirection: TextDirection.ltr,
      child: OxThemeScope(
        tokens: theme,
        child: Align(
          child: RepaintBoundary(
            key: key,
            child: ColoredBox(
              color: theme.colors.canvas,
              child: SizedBox(
                width: width,
                height: 72,
                child: const OxCard(child: SizedBox.shrink()),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  final boundary =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  return (await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: scale);
    try {
      return (await image.toByteData())!;
    } finally {
      image.dispose();
    }
  }))!;
}

void main() {
  for (final variant in OxThemeVariant.values) {
    for (final dark in [false, true]) {
      final theme = OxThemes.of(variant, dark: dark);
      testWidgets('${theme.id} ${theme.brightness} 卡片顶边与内缘连续', (t) async {
        for (final (width, scale) in [(176.0, 3.5), (720.0, 1.25)]) {
          final pixels = await _frame(t, theme, width, scale);
          final stride = (width * scale).round();
          final start = (theme.radius.lg * scale).ceil() + 2;
          for (int y = 0; y < 3 * scale; y++) {
            for (int channel = 0; channel < 3; channel++) {
              int min = 255, max = 0;
              for (int x = start; x < stride - start; x++) {
                final value = pixels.getUint8((stride * y + x) * 4 + channel);
                min = math.min(min, value);
                max = math.max(max, value);
              }
              expect(
                max - min,
                lessThanOrEqualTo(2),
                reason: 'width=$width scale=$scale row=$y',
              );
            }
          }
        }
      });
    }
  }

  testWidgets('自定义描边颜色沿两端圆角保持连续，高光只出现在内侧', (t) async {
    const width = 320.0;
    const scale = 4.0;
    const stroke = 2.5;
    const border = Color(0xff397ab3);
    final base = OxThemes.orreryAstralDark;
    final theme = base.copyWith(
      components: base.components.copyWith(borderThin: stroke),
      colors: base.colors.copyWith(
        border: border,
        glassHighlight: Colors.white,
      ),
    );
    final pixels = await _frame(t, theme, width, scale);
    int pixel(double x, double y) => pixels.getUint32(
      ((y * scale).floor() * (width * scale).round() + (x * scale).floor()) * 4,
    );
    const expected = 0x397ab3ff;
    final radius = theme.radius.lg;
    for (int i = 0; i <= 90; i++) {
      final a = i * math.pi / 180;
      final x = radius - (radius - stroke / 2) * math.cos(a);
      final y = radius - (radius - stroke / 2) * math.sin(a);
      expect(pixel(x, y), expected);
      expect(pixel(width - x, y), expected);
    }
    expect(pixel(width / 2, 0.5), expected);
    expect(pixel(width / 2, stroke - 0.5), expected);
    expect(
      pixel(width / 2, stroke + 0.5) >> 24,
      greaterThan((pixel(width / 2, 6) >> 24) + 20),
    );
  });
}
