import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/features/appearance/appearance_state.dart';
import 'package:orionekox/features/appearance/widgets/preset_manager_panel.dart';
import 'package:orionekox/features/appearance/widgets/typography_motion_panel.dart';
import 'package:orionekox/features/appearance/widgets/wallpaper_panel.dart';

void main() {
  group('v3.12.0 外观工作室：主题缩略色卡、一键排版预设与壁纸纹理色块回归', () {
    testWidgets('PresetManagerPanel 渲染四主题可视化缩略卡并可点击切换', (tester) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final ctrl = OxThemeController(OxThemeVariant.paperInk);
      addTearDown(ctrl.dispose);
      OxThemeVariant? picked;

      await tester.pumpWidget(
        OxMotionScope(
          config: const OxMotionConfig(reduceMotion: true),
          child: OxThemeScope(
            tokens: OxThemes.paperInk,
            child: MaterialApp(
              home: Scaffold(
                body: SingleChildScrollView(
                  padding: const EdgeInsets.all(14),
                  child: PresetManagerPanel(
                    themeController: ctrl,
                    customPresets: <OxAppearancePreset>[
                      OxAppearancePreset(
                        id: 'p1',
                        name: '暖纸书房',
                        isBuiltin: false,
                        config: const OxAppearanceConfig(
                          accentHex: 0xFF9E3B24,
                          customRadius: 16,
                        ),
                      ),
                    ],
                    currentConfig: const OxAppearanceConfig(),
                    onSelectVariant: (v) => picked = v,
                    onApplyCustomPreset: (_) {},
                    onSaveAsCustomPreset: (_) {},
                    onDeleteCustomPreset: (_) {},
                    onImportJson: (_) => null,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.bySemanticsLabel('预览主题 深色玻璃'), findsOneWidget);
      expect(find.text('删除'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('预览主题 深色玻璃'));
      await tester.pumpAndSettle();
      expect(picked, OxThemeVariant.obsidianGlass);
      expect(tester.takeException(), isNull);
    });

    testWidgets('TypographyMotionPanel 一键切换「舒朗阅读」并显示「恢复默认」', (
      tester,
    ) async {
      var cfg = const OxAppearanceConfig();
      await tester.pumpWidget(
        StatefulBuilder(
          builder: (ctx, setState) {
            return OxMotionScope(
              config: const OxMotionConfig(reduceMotion: true),
              child: OxThemeScope(
                tokens: OxThemes.obsidianGlass,
                child: MaterialApp(
                  home: Scaffold(
                    body: SingleChildScrollView(
                      padding: const EdgeInsets.all(14),
                      child: TypographyMotionPanel(
                        config: cfg,
                        onChanged: (next) => setState(() => cfg = next),
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('舒朗阅读'));
      await tester.pumpAndSettle();
      expect(cfg.fontScale, closeTo(1.15, 0.001));
      expect(cfg.lineHeight, closeTo(1.75, 0.001));
      expect(find.text('恢复默认'), findsOneWidget);

      await tester.tap(find.text('恢复默认'));
      await tester.pumpAndSettle();
      expect(cfg.fontScale, closeTo(1.0, 0.001));
      expect(tester.takeException(), isNull);
    });

    testWidgets('WallpaperPanel 渲染纹理色块并在 360dp × 1.35x 零溢出', (tester) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      var cfg = const OxAppearanceConfig();
      await tester.pumpWidget(
        OxMotionScope(
          config: const OxMotionConfig(reduceMotion: true),
          child: OxThemeScope(
            tokens: OxThemes.obsidianGlass,
            child: MaterialApp(
              home: MediaQuery(
                data: const MediaQueryData(
                  size: Size(360, 780),
                  textScaler: TextScaler.linear(1.35),
                ),
                child: Scaffold(
                  body: SingleChildScrollView(
                    padding: const EdgeInsets.all(14),
                    child: WallpaperPanel(
                      config: cfg,
                      onChanged: (next) => cfg = next,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('背景与壁纸'), findsOneWidget);
      expect(find.text('深色渐变'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
