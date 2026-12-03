import 'dart:math' as math;

import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_contrast_audit.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/widgets/ox_avatar.dart';

void main() {
  testWidgets('日夜主题的浅色、中间色和半透明头像首字均可辨认', (tester) async {
    const specs = [
      '#EEAA60',
      '#00A0A0',
      '#777777',
      '#767676',
      '#EEEADB',
      '#34251C',
      '#66777777',
    ];
    var lowest = 21.0;
    for (final tokens in [OxThemes.paperInk, OxThemes.obsidianGlass]) {
      await tester.pumpWidget(
        MaterialApp(
          home: OxThemeScope(
            tokens: tokens,
            child: Row(
              children: [
                for (final spec in specs)
                  OxAvatar(
                    key: ValueKey(spec),
                    name: '竹',
                    avatarSpec: 'color:$spec',
                    size: 32,
                  ),
              ],
            ),
          ),
        ),
      );
      for (final spec in specs) {
        final badge = find.byKey(ValueKey(spec));
        final fill = tester
            .widgetList<Container>(
              find.descendant(of: badge, matching: find.byType(Container)),
            )
            .map((w) => w.decoration)
            .whereType<BoxDecoration>()
            .singleWhere((d) => d.color != null || d.gradient != null);
        final ink = tester
            .widget<Text>(find.descendant(of: badge, matching: find.text('竹')))
            .style!
            .color!;
        final background = fill.gradient?.colors ?? [fill.color!];
        for (final color in background) {
          final surface = Color.alphaBlend(color, tokens.colors.surface);
          lowest = math.min(
            lowest,
            OxContrastAudit.contrastRatio(ink, surface),
          );
        }
      }
    }
    debugPrint('14 组头像底色与首字最低对比度 ${lowest.toStringAsFixed(2)}');
    expect(lowest, greaterThanOrEqualTo(4.5));
  });

  testWidgets('贴近页面底色的头像保留轮廓，选中仍使用品牌描边', (tester) async {
    for (final tokens in [OxThemes.paperInk, OxThemes.obsidianGlass]) {
      final spec = tokens.brightness == Brightness.dark ? '#34251C' : '#F3EEE3';
      await tester.pumpWidget(
        MaterialApp(
          home: OxThemeScope(
            tokens: tokens,
            child: Row(
              children: [
                for (final active in [false, true])
                  OxAvatar(
                    key: ValueKey(active),
                    name: '白',
                    avatarSpec: 'color:$spec',
                    showActiveRing: active,
                  ),
              ],
            ),
          ),
        ),
      );
      for (final active in [false, true]) {
        final boxes = tester
            .widgetList<Container>(
              find.descendant(
                of: find.byKey(ValueKey(active)),
                matching: find.byType(Container),
              ),
            )
            .map((w) => w.decoration)
            .whereType<BoxDecoration>();
        final edge =
            (boxes.singleWhere((box) => box.border != null).border! as Border)
                .top;
        if (active) {
          expect(edge.color, tokens.colors.brandPrimary);
          expect(edge.width, 1.8);
        } else {
          final ratio = OxContrastAudit.contrastRatio(
            edge.color,
            tokens.colors.canvas,
          );
          debugPrint(
            '头像外缘 ${tokens.brightness.name} ${ratio.toStringAsFixed(2)}',
          );
          expect(ratio, greaterThanOrEqualTo(1.65));
          expect(edge.width, 0.9);
        }
      }
    }
  });

  testWidgets('小尺寸头像保留完整字形，姓名沿用系统字号', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2.4;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Row(
            children: [
              OxAvatar(
                key: ValueKey('emoji'),
                name: '月',
                avatarSpec: 'emoji:🌙',
                size: 24,
              ),
              OxAvatar(key: ValueKey('letters'), name: 'ßeta', size: 24),
              Text('月色'),
            ],
          ),
        ),
      ),
    );
    for (final (key, text) in [('emoji', '🌙'), ('letters', 'SS')]) {
      final badge = find.byKey(ValueKey(key));
      final glyph = find.descendant(of: badge, matching: find.byType(RichText));
      final para = tester.renderObject<RenderParagraph>(glyph);
      final boxes = para.getBoxesForSelection(
        TextSelection(baseOffset: 0, extentOffset: text.length),
      );
      expect(boxes, isNotEmpty);
      final clip = tester.getRect(badge).deflate(0.4);
      for (final box in boxes) {
        final bounds = box.toRect();
        expect(
          clip.contains(para.localToGlobal(bounds.topLeft)),
          isTrue,
          reason: text,
        );
        expect(
          clip.contains(para.localToGlobal(bounds.bottomRight)),
          isTrue,
          reason: text,
        );
      }
    }
    final label = tester.widget<RichText>(
      find.descendant(of: find.text('月色'), matching: find.byType(RichText)),
    );
    expect(label.textScaler.scale(10), closeTo(24, 0.01));
  });
}
