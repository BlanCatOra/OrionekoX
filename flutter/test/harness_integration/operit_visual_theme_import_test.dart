import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_appearance_types.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/features/appearance/appearance_center_page.dart';
import 'package:orionekox/core/design_tokens/ox_skin_document.dart';
import 'package:orionekox/core/design_tokens/ox_skin_importer.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/services/settings/ox_theme_skin_service.dart';

Map<String, dynamic> _theme() => {
  'palette': {
    'light': {
      'primary': '#426B8980',
      'surface': '#F6F2E8FF',
      'surfaceContainer': '#EAE4D9FF',
      'onSurface': '#25282BFF',
      'outline': '#555E61FF',
      'error': '#A13336FF',
      'outlineVariant': '#707577FF',
    },
    'dark': {
      'primary': '#A8D9CECC',
      'surface': '#171E1CFF',
      'surfaceContainer': '#262C29FF',
      'onSurface': '#EBF2F0FF',
      'outline': '#94A3A1FF',
      'error': '#F3A09AFF',
    },
  },
  'background': {'asset': 'images/paper.png', 'alignment': 'center'},
  'surfaces': {'transparent': false},
  'chat': {
    'user': {'color': null},
  },
  'input': {'settingsAsset': null},
  'typography': {'global': 'system', 'user': null},
};

