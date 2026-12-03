import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/design_tokens/ox_skin_document.dart';
import 'package:orionekox/core/design_tokens/ox_skin_importer.dart';
import 'package:orionekox/core/design_tokens/ox_skin_projection.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/services/settings/ox_theme_skin_service.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/features/appearance/appearance_center_page.dart';
import 'package:orionekox/features/appearance/appearance_state.dart';

/// 生成最小合法 1x1 PNG 合成图像字节（中性合成测试资源）。
List<int> _syntheticPngBytes() {
  return base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
  );
}

/// 生成带合法 TrueType SFNT 魔数头的最小合成字体文件字节（仅用于可用性校验测试）。
List<int> _syntheticSfntHeaderBytes() {
  return <int>[
    0x00, 0x01, 0x00, 0x00, // TrueType sfnt version
    0x00, 0x01, // numTables
    0x00, 0x10, // searchRange
    0x00, 0x00, // entrySelector
    0x00, 0x00, // rangeShift
    0x68, 0x65, 0x61, 0x64, // 'head' tag placeholder
  ];
}

/// 在 CustomScrollView 惰性构建列表中定位并滚动到目标组件。
Future<void> _scrollTo(WidgetTester tester, Finder finder) async {
  final scrollableFinder = find.byType(Scrollable).first;
  if (finder.evaluate().isNotEmpty) {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    return;
  }
  final state = tester.state<ScrollableState>(scrollableFinder);
  if (state.position.pixels > 0) {
    state.position.jumpTo(0);
    await tester.pumpAndSettle();
    if (finder.evaluate().isNotEmpty) {
      await tester.ensureVisible(finder);
      await tester.pumpAndSettle();
      return;
    }
  }
  await tester.scrollUntilVisible(
    finder,
    240.0,
    scrollable: scrollableFinder,
    maxScrolls: 25,
  );
  await tester.pumpAndSettle();
}

