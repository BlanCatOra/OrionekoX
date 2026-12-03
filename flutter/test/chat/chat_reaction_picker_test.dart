import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/widgets/ox_chat_reaction_picker.dart';

void main() {
  test('表情回应仅接收单个表情，组合、肤色和旗帜保持完整', () {
    expect(oxChatReactionChoices, hasLength(96));
    for (final item in ['👍🏿', '🧑🏽‍💻', '🇨🇳', '9️⃣', '👨‍👩‍👧‍👦']) {
      expect(oxIsChatReaction(item), isTrue, reason: item);
    }
    for (final item in [
      '',
      '❤文字',
      '👀😀',
      '😺\n',
      'A',
      '9',
      '\u200d',
      '🏽',
      '😀\u200dA',
    ]) {
      expect(oxIsChatReaction(item), isFalse, reason: item);
    }
  });

  testWidgets('最近一次选用的额外表情只占用更多旁的位置', (tester) async {
    Future<void> render(String? selected, String? recent) => tester.pumpWidget(
      MaterialApp(home: OxThemeScope(
        tokens: OxThemes.paperInk,
        child: Scaffold(body: OxChatReactionPicker(selected: selected, recent: recent)),
      )),
    );
    await render(null, null);
    final down = tester.getCenter(find.text('👎'));
    final slot = tester.getCenter(find.text('🎉'));
    await render(null, '🧑🏽‍💻');
    expect((tester.getCenter(find.text('🧑🏽‍💻')) - slot).distance, lessThan(0.01));
    expect(tester.getCenter(find.text('👎')), down);
    await render('🐱', '🧑🏽‍💻');
    expect((tester.getCenter(find.text('🐱')) - slot).distance, lessThan(0.01));
    expect(find.text('撤回'), findsOneWidget);
    expect(tester.getCenter(find.text('👎')), down);
  });

  for (final variant in OxThemeVariant.values) {
    for (final dark in [false, true]) {
      testWidgets('回应网格、更多和单枚表情 · $variant · 深色 $dark', (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = Size(dark ? 320 : 390, 780);
        addTearDown(tester.view.reset);
        final tokens = OxThemes.of(variant, dark: dark);
        String? selected;
        await tester.pumpWidget(
          MaterialApp(
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(dark ? 1.8 : 1)),
              child: OxThemeScope(tokens: tokens, child: child!),
            ),
            home: Scaffold(
              body: Builder(
                builder: (context) => OxButton(
                  label: '打开',
                  onPressed: () async {
                    selected = await OxSheet.show<String>(
                      context,
                      title: '表情回应',
                      bodyHandlesScroll: true,
                      child: const OxChatReactionPicker(selected: '👍'),
                    );
                  },
                ),
              ),
            ),
          ),
        );
        Future<void> tap(String text) async {
          final item = find.text(text).last;
          await tester.ensureVisible(item);
          await tester.tap(item);
          await tester.pumpAndSettle();
        }

        await tap('打开');
        final cells = <double, int>{};
        for (final emoji in [...oxChatReactionGroups['常用']!.keys.where((e) => e != '👏'), '更多']) {
          final box = tester.getRect(
            find
                .ancestor(of: find.text(emoji), matching: find.byType(InkWell))
                .first,
          );
          expect(box.width, greaterThanOrEqualTo(48));
          expect(box.height, greaterThanOrEqualTo(48));
          cells[box.top] = (cells[box.top] ?? 0) + 1;
        }
        expect(cells.values.toSet(), hasLength(1));
        expect(find.bySemanticsLabel('点赞'), findsOneWidget);
        expect(find.text('撤回'), findsOneWidget);
        await tap('更多');
        final input = find.byType(TextField);
        await tester.enterText(input, '猫咪');
        await tester.pumpAndSettle();
        expect(find.text('🐱'), findsOneWidget);
        await tester.enterText(input, '😺😺');
        await tester.pumpAndSettle();
        expect(find.textContaining('没有匹配项'), findsOneWidget);
        await tester.enterText(input, '🧑🏽‍💻');
        await tester.pumpAndSettle();
        await tap('使用');
        expect(selected, '🧑🏽‍💻');
        expect(tester.takeException(), isNull);
      });
    }
  }
}