void main() {
  test('Operit2 浅色和深色调色板投影到对应的预览颜色', () async {
    final service = OxThemeSkinService();
    addTearDown(service.dispose);
    final raw = jsonEncode(_theme());
    final light = await service.importForPreview(raw);
    final dark = await service.importForPreview(
      raw,
      fallbackVariant: OxThemeVariant.obsidianGlass,
    );

    for (final draft in [light, dark]) {
      expect(draft.importResult!.sourceFormat, 'operit2_visual_v1');
      expect(draft.importResult!.exactCount, 6);
      expect(draft.importResult!.hasEffectiveStyleChanges, isTrue);
    }
    expect(light.previewTokens.colors.accent.toARGB32(), 0x80426B89);
    expect(dark.previewTokens.colors.accent.toARGB32(), 0xCCA8D9CE);
    expect(light.config.canvasHex, 0xFFF6F2E8);
    expect(dark.config.canvasHex, 0xFF171E1C);
    expect(light.config.surfaceHex, 0xFFEAE4D9);
    expect(dark.config.surfaceHex, 0xFF262C29);
    expect(light.previewTokens.colors.inkPrimary.toARGB32(), 0xFF25282B);
    expect(dark.previewTokens.colors.inkPrimary.toARGB32(), 0xFFEBF2F0);
    expect(light.previewTokens.colors.border.toARGB32(), 0xFF555E61);
    expect(dark.previewTokens.colors.border.toARGB32(), 0xFF94A3A1);
    expect(light.previewTokens.colors.danger.toARGB32(), 0xFFA13336);
    expect(dark.previewTokens.colors.danger.toARGB32(), 0xFFF3A09A);
  });

  test('主题预览在确认后落盘，重载和导出保留另一模式及源字段', () async {
    final root = Directory.systemTemp.createTempSync('ox-visual-theme-');
    addTearDown(() => root.deleteSync(recursive: true));
    final service = OxThemeSkinService.withRoot(root);
    addTearDown(service.dispose);
    final raw = const JsonEncoder.withIndent('  ').convert(_theme());
    final draft = await service.importForPreview(raw);
    final reader = OxThemeSkinService.withRoot(root)..restore();
    addTearDown(reader.dispose);
    expect(reader.savedSnapshot, isNull);
    expect(draft.config.customWallpaperPath, isNull);
    final wallpaper = draft.importResult!.unavailableAssets.single;
    expect(wallpaper.kind, OxSkinAssetKind.wallpaper);
    expect(wallpaper.requested, 'images/paper.png');
    expect(
      service
          .saveCommitted(
            variant: draft.baseVariant,
            config: draft.config,
            document: draft.document,
          )
          .ok,
      isTrue,
    );

    reader.restore();
    expect(reader.savedSnapshot!.config.accentHex, 0x80426B89);
    final exported = await reader.exportSkinJson();
    final restored = await reader.importForPreview(exported);
    expect(restored.previewTokens.colors.accent.toARGB32(), 0x80426B89);
    expect(restored.document.extensions['operit2VisualJson'], raw);
  });

  testWidgets('外观中心按当前深色草稿导入，保存后保留已有字号和扩展字段', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(420, 1100);
    addTearDown(tester.view.reset);
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    const variant = OxThemeVariant.paperInk;
    final controller = OxThemeController(variant);
    addTearDown(controller.dispose);
    final service = OxThemeSkinService()..restore(controller: controller);
    addTearDown(service.dispose);
    final original = OxAppearanceConfig.forVariant(variant)
        .copyWith(canvasHex: 0xFF101818, fontScale: 1.23, motionScale: 0.73);
    expect(
      service
          .saveCommitted(
            variant: variant,
            config: original,
            document: OxSkinDocument(
              extensions: {'customAccentLabel': 'copper'},
            ),
            controller: controller,
          )
          .ok,
      isTrue,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: OxThemeHost(
          controller: controller,
          child: AppearanceCenterPage(
            themeController: controller,
            skinService: service,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    OxThemeTokens preview() =>
        OxThemeScope.of(tester.element(find.text('导入主题')));
    expect(preview().brightness, Brightness.dark);
    await tester.tap(find.text('导入主题'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, jsonEncode(_theme()));
    await tester.tap(find.text('解析并应用'));
    await tester.pumpAndSettle();
    expect(preview().colors.accent.toARGB32(), 0xCCA8D9CE);
    expect(service.savedSnapshot!.config.accentHex, original.accentHex);
    await tester.tap(find.text('保存方案'));
    await tester.pumpAndSettle();
    final saved = service.savedSnapshot!;
    expect(saved.config.fontScale, original.fontScale);
    expect(saved.config.motionScale, original.motionScale);
    expect(saved.document.extensions['customAccentLabel'], 'copper');
    expect(
      saved.document.extensions['operit2VisualJson'],
      jsonEncode(_theme()),
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });

  test('已有皮肤指定明暗时按文档模式导入', () async {
    final service = OxThemeSkinService();
    addTearDown(service.dispose);
    final draft = await service.importForPreview(
      jsonEncode(_theme()),
      baseDocument: OxSkinDocument(meta: {'mode': 'dark'}),
    );
    expect(draft.config.accentHex, 0xCCA8D9CE);
  });

  test('未识别的角色和无效颜色保留原值及字段路径', () {
    final theme = _theme();
    theme['palette']['light']['error'] = 'red';
    final result = OxSkinImporter.importJson(jsonEncode(theme));
    final unmapped = result.mappings
        .where((entry) => entry.kind == OxSkinMappingKind.unmapped)
        .map((entry) => entry.source);
    expect(
      unmapped,
      containsAll([
        'palette.light.error',
        'palette.light.outlineVariant',
        'palette.dark',
        'background',
      ]),
    );
    expect(result.exactCount, 5);
    expect(result.patch.tokens['color'], isNot(contains('error')));
    expect(jsonDecode(result.patch.extensions['operit2VisualJson']), theme);
  });

  test('普通主题中的八位 ARGB 和 CSS rgba 延续既有颜色解释', () async {
    final service = OxThemeSkinService();
    addTearDown(service.dispose);
    final draft = await service.importForPreview(
      jsonEncode({
        'accent': '#12345678',
        'text_color': 'rgba(18, 26, 34, 0.5)',
        'palette': _theme()['palette'],
      }),
    );
    expect(draft.importResult!.sourceFormat, 'competitor');
    expect(draft.config.accentHex, 0x12345678);
    expect(draft.config.inkHex, 0x80121A22);
  });
}
