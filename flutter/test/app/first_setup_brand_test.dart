import 'dart:async';
import 'dart:io';
import 'dart:ui' show BoxHeightStyle;

import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/widgets/ox_brand_icon.dart';
import 'package:orionekox/core/widgets/ox_button.dart';
import 'package:orionekox/features/onboarding/first_setup_page.dart';

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    final changed = Completer<void>();
    void fontChanged() {
      if (!changed.isCompleted) changed.complete();
    }

    binding.systemFonts.addListener(fontChanged);
    try {
      final loader = FontLoader(paperFontFamily)
        ..addFont(rootBundle.load('assets/fonts/NotoSerifSC-Variable.ttf'));
      await loader.load();
      await changed.future.timeout(const Duration(seconds: 10));
    } finally {
      binding.systemFonts.removeListener(fontChanged);
    }
  });

  test('欢迎页保留自定义配色、暗色与更粗的焦点轮廓', () {
    final base = OxThemes.paperInk;
    final skin = base.copyWith(
      colors: base.colors.copyWith(canvas: base.colors.surfaceMuted, accent: base.colors.info),
      components: base.components.copyWith(borderFocus: 5),
    );
    for (final (theme, usePaperCover) in [
      (skin, false),
      (OxThemes.paperInkDark, true),
      (OxThemes.obsidianGlass, true),
    ]) {
      final cover = OxThemes.forFirstSetup(theme, usePaperCover: usePaperCover);
      expect(cover.colors, same(theme.colors));
      expect(cover.components.borderFocus, greaterThanOrEqualTo(theme.components.borderFocus));
    }
    expect(OxThemes.forFirstSetup(skin, usePaperCover: false).components.borderFocus, 5);
  });

  for (final dark in [false, true]) {
    final theme = dark ? '夜间' : '日间';
    testWidgets('欢迎页在窄窗大字下完整显示品牌并保留键盘操作 · $theme', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 480);
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final directory = Directory.systemTemp.createTempSync('ox-welcome-');
      addTearDown(() => directory.deleteSync(recursive: true));
      final providers = OxAppProviders(
        persistence: OxPersistenceService(
          filePath: '${directory.path}/state.json',
        ),
      );
      addTearDown(providers.dispose);
      final tokens = dark ? OxThemes.paperInkDark : OxThemes.paperInk;
      await tester.pumpWidget(
        MaterialApp(
          theme: OxThemes.toMaterialTheme(tokens),
          home: OxThemeScope(
            tokens: tokens,
            child: FirstSetupPage(providers: providers),
          ),
        ),
      );
      await tester.pumpAndSettle();

      const name = 'OrionekoX';
      final wordmark = find.text(name);
      final regularSize = tester.getSize(wordmark);
      tester.platformDispatcher.textScaleFactorTestValue = 1.8;
      await tester.pumpAndSettle();

      final text = tester.widget<Text>(wordmark);
      expect(text.style!.fontFamily, tokens.typography.resolvedPageTitle.fontFamily);
      expect(text.style!.fontWeight, tokens.typography.resolvedPageTitle.fontWeight);
      final paragraph = tester.renderObject<RenderParagraph>(wordmark);
      final boxes = paragraph.getBoxesForSelection(
        TextSelection(baseOffset: 0, extentOffset: name.length),
        boxHeightStyle: BoxHeightStyle.max,
      );
      expect(boxes.map((box) => box.top).toSet(), hasLength(1));
      expect(
        paragraph.getBoxesForSelection(
          TextSelection(baseOffset: name.length - 1, extentOffset: name.length),
        ),
        isNotEmpty,
      );
      expect(paragraph.didExceedMaxLines, isFalse);
      expect(tester.getSemantics(wordmark).label, name);
      final narrow = tester.getRect(wordmark);
      final padding = tokens.spacing.pageHorizontal;
      expect(narrow.left, greaterThanOrEqualTo(padding - 0.5));
      expect(narrow.right, lessThanOrEqualTo(320 - padding + 0.5));
      expect(narrow.height, greaterThan(regularSize.height * 1.5));
      Rect bounds(String label) => tester.getRect(find.widgetWithText(OxButton, label));
      final icon = tester.getRect(find.byType(OxBrandIcon));
      final primary = bounds('现在配置');
      expect(icon.width, 32);
      expect(icon.height, icon.width);
      expect(icon.left, closeTo(primary.left, 0.5));
      expect(narrow.left, greaterThan(icon.right));
      expect(narrow.center.dy, closeTo(icon.center.dy, 0.5));
      expect(narrow.bottom, lessThan(primary.top));
      expect(bounds('从备份恢复').left, closeTo(primary.left, 0.5));
      expect(bounds('稍后').right, closeTo(primary.right, 0.5));
      expect(bounds('从备份恢复').center.dy, closeTo(bounds('稍后').center.dy, 0.5));
      expect(find.text('连接模型，开始对话'), findsNothing);

      for (final label in ['现在配置', '从备份恢复', '稍后']) {
        final action = find.text(label);
        expect(action.hitTestable(), findsOneWidget);
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pumpAndSettle();
        expect(
          Focus.of(
            tester.element(action),
            createDependency: false,
          ).hasPrimaryFocus,
          isTrue,
        );
      }
      expect(providers.firstSetupProgress, isNull);

      tester.view.physicalSize = const Size(1024, 720);
      await tester.pumpAndSettle();
      final wide = tester.getRect(wordmark);
      expect(wide.height, closeTo(narrow.height, 0.5));
      expect(bounds('现在配置').width, 344);
      expect(bounds('现在配置').center.dx, closeTo(512, 0.5));
      expect(wide.left, greaterThan(bounds('现在配置').left));

      tester.view.physicalSize = const Size(248, 320);
      await tester.pumpAndSettle();
      expect(bounds('从备份恢复').bottom, lessThanOrEqualTo(bounds('稍后').top));
      for (final label in [name, '现在配置', '从备份恢复', '稍后']) {
        final item = find.text(label);
        expect(item.hitTestable(), findsOneWidget);
        expect(tester.renderObject<RenderParagraph>(item).didExceedMaxLines, isFalse);
      }
      expect(tester.takeException(), isNull);
    }, variant: TargetPlatformVariant.only(TargetPlatform.linux));
  }
}
