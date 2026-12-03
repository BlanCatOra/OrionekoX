import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/widgets/ox_card.dart';
import 'package:orionekox/features/chat/variants/liquid_glass/widgets/chat_composer.dart';
import 'package:orionekox/features/settings/variants/liquid_glass/widgets/settings_group.dart';
import 'package:orionekox/features/settings/variants/liquid_glass/widgets/settings_row.dart';
import 'package:ox_glass/ox_glass.dart';

Future<ByteData> _frame(
  WidgetTester tester,
  OxThemeTokens theme,
  double width,
  double scale, {
  Color? accent,
  VoidCallback? onTap,
}) async {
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
                child: OxCard(
                  leftAccentColor: accent,
                  onTap: onTap,
                  child: const SizedBox.shrink(),
                ),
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
      testWidgets('${theme.id} ${theme.brightness} 卡片顶边连续且与侧边同色', (t) async {
        for (final (width, scale) in [(176.0, 3.5), (720.0, 1.25)]) {
          final pixels = await _frame(t, theme, width, scale);
          final stride = (width * scale).round();
          for (int channel = 0; channel < 3; channel++) {
            int value(double x, double y) => pixels.getUint8(
              ((y * scale).floor() * stride + (x * scale).floor()) * 4 +
                  channel,
            );
            expect(value(width / 2, 0.4), closeTo(value(0.4, 36), 2));
            expect(value(width / 2, 1.6), closeTo(value(1.6, 36), 2));
          }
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

  testWidgets('半透明卡片保留圆角描边、均匀底色、左侧标记与点击', (t) async {
    const width = 320.0;
    const scale = 4.0;
    const stroke = 2.5;
    const border = Color(0xff397ab3);
    final base = OxThemes.orreryAstralDark;
    final theme = base.copyWith(
      cardShadows: const [],
      components: base.components.copyWith(borderThin: stroke),
      colors: base.colors.copyWith(
        surface: const Color(0x80232323),
        border: border,
        glassHighlight: Colors.white,
      ),
    );
    int taps = 0;
    final pixels = await _frame(
      t,
      theme,
      width,
      scale,
      accent: Colors.red,
      onTap: () => taps++,
    );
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
    final fill = pixel(width / 2, 36);
    for (final y in [stroke + 0.5, 6.0, 15.0, 62.0]) {
      expect(pixel(width / 2, y), fill);
    }
    expect(pixel(3, 36) >> 24, greaterThan(120));
    await t.tap(find.byType(OxCard));
    await t.pumpAndSettle();
    expect(taps, 1);
  });

  testWidgets('玻璃设置分组使用平整底色，悬浮输入框保留柔光', (t) async {
    final input = TextEditingController();
    final focus = FocusNode();
    addTearDown(input.dispose);
    addTearDown(focus.dispose);
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              const GlassSettingsGroup(
                title: '偏好',
                items: [
                  GlassSettingItem(
                    id: 'example',
                    title: '示例',
                    kind: GlassRowKind.readOnly,
                  ),
                ],
              ),
              GlassChatComposer(
                controller: input,
                focusNode: focus,
                isStreaming: false,
                onAttach: () {},
                onSend: () {},
                onStop: () {},
              ),
            ],
          ),
        ),
      ),
    );
    double highlight(Type owner) => t
        .widget<OxGlassSurface>(
          find.descendant(
            of: find.byType(owner),
            matching: find.byType(OxGlassSurface),
          ),
        )
        .innerHighlightColor
        .a;
    expect(highlight(GlassSettingsGroup), 0);
    expect(highlight(GlassChatComposer), greaterThan(0));
  });
}