void main() {
  test('纸墨明暗默认用衬线，已选字体随系统亮度切换', () {
    const variant = OxThemeVariant.paperInk;
    final controller = OxThemeController(variant);
    addTearDown(controller.dispose);
    final config = OxAppearanceConfig.forVariant(variant);
    expect(config.uiFontFamily, paperFontFamily);
    for (final brightness in Brightness.values) {
      final typography =
          controller.resolveTokens(platformBrightness: brightness).typography;
      expect(typography.topBarTitle.fontFamily, paperFontFamily);
      expect(typography.body.fontFamily, paperFontFamily);
      expect(typography.bodyReading?.fontFamily, paperFontFamily);
      expect(typography.label.fontFamily, paperFontFamily);
      expect(typography.mono.fontFamily, monoFontFamily);
    }

    controller.applyCommittedSkin(
      variant: variant,
      config: config.copyWith(uiFontFamily: 'System', fontWeightValue: 500),
    );
    for (final brightness in Brightness.values) {
      final tokens = controller.resolveTokens(platformBrightness: brightness);
      expect(tokens.brightness, brightness);
      expect(tokens.typography.body.fontFamily, uiFontFamily);
      expect(tokens.typography.body.fontWeight, FontWeight.w500);
      expect(tokens.typography.body.color, tokens.colors.inkPrimary);
    }
  });

  test('app startup restores committed skin tokens from disk', () {
    final dir = Directory.systemTemp.createTempSync('ox_skin_startup_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final path = '${dir.path}/state.json';
    final first = OxAppProviders(
      persistence: OxPersistenceService(filePath: path),
    )..restoreFromDisk();
    const variant = OxThemeVariant.paperInk;
    final config = OxAppearanceConfig.forVariant(variant);
    expect(
      first.themeSkinService
          .saveCommitted(
            variant: variant,
            config: config,
            controller: first.themeController,
          )
          .ok,
      isTrue,
    );
    first.dispose();
    final restarted = OxAppProviders(
      persistence: OxPersistenceService(filePath: path),
    )..restoreFromDisk();
    addTearDown(restarted.dispose);
    expect(restarted.themeController.hasCommittedSkin, isTrue);
    expect(restarted.themeSkinService.savedSnapshot?.baseVariant, variant);
  });

  late Directory tempDir;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('ox_theme_lifecycle_');
  });

  tearDown(() {
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  group('导入字段消费、未知扩展保留与多层令牌投影', () {
    test('扁平与点号外部主题字段映射为实际渲染令牌并原样保留未知扩展', () async {
      final fixture = jsonEncode(<String, Object>{
        'background': '#1B2430',
        'surface': '#243040',
        'text_color': '#E8EEF5',
        'theme.primary': '#3AA688',
        'bubble_ai': '#2C3A4D',
        'bubble_user': '#215E4E',
        'ext_layout_density': 'compact_cards',
        'ext_vendor_payload': <String, Object>{
          'version': 3,
          'flags': <String>['sync_off', 'local_only'],
        },
      });

      final service = OxThemeSkinService();
      addTearDown(service.dispose);

      final draft = await service.importForPreview(fixture);
      final importRes = draft.importResult!;

      expect(importRes.exactCount, 6);
      expect(importRes.unmappedCount, 2);
      expect(draft.document.extensions['ext_layout_density'], 'compact_cards');
      expect(
        (draft.document.extensions['ext_vendor_payload'] as Map)['version'],
        3,
      );

      final tokens = draft.previewTokens;
      expect(tokens.brightness, Brightness.dark);
      expect(tokens.colors.accent, const Color(0xFF3AA688));
      expect(tokens.colors.inkPrimary, const Color(0xFFE8EEF5));
      expect(tokens.colors.readingSurface, const Color(0xFF2C3A4D));
      expect(tokens.colors.surface.r, closeTo(const Color(0xFF243040).r, 0.01));
    });

    test('快照式外部外观字段消费字体缩放、背景不透明度、模糊半径与气泡颜色', () async {
      final fixture = jsonEncode(<String, Object>{
        'theme_mode': 'dark',
        'bubble_ai_bubble_color': '#1E293B',
        'bubble_user_bubble_color': '#0F766E',
        'bubble_ai_text_color': '#F1F5F9',
        'custom_primary_color': '#38BDF8',
        'font_scale': 1.2,
        'background_image_opacity': 0.65,
        'background_blur_radius': 20.0,
        'bubble_ai_bubble_liquid_glass': true,
        'ext_unrecognized_mode': 'custom_card_v2',
      });

      final service = OxThemeSkinService();
      addTearDown(service.dispose);

      final draft = await service.importForPreview(fixture);
      final tokens = draft.previewTokens;

      expect(tokens.brightness, Brightness.dark);
      expect(tokens.colors.accent, const Color(0xFF38BDF8));
      expect(tokens.colors.inkPrimary, const Color(0xFFF1F5F9));
      expect(tokens.colors.readingSurface, const Color(0xFF1E293B));
      expect(tokens.typography.body.fontSize, closeTo(15.0 * 1.2, 0.01));
      expect(tokens.glass.defaultBackgroundIntensity, closeTo(0.65, 0.01));
      expect(tokens.glass.blurSigma, closeTo(20.0 * 0.85, 0.1));
      expect(
        draft.document.extensions['ext_unrecognized_mode'],
        'custom_card_v2',
      );
    });

    test('原有个性化皮肤配置（values 包装与旧版字段）完整迁移颜色、文字、间距圆角与背景参数', () async {
      final validWallpaper = File('${tempDir.path}/synthetic_bg.png')
        ..writeAsBytesSync(_syntheticPngBytes(), flush: true);
      final validFont = File('${tempDir.path}/synthetic_ui.ttf')
        ..writeAsBytesSync(_syntheticSfntHeaderBytes(), flush: true);

      final legacyWrapped = jsonEncode(<String, Object>{
        'name': '合成暖墨旧版配置',
        'values': <String, Object>{
          'mode': 'custom',
          'backgroundArgb': 0xFFF2ECE1,
          'background2Argb': 0xFFE5DCCB,
          'inBubbleArgb': 0xFFFCF9F2,
          'outBubbleArgb': 0xFFDCEBE5,
          'textArgb': 0xFF23201B,
          'primaryColorArgb': 0xFF8C3B2B,
          'borderArgb': 0xFF9E9482,
          'borderWidth': 1.5,
          'cornerRadius': 20,
          'density': 'comfortable',
          'fontScale': 1.15,
          'lineHeight': 1.7,
          'backgroundAlpha': 204, // 204 / 255 = 0.80
          'backgroundDim': 51, // 51 / 255 = 0.20
          'backgroundBlur': 2, // 旧版 2 档 -> 16px
          'backgroundImage': validWallpaper.path,
          'fontPath': validFont.path,
          'ext_inner_custom': 'kept_inner',
        },
        'ext_outer_tag': 'kept_outer',
      });

      final service = OxThemeSkinService();
      addTearDown(service.dispose);

      final draft = await service.importForPreview(legacyWrapped);
      final cfg = draft.config;
      final tokens = draft.previewTokens;

      expect(draft.importResult!.unavailableAssets.single.requested, validWallpaper.path);
      expect(cfg.customWallpaperPath, isNull);
      expect(cfg.customFontPath, validFont.path);
      expect(cfg.customRadius, 20.0);
      expect(cfg.customSpacingScale, closeTo(1.15, 0.01));
      expect(cfg.backgroundIntensity, closeTo(0.80, 0.01));
      expect(cfg.wallpaperDim, closeTo(0.20, 0.01));
      expect(cfg.wallpaperBlur, 16.0);

      expect(tokens.colors.accent, const Color(0xFF8C3B2B));
      expect(tokens.colors.inkPrimary, const Color(0xFF23201B));
      expect(tokens.colors.readingSurface, const Color(0xFFFCF9F2));
      expect(tokens.radius.lg, 20.0);
      expect(tokens.spacing.pageHorizontal, closeTo(20.0 * 1.15, 0.01));
      expect(tokens.typography.body.fontSize, closeTo(15.0 * 1.15, 0.01));
      expect(tokens.typography.body.height, closeTo(1.7, 0.01));
      expect(tokens.components.borderThin, 1.5);
      expect(draft.document.extensions['ext_inner_custom'], 'kept_inner');
      expect(draft.document.extensions['ext_outer_tag'], 'kept_outer');
    });

    test('嵌套未知结构、非标准颜色词与空配置如实统计且不丢失原始数据', () {
      final nestedRes = OxSkinImporter.importJson(
        '{"theme":{"background":"#1A1A2E","surface":"#16213E"}}',
      );
      expect(nestedRes.exactCount, 0);
      expect(nestedRes.unmappedCount, 1);
      expect(
        (nestedRes.patch.extensions['theme'] as Map)['background'],
        '#1A1A2E',
      );

      final approxColorRes = OxSkinImporter.importJson(
        '{"accent":"named_crimson","background":"#101418"}',
      );
      expect(approxColorRes.exactCount, 1);
      expect(approxColorRes.approxCount, 1);
      expect(approxColorRes.patch.extensions['accent'], 'named_crimson');

      final emptyRes = OxSkinImporter.importJson('{}');
      expect(emptyRes.exactCount, 0);
      expect(emptyRes.approxCount, 0);
      expect(emptyRes.unmappedCount, 0);
      expect(emptyRes.summaryMessage, contains('未识别到可渲染的外观字段'));
    });

    test('支持晚绑定令牌引用、明暗双分支解析、作用域覆盖与显式 null 撤销继承', () {
      final baseDoc = OxSkinDocument.fromJson(<String, dynamic>{
        'schema': 'oxskin/1',
        'meta': <String, dynamic>{'id': 'scoped_test', 'mode': 'dark'},
        'tokens': <String, dynamic>{
          'color': <String, dynamic>{
            'brand': <String, dynamic>{'light': '#9E3B24', 'dark': '#5CA8FF'},
            'accent': r'$token.color.brand',
            'bg': '#10131A',
            'surface': '#191E29',
          },
          'radius': <String, dynamic>{
            'lg': <String, dynamic>{'value': 14, 'unit': 'dp'},
          },
        },
      });

      final scopedDoc = baseDoc
          .withDialogScope('dlg_alpha', <String, dynamic>{
            'page': <String, dynamic>{'accent': '#F59E0B'},
            'chat': <String, dynamic>{'radius': 24},
          })
          .withAgentScope('agent_beta', <String, dynamic>{
            'page': <String, dynamic>{'accent': '#34D399'},
          });

      final baseCfg = OxSkinProjection.configFromDocument(scopedDoc);
      final globalTokens = OxSkinProjection.project(
        baseCfg,
        document: scopedDoc,
      );
      expect(globalTokens.colors.accent, const Color(0xFF5CA8FF));
      expect(globalTokens.radius.lg, 14.0);

      final dialogTokens = OxSkinProjection.project(
        baseCfg,
        document: scopedDoc,
        scope: OxSkinScopeKey.ofDialog('dlg_alpha'),
      );
      expect(dialogTokens.colors.accent, const Color(0xFFF59E0B));
      expect(dialogTokens.radius.lg, 24.0);

      // Agent 作用域优先级高于会话作用域
      final agentOverDialogTokens = OxSkinProjection.project(
        baseCfg,
        document: scopedDoc,
        scope: OxSkinScopeKey.ofAgent('agent_beta', dialogId: 'dlg_alpha'),
      );
      expect(agentOverDialogTokens.colors.accent, const Color(0xFF34D399));
      expect(agentOverDialogTokens.radius.lg, 24.0);

      // 显式置空作用域覆盖后恢复继承
      final clearedAgentDoc = scopedDoc.withAgentScope('agent_beta', null);
      final revertedTokens = OxSkinProjection.project(
        baseCfg,
        document: clearedAgentDoc,
        scope: OxSkinScopeKey.ofAgent('agent_beta', dialogId: 'dlg_alpha'),
      );
      expect(revertedTokens.colors.accent, const Color(0xFFF59E0B));
    });
  });

  group('外观中心真实全链路：导入 -> 预览隔离 -> 取消回滚 -> 微调改版保存 -> 重启恢复 -> 导出再导入', () {
    testWidgets('预览不提前改动已保存皮肤，取消完整回滚，确认保存后跨重启与导出再导入完全一致', (tester) async {
      tester.view.physicalSize = const Size(420, 1100);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);

      final wallpaperFile = File('${tempDir.path}/neutral_wallpaper.png')
        ..writeAsBytesSync(_syntheticPngBytes(), flush: true);

      final appController = OxThemeController(OxThemeVariant.paperInk);
      final skinService = OxThemeSkinService.withRoot(tempDir)
        ..restore(controller: appController);

      final committedScaleCallbacks = <double>[];
      final committedMotions = <OxMotionConfig>[];
      OxThemeTokens? outerAppTokens;

      Widget buildAppTree({
        required OxThemeController controller,
        required OxThemeSkinService service,
      }) {
        return MaterialApp(
          home: OxThemeHost(
            controller: controller,
            child: Column(
              children: [
                Builder(
                  builder: (outerCtx) {
                    outerAppTokens = OxThemeScope.of(outerCtx);
                    return const SizedBox.shrink();
                  },
                ),
                Expanded(
                  child: AppearanceCenterPage(
                    themeController: controller,
                    skinService: service,
                    onFontScaleChanged: committedScaleCallbacks.add,
                    onMotionChanged: committedMotions.add,
                  ),
                ),
              ],
            ),
          ),
        );
      }

      await tester.pumpWidget(
        buildAppTree(controller: appController, service: skinService),
      );
      await tester.pumpAndSettle();

      // 记录初始已保存渲染状态
      final initialSavedTokens = outerAppTokens!;
      expect(initialSavedTokens.colors.accent, OxThemes.paperInkDark.colors.accent);
      expect(initialSavedTokens.radius.lg, 14.0);
      expect(initialSavedTokens.typography.body.fontSize, 15.0);
      expect(find.text('已保存'), findsOneWidget);

      // 构造覆盖颜色、文字、间距/圆角、壁纸/背景强度与未知扩展的中性合成 fixture
      final syntheticImportJson = jsonEncode(<String, Object>{
        'name': '中性暖青合成方案',
        'canvasHex': '#17212B',
        'surfaceHex': '#212E3B',
        'inkHex': '#EBF1F6',
        'accentHex': '#3BA58B',
        'bubbleInHex': '#283848',
        'uiFont': 'Noto Serif SC',
        'monoFont': 'Fira Code',
        'fontScale': 1.2,
        'lineHeight': 1.75,
        'fontWeight': 600,
        'radius': 22.0,
        'spacingScale': 1.2,
        'customWallpaperPath': wallpaperFile.path,
        'crop': 'topFocus',
        'backgroundIntensity': 0.75,
        'wallpaperBlur': 18.0,
        'wallpaperDim': 0.35,
        'reduceMotion': true,
        'ext_custom_rule': 'preserve_token_bridge',
        'ext_nested_spec': <String, Object>{'rev': 5, 'mode': 'neutral'},
      });

      // 1. 打开导入弹层，粘贴合成 fixture 并解析应用到草稿预览
      await tester.tap(find.text('导入主题'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, syntheticImportJson);
      await tester.tap(find.text('解析并应用'));
      await tester.pumpAndSettle();

      // 验证页面内草稿预览已真实消费导入后的间距、壁纸状态与排版令牌
      final sliverPadding = tester.widget<SliverPadding>(
        find.byType(SliverPadding),
      );
      expect(sliverPadding.padding, const EdgeInsets.all(24.0));

      await _scrollTo(
        tester,
        find.byKey(const ValueKey<String>('ox_wallpaper_fallback_status')),
      );
      expect(
        find.byKey(const ValueKey<String>('ox_wallpaper_fallback_status')),
        findsOneWidget,
      );

      await _scrollTo(
        tester,
        find.byKey(const ValueKey<String>('ox_typography_body_sample')),
      );
      final bodySample = tester.widget<Text>(
        find.byKey(const ValueKey<String>('ox_typography_body_sample')),
      );
      expect(bodySample.style!.fontSize, closeTo(18.0, 0.01));
      expect(bodySample.style!.height, closeTo(1.75, 0.01));
      expect(bodySample.style!.fontWeight, FontWeight.w600);
      expect(bodySample.style!.fontFamily, 'Noto Serif SC');
      expect(bodySample.style!.color, const Color(0xFFEBF1F6));

      final monoSample = tester.widget<Text>(
        find.byKey(const ValueKey<String>('ox_typography_mono_sample')),
      );
      expect(monoSample.style!.fontFamily, 'Fira Code');
      expect(monoSample.style!.fontSize, closeTo(12.5 * 1.2, 0.01));

      // 关键断言：预览阶段严禁提前改变外部已保存皮肤、全局回调或磁盘文件
      expect(outerAppTokens!.colors.accent, initialSavedTokens.colors.accent);
      expect(outerAppTokens!.radius.lg, 14.0);
      expect(outerAppTokens!.typography.body.fontSize, 15.0);
      expect(committedScaleCallbacks, isEmpty);
      expect(committedMotions, isEmpty);
      expect(skinService.hasSavedCustomSkin, isFalse);
      expect(File('${tempDir.path}/oxskin/oxui.json').existsSync(), isFalse);

      // 2. 点击取消：完整回滚所有预览状态到初始已保存方案
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();

      expect(find.text('已保存'), findsOneWidget);
      await _scrollTo(
        tester,
        find.byKey(const ValueKey<String>('ox_typography_body_sample')),
      );
      final rolledBackBody = tester.widget<Text>(
        find.byKey(const ValueKey<String>('ox_typography_body_sample')),
      );
      expect(rolledBackBody.style!.fontSize, closeTo(15.0, 0.01));
      expect(rolledBackBody.style!.fontWeight, FontWeight.w400);

      final rolledBackPadding = tester.widget<SliverPadding>(
        find.byType(SliverPadding),
      );
      expect(rolledBackPadding.padding, const EdgeInsets.all(20.0));
      expect(
        find.byKey(const ValueKey<String>('ox_wallpaper_fallback_status')),
        findsNothing,
      );

      // 3. 重新导入并进行二次微调（修改强调色、圆角、字重与背景强度），另存为改版预设，再确认保存
      await _scrollTo(tester, find.text('导入主题'));
      await tester.tap(find.text('导入主题'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, syntheticImportJson);
      await tester.tap(find.text('解析并应用'));
      await tester.pumpAndSettle();

      // 微调强调色为 #2E6B47
      await _scrollTo(
        tester,
        find.byKey(const ValueKey<String>('ox_swatch_accent')),
      );
      await tester.tap(find.byKey(const ValueKey<String>('ox_swatch_accent')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, '#2E6B47');
      await tester.tap(find.text('应用'));
      await tester.pumpAndSettle();

      // 微调圆角滑块、背景强度滑块与字重滑块（500）
      await _scrollTo(
        tester,
        find.byKey(const ValueKey<String>('ox_slider_radius')),
      );
      final radiusSlider = tester.widget<Slider>(
        find.byKey(const ValueKey<String>('ox_slider_radius')),
      );
      radiusSlider.onChanged!(26.0);
      await tester.pump();

      await _scrollTo(
        tester,
        find.byKey(const ValueKey<String>('ox_slider_bg_intensity')),
      );
      final intensitySlider = tester.widget<Slider>(
        find.byKey(const ValueKey<String>('ox_slider_bg_intensity')),
      );
      intensitySlider.onChanged!(0.60);
      await tester.pump();

      await _scrollTo(
        tester,
        find.byKey(const ValueKey<String>('ox_slider_font_weight')),
      );
      final weightSlider = tester.widget<Slider>(
        find.byKey(const ValueKey<String>('ox_slider_font_weight')),
      );
      weightSlider.onChanged!(500.0);
      await tester.pumpAndSettle();

      // 另存为改版预设：写入 presets/ 但仍不提前覆盖当前已保存生效皮肤
      await _scrollTo(tester, find.text('存为新预设'));
      await tester.tap(find.text('存为新预设'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, '合成改版预设A');
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();

      expect(skinService.presets, hasLength(1));
      expect(skinService.presets.first.name, '合成改版预设A');
      expect(File('${tempDir.path}/oxskin/oxui.json').existsSync(), isFalse);
      expect(outerAppTokens!.colors.accent, initialSavedTokens.colors.accent);

      // 等待预设保存提示条消退后，点击「保存方案」正式确认持久化
      ScaffoldMessenger.of(tester.element(find.byType(AppearanceCenterPage)))
          .clearSnackBars();
      await tester.pumpAndSettle();
      await tester.tap(find.text('保存方案'));
      await tester.pumpAndSettle();

      expect(find.text('已保存'), findsOneWidget);
      expect(File('${tempDir.path}/oxskin/oxui.json').existsSync(), isTrue);
      expect(
        Directory('${tempDir.path}/oxskin')
            .listSync()
            .where((e) => e.path.endsWith('.tmp')),
        isEmpty,
      );

      // 验证外部应用宿主立刻收到保存后的全部令牌投影
      expect(outerAppTokens!.colors.accent, const Color(0xFF2E6B47));
      expect(outerAppTokens!.colors.inkPrimary, const Color(0xFFEBF1F6));
      expect(outerAppTokens!.colors.readingSurface, const Color(0xFF283848));
      expect(outerAppTokens!.radius.lg, 26.0);
      expect(outerAppTokens!.spacing.pageHorizontal, closeTo(24.0, 0.01));
      expect(outerAppTokens!.typography.body.fontSize, closeTo(18.0, 0.01));
      expect(outerAppTokens!.typography.body.height, closeTo(1.75, 0.01));
      expect(outerAppTokens!.typography.body.fontWeight, FontWeight.w500);
      expect(outerAppTokens!.typography.mono.fontFamily, 'Fira Code');
      expect(
        outerAppTokens!.glass.defaultBackgroundIntensity,
        closeTo(0.60, 0.01),
      );
      expect(committedScaleCallbacks.last, closeTo(1.2, 0.01));
      expect(committedMotions.last.reduceMotion, isTrue);

      // 4. 模拟进程重启：销毁全部控制器与视图，从同一目录新建实例恢复
      await tester.pumpWidget(const SizedBox.shrink());
      appController.dispose();
      skinService.dispose();

      final restartedController = OxThemeController(OxThemeVariant.paperInk);
      addTearDown(restartedController.dispose);
      final restartedService = OxThemeSkinService.withRoot(tempDir)
        ..restore(controller: restartedController);
      addTearDown(restartedService.dispose);

      await tester.pumpWidget(
        buildAppTree(
          controller: restartedController,
          service: restartedService,
        ),
      );
      await tester.pumpAndSettle();

      expect(restartedService.presets.map((p) => p.name), contains('合成改版预设A'));
      expect(outerAppTokens!.colors.accent, const Color(0xFF2E6B47));
      expect(outerAppTokens!.colors.inkPrimary, const Color(0xFFEBF1F6));
      expect(outerAppTokens!.radius.lg, 26.0);
      expect(outerAppTokens!.spacing.pageHorizontal, closeTo(24.0, 0.01));
      expect(outerAppTokens!.typography.body.fontSize, closeTo(18.0, 0.01));
      expect(outerAppTokens!.typography.body.height, closeTo(1.75, 0.01));
      expect(outerAppTokens!.typography.body.fontWeight, FontWeight.w500);
      expect(outerAppTokens!.typography.mono.fontFamily, 'Fira Code');
      expect(
        outerAppTokens!.glass.defaultBackgroundIntensity,
        closeTo(0.60, 0.01),
      );
      expect(
        restartedService.savedSnapshot!.document.extensions['ext_custom_rule'],
        'preserve_token_bridge',
      );

      // 5. 导出 JSON 并在全新隔离目录中再导入，验证完整往返一致性
      await _scrollTo(tester, find.text('导出 JSON'));
      await tester.tap(find.text('导出 JSON'));
      await tester.pumpAndSettle();

      final exportedWidget = tester.widget<SelectableText>(
        find.byKey(const ValueKey<String>('ox_skin_export_json')),
      );
      final exportedJson = exportedWidget.data!;
      expect(exportedJson, contains('"schema": "oxskin/1"'));

      final cleanDir = Directory('${tempDir.path}/reimport_isolated')
        ..createSync(recursive: true);
      final reimportCtrl = OxThemeController();
      addTearDown(reimportCtrl.dispose);
      final reimportSvc = OxThemeSkinService.withRoot(cleanDir);
      addTearDown(reimportSvc.dispose);

      final reimportedDraft = await reimportSvc.importForPreview(exportedJson);
      final saveReimported = reimportSvc.saveCommitted(
        variant: reimportedDraft.baseVariant,
        config: reimportedDraft.config,
        document: reimportedDraft.document,
        controller: reimportCtrl,
      );
      expect(saveReimported.ok, isTrue);

      expect(
        reimportCtrl.committedConfig?.canvasHex,
        restartedController.committedConfig?.canvasHex,
      );
      final reimportedTokens = reimportCtrl.resolveTokens(
        platformBrightness: tester.platformDispatcher.platformBrightness,
      );
      expect(reimportedTokens.brightness, outerAppTokens!.brightness);
      expect(reimportedTokens.colors.accent, outerAppTokens!.colors.accent);
      expect(reimportedTokens.colors.canvas, outerAppTokens!.colors.canvas);
      expect(reimportedTokens.colors.surface, outerAppTokens!.colors.surface);
      expect(
        reimportedTokens.colors.inkPrimary,
        outerAppTokens!.colors.inkPrimary,
      );
      expect(
        reimportedTokens.colors.readingSurface,
        outerAppTokens!.colors.readingSurface,
      );
      expect(reimportedTokens.radius.lg, outerAppTokens!.radius.lg);
      expect(
        reimportedTokens.spacing.pageHorizontal,
        closeTo(outerAppTokens!.spacing.pageHorizontal, 0.01),
      );
      expect(
        reimportedTokens.typography.body.fontSize,
        closeTo(outerAppTokens!.typography.body.fontSize!, 0.01),
      );
      expect(
        reimportedTokens.typography.body.height,
        closeTo(outerAppTokens!.typography.body.height!, 0.01),
      );
      expect(
        reimportedTokens.typography.body.fontWeight,
        outerAppTokens!.typography.body.fontWeight,
      );
      expect(
        reimportedTokens.typography.mono.fontFamily,
        outerAppTokens!.typography.mono.fontFamily,
      );
      expect(
        reimportedTokens.glass.defaultBackgroundIntensity,
        closeTo(outerAppTokens!.glass.defaultBackgroundIntensity, 0.01),
      );
      expect(
        reimportSvc.savedSnapshot!.document.extensions['ext_custom_rule'],
        'preserve_token_bridge',
      );
      expect(
        (reimportSvc.savedSnapshot!.document.extensions['ext_nested_spec']
            as Map)['rev'],
        5,
      );

      // 关闭导出弹层并卸载组件树，确保控制器销毁无残留监听
      Navigator.of(tester.element(find.byType(SelectableText))).pop();
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox.shrink());
    });
  });

  group('损坏输入、缺失字体/壁纸如实降级与持久化屏障', () {
    testWidgets('损坏 JSON 输入报错且不改动草稿或已保存皮肤', (tester) async {
      final ctrl = OxThemeController(OxThemeVariant.paperInk);
      addTearDown(ctrl.dispose);
      final svc = OxThemeSkinService();
      addTearDown(svc.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: OxThemeHost(
            controller: ctrl,
            child: AppearanceCenterPage(
              themeController: ctrl,
              skinService: svc,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('导入主题'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, '{ broken_json: ');
      await tester.tap(find.text('解析并应用'));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey<String>('ox_skin_import_error')),
        findsOneWidget,
      );
      expect(find.textContaining('JSON 语法损坏'), findsWidgets);

      // 关闭导入弹层后，原方案未被污染，仍处于「已保存」状态
      await tester.tap(find.bySemanticsLabel('关闭面板'));
      await tester.pumpAndSettle();
      expect(find.text('已保存'), findsOneWidget);
      expect(ctrl.tokens.colors.accent, OxThemes.paperInk.colors.accent);
    });

    testWidgets('缺失或损坏的字体与壁纸按实际可用性说明并安全回退，其余合法令牌正常生效', (tester) async {
      tester.view.physicalSize = const Size(420, 1100);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final brokenImg = File('${tempDir.path}/corrupt_img.png')
        ..writeAsStringSync('not_an_image_header_at_all', flush: true);
      final brokenFont = File('${tempDir.path}/corrupt_font.ttf')
        ..writeAsStringSync('not_a_valid_sfnt_font_file', flush: true);

      final ctrl = OxThemeController(OxThemeVariant.paperInk);
      addTearDown(ctrl.dispose);
      final svc = OxThemeSkinService();
      addTearDown(svc.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: OxThemeHost(
            controller: ctrl,
            child: AppearanceCenterPage(
              themeController: ctrl,
              skinService: svc,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 场景 A：引用不存在的壁纸与不存在的字体路径 + 未内置字体名
      final missingAssetsFixture = jsonEncode(<String, Object>{
        'accentHex': '#2B6CB0',
        'radius': 19.0,
        'customWallpaperPath': '${tempDir.path}/does_not_exist_bg.png',
        'fontPath': '${tempDir.path}/does_not_exist_font.ttf',
        'uiFont': 'UninstalledCustomDisplayFont',
      });

      await tester.tap(find.text('导入主题'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, missingAssetsFixture);
      await tester.tap(find.text('解析并应用'));
      await tester.pumpAndSettle();

      final noticeText = tester
          .widget<Text>(
            find.byKey(const ValueKey<String>('ox_skin_import_notice')),
          )
          .data!;
      expect(noticeText, contains('重新选择原主题的壁纸'));
      expect(noticeText, contains('界面字体文件不存在'));
      expect(noticeText, contains('未内置界面字体'));

      // 壁纸未挂载损坏图片，界面字体回退至内置字体，合法圆角 19dp 仍正常生效
      await _scrollTo(
        tester,
        find.byKey(const ValueKey<String>('ox_slider_radius')),
      );
      final radiusAfterImport = tester.widget<Slider>(
        find.byKey(const ValueKey<String>('ox_slider_radius')),
      );
      expect(radiusAfterImport.value, closeTo(19.0, 0.01));

      await _scrollTo(
        tester,
        find.byKey(const ValueKey<String>('ox_wallpaper_fallback_status')),
      );
      expect(
        find.byKey(const ValueKey<String>('ox_wallpaper_fallback_status')),
        findsOneWidget,
      );

      await _scrollTo(
        tester,
        find.byKey(const ValueKey<String>('ox_font_availability_status')),
      );
      expect(
        find.byKey(const ValueKey<String>('ox_font_availability_status')),
        findsOneWidget,
      );
      final bodyText = tester.widget<Text>(
        find.byKey(const ValueKey<String>('ox_typography_body_sample')),
      );
      expect(bodyText.style!.fontFamily, 'IBM Plex Sans');

      // 场景 B：文件存在但二进制头损坏，同样给出损坏说明并回退
      final corruptAssetsRes = OxSkinImporter.importJson(
        jsonEncode(<String, Object>{
          'customWallpaperPath': brokenImg.path,
          'codeFontPath': brokenFont.path,
        }),
      );
      expect(corruptAssetsRes.unavailableAssets, hasLength(2));
      expect(corruptAssetsRes.summaryMessage, contains('壁纸文件格式损坏'));
      expect(corruptAssetsRes.summaryMessage, contains('代码字体文件格式损坏'));
    });

    test('已保存壁纸在重启前被移除时，恢复流程说明缺失原因且保留其余自定义配置', () {
      final wallpaperFile = File('${tempDir.path}/ephemeral_bg.png')
        ..writeAsBytesSync(_syntheticPngBytes(), flush: true);

      final svc1 = OxThemeSkinService.withRoot(tempDir);
      addTearDown(svc1.dispose);
      final saveRes = svc1.saveCommitted(
        variant: OxThemeVariant.obsidianGlass,
        config: OxAppearanceConfig.forVariant(OxThemeVariant.obsidianGlass)
            .copyWith(
              accentHex: 0xFFE07A5F,
              customRadius: 21.0,
              customWallpaperPath: wallpaperFile.path,
              wallpaperPreset: '相册自选',
              extensions: const <String, dynamic>{'ext_keep': 'preserved'},
            ),
      );
      expect(saveRes.ok, isTrue);

      // 删除磁盘上的壁纸原文件后模拟重启
      wallpaperFile.deleteSync();

      final ctrl2 = OxThemeController();
      addTearDown(ctrl2.dispose);
      final svc2 = OxThemeSkinService.withRoot(tempDir)
        ..restore(controller: ctrl2);
      addTearDown(svc2.dispose);

      expect(svc2.lastRestoreWarning, contains('壁纸文件不存在'));
      expect(svc2.savedSnapshot!.config.customWallpaperPath, isNull);
      expect(ctrl2.tokens.colors.accent, const Color(0xFFE07A5F));
      expect(ctrl2.tokens.radius.lg, 21.0);
      expect(svc2.savedSnapshot!.document.extensions['ext_keep'], 'preserved');
    });

    test('写入失败触发持久化屏障，不更新已保存快照与全局主题控制器；备份与预设目录互不污染', () {
      final memStore = OxMemorySkinStore();
      final ctrl = OxThemeController(OxThemeVariant.paperInk);
      addTearDown(ctrl.dispose);
      final svc = OxThemeSkinService(store: memStore)..bindController(ctrl);
      addTearDown(svc.dispose);

      // 先成功保存一版基准方案并创建备份
      final firstSave = svc.saveCommitted(
        variant: OxThemeVariant.paperInk,
        config: OxAppearanceConfig.forVariant(OxThemeVariant.paperInk)
            .copyWith(accentHex: 0xFF3D5A80, customRadius: 18.0),
        controller: ctrl,
      );
      expect(firstSave.ok, isTrue);
      expect(ctrl.tokens.colors.accent, const Color(0xFF3D5A80));

      final backupKey = svc.backupCurrent(timestampMs: 1000);
      expect(backupKey, isNotNull);
      expect(svc.presets, isEmpty, reason: '备份不应写入自定义预设列表');

      // 模拟底层写入失败：新保存被拒绝，已保存快照与全局控制器保持上一版不变
      memStore.failWrites = true;
      final failedSave = svc.saveCommitted(
        variant: OxThemeVariant.terminalMono,
        config: OxAppearanceConfig.forVariant(OxThemeVariant.terminalMono)
            .copyWith(accentHex: 0xFFEF4444, customRadius: 4.0),
        controller: ctrl,
      );
      expect(failedSave.ok, isFalse);
      expect(ctrl.value, OxThemeVariant.paperInk);
      expect(ctrl.tokens.colors.accent, const Color(0xFF3D5A80));
      expect(svc.savedSnapshot!.config.customRadius, 18.0);

      // 恢复写入能力后修改皮肤，再从备份还原
      memStore.failWrites = false;
      svc.saveCommitted(
        variant: OxThemeVariant.terminalMono,
        config: OxAppearanceConfig.forVariant(OxThemeVariant.terminalMono)
            .copyWith(accentHex: 0xFF10B981, customRadius: 6.0),
        controller: ctrl,
      );
      expect(ctrl.tokens.radius.lg, 6.0);

      final restored = svc.restoreLatestBackup(controller: ctrl);
      expect(restored.ok, isTrue);
      expect(ctrl.value, OxThemeVariant.paperInk);
      expect(ctrl.tokens.colors.accent, const Color(0xFF3D5A80));
      expect(ctrl.tokens.radius.lg, 18.0);
    });
  });
}
