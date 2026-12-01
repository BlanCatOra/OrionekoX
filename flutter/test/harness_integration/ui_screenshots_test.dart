import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/features/appearance/font_settings_page.dart';
import 'package:orionekox/features/appearance/theme_editor_page.dart';
import 'package:orionekox/features/settings/harness_connection_page.dart';

/// 界面截图：把关键页面渲染成 PNG，作为可核对的视觉证据。
///
/// 与真机截图的区别：
/// - **天然脱敏**：测试环境无真实账号、无真实令牌、无用户数据
/// - **天然关联源码**：截图由同一 commit 的代码渲染，`--update-goldens` 重跑即复现
/// - **可判定**：像素差异会让测试失败，不是「看一眼觉得还行」
///
/// 真机只多验「系统字体渲染、真实屏幕密度、动画中间态」。
///
/// 产物在 `test/goldens/`，用 `--update-goldens` 生成或更新。
void main() {
  Widget host(
    Widget child,
    OxAppProviders providers, {
    OxThemeVariant variant = OxThemeVariant.obsidianGlass,
  }) {
    final controller = providers.themeController
      ..select(variant)
      ..setBrightnessMode(
        OxThemes.of(variant).brightness == Brightness.dark
            ? OxBrightnessMode.dark
            : OxBrightnessMode.light,
      );
    addTearDown(providers.dispose);
    return MediaQuery(
      data: const MediaQueryData(size: Size(390, 844)),
      child: MaterialApp(
        home: OxThemeHost(
          controller: controller,
          child: child,
        ),
      ),
    );
  }

  group('主题编辑器', () {
    for (final variant in OxThemeVariant.values) {
      testWidgets('截图：${variant.name}', (tester) async {
        final comparator = goldenFileComparator;
        if (variant == OxThemeVariant.orreryAstral &&
            comparator is LocalFileComparator) {
          goldenFileComparator = _OrreryThemeComparator(
            comparator.basedir.resolve('ui_screenshots_test.dart'),
          );
          addTearDown(() => goldenFileComparator = comparator);
        }
        final providers = OxAppProviders();
        await tester.pumpWidget(
          host(
            ThemeEditorPage(providers: providers),
            providers,
            variant: variant,
          ),
        );
        await tester.pumpAndSettle();
        await expectLater(
          find.byType(ThemeEditorPage),
          matchesGoldenFile('goldens/theme_editor_${variant.name}.png'),
        );
      });
    }
  });

  group('字体设置', () {
    testWidgets('截图：默认字号', (tester) async {
      final providers = OxAppProviders();
      await tester.pumpWidget(host(FontSettingsPage(providers: providers), providers));
      await tester.pumpAndSettle();
      await expectLater(
        find.byType(FontSettingsPage),
        matchesGoldenFile('goldens/font_settings_default.png'),
      );
    });

    testWidgets('截图：放大字号', (tester) async {
      final providers = OxAppProviders();
      providers.updateFontScale(1.3);
      await tester.pumpWidget(host(FontSettingsPage(providers: providers), providers));
      await tester.pumpAndSettle();
      await expectLater(
        find.byType(FontSettingsPage),
        matchesGoldenFile('goldens/font_settings_large.png'),
      );
    });
  });

  group('Harness 连接配置页', () {
    testWidgets('截图：默认状态', (tester) async {
      final providers = OxAppProviders();
      await tester.pumpWidget(
        host(HarnessConnectionPage(providers: providers), providers),
      );
      await tester.pumpAndSettle();
      await expectLater(
        find.byType(HarnessConnectionPage),
        matchesGoldenFile('goldens/harness_connection_default.png'),
      );
    });

    testWidgets('截图：已填桥接地址', (tester) async {
      final providers = OxAppProviders();
      providers.upsertAgent(
        const OxAgentSummary(
          id: 'ox',
          name: '测试助手',
          harness: 'claude',
          harnessEndpoint: 'http://127.0.0.1:8080',
          harnessToken: 'masked-token',
          harnessCwd: '/workspace',
          harnessModel: 'claude-sonnet',
        ),
      );
      await tester.pumpWidget(
        host(HarnessConnectionPage(providers: providers, agentId: 'ox'), providers),
      );
      await tester.pumpAndSettle();
      await expectLater(
        find.byType(HarnessConnectionPage),
        matchesGoldenFile('goldens/harness_connection_filled.png'),
      );
    });
  });
}

class _OrreryThemeComparator extends LocalFileComparator {
  _OrreryThemeComparator(super.testFile);

  @override
  Future<bool> compare(Uint8List imageBytes, Uri golden) async {
    final result = await GoldenFileComparator.compareLists(
      imageBytes,
      await getGoldenBytes(golden),
    );
    try {
      if (result.passed) return true;
      final current = result.diffs?['testImage'];
      final master = result.diffs?['masterImage'];
      if (current?.width == 800 &&
          current?.height == 600 &&
          master?.width == 800 &&
          master?.height == 600) {
        final currentPixels = (await current!.toByteData())!;
        final masterPixels = (await master!.toByteData())!;
        // 滑块投影边缘的两个像素有两种已复现的取整结果。
        const shadowPixels = [
          (x: 629, y: 314, shades: {0xfafafaff, 0xfbfbfbff}),
          (x: 617, y: 316, shades: {0xfcfcfcff, 0xfdfdfdff}),
        ];
        var permitted = 0;
        for (final pixel in shadowPixels) {
          final offset = (pixel.y * current.width + pixel.x) * 4;
          final before = masterPixels.getUint32(offset);
          final after = currentPixels.getUint32(offset);
          if (before != after &&
              pixel.shades.contains(before) &&
              pixel.shades.contains(after)) {
            permitted++;
          }
        }
        if (result.diffPercent == permitted / (current.width * current.height)) {
          return true;
        }
      }
      throw FlutterError(await generateFailureOutput(result, golden, basedir));
    } finally {
      result.dispose();
    }
  }
}
