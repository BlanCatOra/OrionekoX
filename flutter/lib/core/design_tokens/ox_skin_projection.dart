import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/services/settings/ox_skin_fonts.dart';

import 'ox_appearance_types.dart';
import 'ox_contrast_audit.dart';
import 'ox_skin_document.dart';
import 'ox_skin_importer.dart';
import 'ox_themes.dart';
import 'ox_tokens.dart';

/// 皮肤文档、外观配置与渲染令牌之间的双向投影与同步。
abstract final class OxSkinProjection {
  static const Map<String, String> _legacyWallpaperPresetMap = <String, String>{
    'rain': '浅灰纹理',
    'snow_night': '深色渐变',
    'snow_light': '纸张纹理',
    'snow_crystal': '纸张纹理',
    'snow_drift': '纸张纹理',
  };

  /// 将聊天专用的气泡配色与边框投影到实际消息背景。
  static BoxDecoration? chatBubble({
    required OxAppearanceConfig? config,
    required OxSkinDocument? document,
    required OxThemeTokens tokens,
    required bool outgoing,
  }) {
    final color = outgoing ? config?.bubbleOutHex : config?.bubbleInHex;
    if (config == null || color == null) return null;
    final bubble = _optMap(document?.components['bubble']);
    final alpha = _tryDouble(bubble['alpha'])?.clamp(0.0, 1.0) ?? 1.0;
    final fill = Color(color);
    final width = config.borderWidth ?? 0.0;
    return BoxDecoration(
      color: fill.withValues(alpha: fill.a * alpha),
      borderRadius: BorderRadius.circular(config.customRadius),
      border: width > 0
          ? Border.all(color: tokens.colors.border, width: width)
          : null,
    );
  }

  static BoxDecoration defaultChatBubble({
    required OxThemeTokens tokens,
    required String style,
    required bool outgoing,
  }) {
    final c = tokens.colors;
    final dark = tokens.brightness == Brightness.dark;
    if (style == 'minimal') {
      final edge = BorderSide(
        color: outgoing ? c.brandPrimary : c.borderStrong,
        width: 2,
      );
      const radius = Radius.circular(12);
      const corner = Radius.circular(5);
      return BoxDecoration(
        color: c.surfaceSubtle,
        border: BorderDirectional(start: outgoing ? BorderSide.none : edge,
            end: outgoing ? edge : BorderSide.none),
        borderRadius: BorderRadiusDirectional.only(
          topStart: outgoing ? radius : corner,
          bottomStart: outgoing ? radius : corner,
          topEnd: outgoing ? corner : radius,
          bottomEnd: outgoing ? corner : radius,
        ),
      );
    }
    final rounded = style == 'bubble';
    final radius = Radius.circular(rounded ? 22 : 17);
    const tail = Radius.circular(6);
    return BoxDecoration(
      color: outgoing && rounded
          ? c.brandPrimary.withValues(alpha: dark ? 0.21 : 0.12)
          : c.readingSurface,
      borderRadius: BorderRadiusDirectional.only(
        topStart: radius,
        topEnd: radius,
        bottomStart: outgoing ? radius : tail,
        bottomEnd: outgoing ? tail : radius,
      ),
      border: Border.all(
        color: outgoing && rounded
            ? c.brandPrimary.withValues(alpha: dark ? 0.42 : 0.27)
            : c.borderSubtle,
        width: 0.8,
      ),
    );
  }

  /// 按消息气泡的实际底色选择旧版主题的正文色。
  static Color? legacyBubbleInk({
    required OxAppearanceConfig? config,
    required OxSkinDocument? document,
    required OxThemeTokens tokens,
    required Color? fill,
  }) {
    if (document?.meta['sourceFormat'] != 'oxtheme' || fill == null) return null;
    final uiInk = tokens.colors.contentPrimary;
    final ink = config?.inkHex;
    return _readableInk(
      ink == null ? uiInk : Color(ink),
      uiInk,
      OxContrastAudit.alphaComposite(fill, tokens.colors.canvas),
    );
  }

  static Color _readableInk(Color requested, Color fallback, Color surface) {
    if (OxContrastAudit.contrastRatio(requested, surface) >= 4.5) {
      return requested;
    }
    if (OxContrastAudit.contrastRatio(fallback, surface) >= 4.5) return fallback;
    return OxContrastAudit.contrastRatio(Colors.white, surface) >=
            OxContrastAudit.contrastRatio(Colors.black, surface)
        ? Colors.white
        : Colors.black;
  }

  /// 从皮肤文档解析基础主题变体。
  static OxThemeVariant variantFromDocument(
    OxSkinDocument doc, {
    OxThemeVariant fallback = OxThemeVariant.paperInk,
  }) {
    final explicit = doc.meta['baseVariant']?.toString() ?? '';
    for (final v in OxThemeVariant.values) {
      if (v.name == explicit) return v;
    }
    final idLower = doc.id.toLowerCase();
    if (idLower.contains('terminal')) return OxThemeVariant.terminalMono;
    if (idLower.contains('obsidian')) return OxThemeVariant.obsidianGlass;
    if (idLower.contains('orrery')) return OxThemeVariant.orreryAstral;
    return fallback;
  }

  /// 从皮肤文档（及可选作用域）提取外观微调配置，保留全部扩展字段。
  static OxAppearanceConfig configFromDocument(
    OxSkinDocument doc, {
    OxThemeVariant fallbackVariant = OxThemeVariant.paperInk,
    OxAppearanceConfig? baseConfig,
    OxSkinScopeKey? scope,
  }) {
    final variant = variantFromDocument(doc, fallback: fallbackVariant);
    final seed = baseConfig ?? OxAppearanceConfig.forVariant(variant);

    final mergedMap = OxSkinMerger.mergeDocument(
      defaults: doc.toJson(),
      scopeChain: doc.scopeChain(scope),
    );
    final rawTokens = _optMap(mergedMap['tokens']);
    final isDark = _inferDarkMode(doc, rawTokens, variant);
    final resolvedDoc = OxSkinMerger.resolveTokens(
      mergedMap,
      rawTokens,
      dark: isDark,
    );

    final tokens = _optMap(resolvedDoc['tokens']);
    final colors = _optMap(tokens['color']);
    final typeMap = _optMap(tokens['type']);
    final typeBody = _optMap(typeMap['body']);
    final typeCode = _optMap(typeMap['code']);
    final space = _optMap(tokens['space']);
    final radius = _optMap(tokens['radius']);
    final motion = _optMap(tokens['motion']);
    final material = _optMap(tokens['material']);
    final components = _optMap(resolvedDoc['components']);
    final shell = _optMap(resolvedDoc['shell']);
    final shellBg = _optMap(shell['background']);

    // 颜色提取（含顶层兼容键与组件覆盖）
    final chatComp = _optMap(components['chat']);
    final pageComp = _optMap(components['page']);
    final cardComp = _optMap(components['card']);
    final headerComp = _optMap(components['header']);

    final bgColor = OxColorParser.tryParse(
      pageComp['background'] ??
          chatComp['background'] ??
          colors['bg'] ??
          colors['background'] ??
          tokens['background'],
    );
    final bg2Color = OxColorParser.tryParse(colors['bgSecondary']);
    final surfaceColor = OxColorParser.tryParse(
      pageComp['surface'] ??
          chatComp['surface'] ??
          colors['surface'] ??
          tokens['surface'],
    );
    final inkColor = OxColorParser.tryParse(
      colors['text'] ?? colors['foreground'],
    );
    final accentColor = OxColorParser.tryParse(
      pageComp['accent'] ??
          chatComp['accent'] ??
          colors['accent'] ??
          tokens['accent'],
    );
    final bubbleInColor = OxColorParser.tryParse(
      _optMap(components['bubble.in'])['background'] ?? colors['bubbleIn'],
    );
    final bubbleOutColor = OxColorParser.tryParse(
      _optMap(components['bubble.out'])['background'] ?? colors['bubbleOut'],
    );
    final borderColor = OxColorParser.tryParse(
      colors['border'] ?? colors['borderColor'],
    );

    // 圆角提取
    final rawRadius =
        chatComp['radius'] ??
        headerComp['radius'] ??
        _extractRadiusValue(radius['lg']) ??
        _extractRadiusValue(radius['md']) ??
        tokens['radius'];
    final parsedRadius = _tryDouble(rawRadius)?.clamp(0.0, 32.0);

    // 间距密度提取
    final parsedSpaceScale =
        _tryDouble(space['scale']) ??
        (_tryDouble(space['3']) != null
            ? (_tryDouble(space['3'])! / 12.0)
            : null);

    // 描边宽度提取
    final parsedBorderWidth = _tryDouble(
      cardComp['borderWidth'] ??
          chatComp['borderWidth'] ??
          headerComp['borderWidth'] ??
          tokens['borderWidth'],
    )?.clamp(0.0, 4.0);

    // 排版提取
    final rawScale =
        _tryDouble(typeBody['scale']) ??
        (_tryDouble(typeBody['size'] ?? tokens['bodySize']) != null
            ? (_tryDouble(typeBody['size'] ?? tokens['bodySize'])! / 15.0)
            : null);
    final rawLineHeight = _tryDouble(
      typeBody['lineHeight'] ??
          typeBody['lineHeightCjk'] ??
          tokens['lineHeight'],
    );
    final rawWeight = _tryDouble(typeBody['weight'])?.round();
    final rawUiFamily = _nonEmptyStr(typeBody['family']);
    final rawMonoFamily = _nonEmptyStr(typeCode['family']);

    String? normalizedUiFamily;
    if (rawUiFamily != null) {
      normalizedUiFamily = _normalizeUiFamilyLabel(rawUiFamily);
    }
    String? normalizedMonoFamily;
    if (rawMonoFamily != null) {
      normalizedMonoFamily = _normalizeMonoFamilyLabel(rawMonoFamily);
    }

    final rawFontPath = _nonEmptyStr(shell['fontPath']);
    final validFontPath =
        rawFontPath != null &&
            OxSkinAssetAuditor.checkFontFile(
              rawFontPath,
              isCodeFont: false,
            ).available
        ? rawFontPath
        : null;

    final rawCodeFontPath = _nonEmptyStr(shell['codeFontPath']);
    final validCodeFontPath =
        rawCodeFontPath != null &&
            OxSkinAssetAuditor.checkFontFile(
              rawCodeFontPath,
              isCodeFont: true,
            ).available
        ? rawCodeFontPath
        : null;

    // 壁纸与背景强度提取
    final rawPreset = _nonEmptyStr(shellBg['preset']);
    String? normalizedPreset;
    if (rawPreset != null) {
      normalizedPreset =
          _legacyWallpaperPresetMap[rawPreset] ??
          (OxSkinAssetAuditor.checkWallpaperPreset(rawPreset) == null
              ? rawPreset
              : '纸张纹理');
    }
    final rawImage = _nonEmptyStr(shellBg['image']);
    final validWallpaperPath =
        rawImage != null &&
            OxSkinAssetAuditor.checkWallpaperFile(rawImage).available
        ? rawImage
        : null;

    final rawCrop = _nonEmptyStr(shellBg['crop']);
    final parsedCrop = rawCrop == null
        ? null
        : OxWallpaperCropMode.values.firstWhere(
            (m) => m.name == rawCrop,
            orElse: () => seed.wallpaperCrop,
          );
    final rawPageOverride = _nonEmptyStr(shellBg['pageOverride']);
    final parsedBlur = _tryDouble(shellBg['blur'])?.clamp(0.0, 40.0);
    final parsedDim = _tryDouble(shellBg['dim'])?.clamp(0.0, 1.0);
    final parsedIntensity = _tryDouble(
      shellBg['intensity'] ??
          (shellBg['alpha'] != null
              ? (_tryDouble(shellBg['alpha'])! / 255.0)
              : null),
    )?.clamp(0.0, 1.0);

    // 材质与动效提取
    final rawTier = _nonEmptyStr(material['glassTier']);
    final parsedTier = rawTier == null
        ? null
        : OxGlassPerformanceTier.values.firstWhere(
            (t) => t.name == rawTier,
            orElse: () => seed.glassTier,
          );
    final parsedGlassStrength = _tryDouble(material['glassStrength'])
        ?.clamp(0.0, 1.0);
    final rawShader = _nonEmptyStr(material['shader']);
    final parsedShader = rawShader == null
        ? null
        : OxShaderMaterialKind.values.firstWhere(
            (s) => s.name == rawShader,
            orElse: () => seed.shaderMaterial,
          );
    final parsedLoopSpeed = _tryDouble(material['shaderLoopSpeed'])
        ?.clamp(0.0, 4.0);

    final motionEnabled = motion['enabled'] is bool
        ? motion['enabled'] as bool
        : null;
    final reduceMotion = motion['reduceMotion'] is bool
        ? motion['reduceMotion'] as bool
        : null;
    final rawDurationMs = _tryDouble(
      _optMap(_optMap(motion['duration'])['base'])['ms'] ?? tokens['duration'],
    );
    final parsedMotionScale =
        _tryDouble(motion['scale'])?.clamp(0.5, 2.0) ??
        (rawDurationMs != null
            ? (rawDurationMs / 240.0).clamp(0.5, 2.0)
            : null);

    final mergedExtensions = OxSkinMerger.merge(
      seed.extensions,
      doc.extensions,
    );

    return seed.copyWith(
      customRadius: parsedRadius,
      customSpacingScale: parsedSpaceScale?.clamp(0.7, 1.5),
      accentHex: accentColor?.toARGB32(),
      surfaceHex: surfaceColor?.toARGB32(),
      canvasHex: bgColor?.toARGB32(),
      canvasSecondaryHex: bg2Color?.toARGB32(),
      inkHex: inkColor?.toARGB32(),
      bubbleInHex: bubbleInColor?.toARGB32(),
      bubbleOutHex: bubbleOutColor?.toARGB32(),
      borderHex: borderColor?.toARGB32(),
      borderWidth: parsedBorderWidth,
      uiFontFamily: normalizedUiFamily,
      monoFontFamily: normalizedMonoFamily,
      customFontPath: validFontPath,
      clearCustomFontPath: rawFontPath != null && validFontPath == null,
      customCodeFontPath: validCodeFontPath,
      clearCustomCodeFontPath:
          rawCodeFontPath != null && validCodeFontPath == null,
      fontScale: rawScale?.clamp(0.8, 1.5),
      lineHeight: rawLineHeight?.clamp(0.8, 2.2),
      fontWeightValue: rawWeight?.clamp(300, 700),
      wallpaperPreset: validWallpaperPath != null
          ? (normalizedPreset ?? '相册自选')
          : normalizedPreset,
      customWallpaperPath: validWallpaperPath,
      clearCustomWallpaperPath: rawImage != null && validWallpaperPath == null,
      wallpaperCrop: parsedCrop,
      wallpaperPageOverride: rawPageOverride,
      wallpaperBlur: parsedBlur,
      wallpaperDim: parsedDim,
      backgroundIntensity: parsedIntensity,
      glassTier: parsedTier,
      glassStrength: parsedGlassStrength,
      shaderMaterial: parsedShader,
      shaderLoopSpeed: parsedLoopSpeed,
      motionEnabled: motionEnabled,
      reduceMotion: reduceMotion,
      motionScale: parsedMotionScale,
      extensions: mergedExtensions,
    );
  }

  /// 将外观微调配置同步写回 `oxskin/1` 皮肤文档，完整保留扩展字段与作用域配置。
  static OxSkinDocument syncConfigToDocument(
    OxAppearanceConfig config, {
    required OxThemeVariant baseVariant,
    OxSkinDocument? baseDocument,
    String? id,
    String? name,
  }) {
    final seed = baseDocument?.copy() ?? OxSkinDocument();
    final effectiveCanvas =
        config.canvasHex ?? OxThemes.of(baseVariant).colors.canvas.toARGB32();
    final isDark =
        OxContrastAudit.relativeLuminance(Color(effectiveCanvas)) < 0.32;

    final meta = OxSkinMerger.deepCopyMap(seed.meta);
    if (id != null && id.trim().isNotEmpty) {
      meta['id'] = id.trim();
    } else if ((meta['id']?.toString() ?? '').isEmpty) {
      meta['id'] = 'custom_${baseVariant.name}';
    }
    if (name != null && name.trim().isNotEmpty) {
      meta['name'] = name.trim();
    } else if ((meta['name']?.toString() ?? '').isEmpty) {
      meta['name'] = '自定义外观方案';
    }
    meta['baseVariant'] = baseVariant.name;
    meta['mode'] = isDark ? 'dark' : 'light';

    final colors = <String, dynamic>{
      ..._optMap(seed.tokens['color']),
      'accent': OxColorParser.toHexArgb(config.accentHex),
      'surface': OxColorParser.toHexArgb(config.surfaceHex),
      'bg': OxColorParser.toHexArgb(effectiveCanvas),
      'background': OxColorParser.toHexArgb(effectiveCanvas),
      if (config.canvasSecondaryHex != null)
        'bgSecondary': OxColorParser.toHexArgb(config.canvasSecondaryHex!),
      if (config.inkHex != null) ...<String, dynamic>{
        'text': OxColorParser.toHexArgb(config.inkHex!),
        'foreground': OxColorParser.toHexArgb(config.inkHex!),
      },
      if (config.bubbleInHex != null)
        'bubbleIn': OxColorParser.toHexArgb(config.bubbleInHex!),
      if (config.bubbleOutHex != null)
        'bubbleOut': OxColorParser.toHexArgb(config.bubbleOutHex!),
      if (config.borderHex != null) ...<String, dynamic>{
        'border': OxColorParser.toHexArgb(config.borderHex!),
        'borderColor': OxColorParser.toHexArgb(config.borderHex!),
      },
    };

    final existingType = _optMap(seed.tokens['type']);
    final typeMap = <String, dynamic>{
      ...existingType,
      'body': <String, dynamic>{
        ..._optMap(existingType['body']),
        'family': config.uiFontFamily,
        'scale': config.fontScale,
        'size': (15.0 * config.fontScale * 100).round() / 100.0,
        'lineHeight': config.lineHeight,
        'weight': config.fontWeightValue,
      },
      'code': <String, dynamic>{
        ..._optMap(existingType['code']),
        'family': config.monoFontFamily,
      },
    };

    final spaceMap = <String, dynamic>{
      ..._optMap(seed.tokens['space']),
      'scale': config.customSpacingScale,
    };

    final radiusMap = <String, dynamic>{
      ..._optMap(seed.tokens['radius']),
      'lg': <String, dynamic>{'value': config.customRadius, 'unit': 'dp'},
      'md': <String, dynamic>{
        'value': (config.customRadius * 0.78).clamp(0.0, 24.0),
        'unit': 'dp',
      },
    };

    final motionMap = <String, dynamic>{
      ..._optMap(seed.tokens['motion']),
      'enabled': config.motionEnabled,
      'reduceMotion': config.reduceMotion,
      'scale': config.motionScale,
    };

    final materialMap = <String, dynamic>{
      ..._optMap(seed.tokens['material']),
      'glassTier': config.glassTier.name,
      'glassStrength': config.glassStrength,
      'shader': config.shaderMaterial.name,
      'shaderLoopSpeed': config.shaderLoopSpeed,
    };

    final tokens = <String, dynamic>{
      ...OxSkinMerger.deepCopyMap(seed.tokens),
      'color': colors,
      'type': typeMap,
      'space': spaceMap,
      'radius': radiusMap,
      'motion': motionMap,
      'material': materialMap,
    };

    final components = OxSkinMerger.deepCopyMap(seed.components);
    if (components['page'] is Map) {
      final pageMap = _optMap(components['page']);
      if (pageMap.containsKey('accent')) {
        pageMap['accent'] = OxColorParser.toHexArgb(config.accentHex);
      }
      if (pageMap.containsKey('surface')) {
        pageMap['surface'] = OxColorParser.toHexArgb(config.surfaceHex);
      }
      if (pageMap.containsKey('background')) {
        pageMap['background'] = OxColorParser.toHexArgb(effectiveCanvas);
      }
      components['page'] = pageMap;
    }
    if (components['chat'] is Map) {
      final chatMap = _optMap(components['chat']);
      if (chatMap.containsKey('accent')) {
        chatMap['accent'] = OxColorParser.toHexArgb(config.accentHex);
      }
      if (chatMap.containsKey('surface')) {
        chatMap['surface'] = OxColorParser.toHexArgb(config.surfaceHex);
      }
      if (chatMap.containsKey('background')) {
        chatMap['background'] = OxColorParser.toHexArgb(effectiveCanvas);
      }
      if (chatMap.containsKey('radius')) {
        chatMap['radius'] = config.customRadius;
      }
      components['chat'] = chatMap;
    }
    if (components['header'] is Map) {
      final headerMap = _optMap(components['header']);
      if (headerMap.containsKey('radius')) {
        headerMap['radius'] = config.customRadius;
      }
      components['header'] = headerMap;
    }
    if (config.bubbleInHex != null && components['bubble.in'] is Map) {
      final bIn = _optMap(components['bubble.in']);
      if (bIn.containsKey('background')) {
        bIn['background'] = OxColorParser.toHexArgb(config.bubbleInHex!);
        components['bubble.in'] = bIn;
      }
    }
    if (config.bubbleOutHex != null && components['bubble.out'] is Map) {
      final bOut = _optMap(components['bubble.out']);
      if (bOut.containsKey('background')) {
        bOut['background'] = OxColorParser.toHexArgb(config.bubbleOutHex!);
        components['bubble.out'] = bOut;
      }
    }
    if (config.borderWidth != null) {
      components['card'] = <String, dynamic>{
        ..._optMap(components['card']),
        'borderWidth': config.borderWidth,
      };
    }

    final shell = OxSkinMerger.deepCopyMap(seed.shell);
    if (config.customFontPath != null && config.customFontPath!.isNotEmpty) {
      shell['fontPath'] = config.customFontPath;
    } else {
      shell.remove('fontPath');
    }
    if (config.customCodeFontPath != null &&
        config.customCodeFontPath!.isNotEmpty) {
      shell['codeFontPath'] = config.customCodeFontPath;
    } else {
      shell.remove('codeFontPath');
    }

    final shellBg = <String, dynamic>{
      ..._optMap(shell['background']),
      'preset': config.wallpaperPreset,
      'crop': config.wallpaperCrop.name,
      'pageOverride': config.wallpaperPageOverride,
      'blur': config.wallpaperBlur,
      'dim': config.wallpaperDim,
      'intensity': config.backgroundIntensity,
    };
    if (config.customWallpaperPath != null &&
        config.customWallpaperPath!.isNotEmpty) {
      shellBg['image'] = config.customWallpaperPath;
      shellBg['mode'] = 'image';
    } else {
      shellBg.remove('image');
      if (shellBg['mode'] == 'image') {
        shellBg['mode'] = config.canvasSecondaryHex != null
            ? 'gradient'
            : 'solid';
      }
    }
    shell['background'] = shellBg;

    final mergedExt = OxSkinMerger.merge(seed.extensions, config.extensions);

    return seed.copyWith(
      schema: OxSkinDocument.schemaVersion,
      target: OxSkinDocument.targetOxui,
      meta: meta,
      tokens: tokens,
      components: components,
      shell: shell,
      extensions: mergedExt,
    );
  }

  /// 将外观配置与可选皮肤文档投影为真实渲染令牌 [OxThemeTokens]。
  static OxThemeTokens project(
    OxAppearanceConfig config, {
    OxThemeVariant baseVariant = OxThemeVariant.paperInk,
    OxSkinDocument? document,
    OxSkinScopeKey? scope,
    double externalFontScale = 1.0,
    bool highContrast = false,
    OxSkinFontFamilies? previewFonts,
    bool? dark,
  }) {
    final base = OxThemes.of(baseVariant, dark: dark);
    final scopedConfig = scope != null && document != null
        ? configFromDocument(
            document,
            fallbackVariant: baseVariant,
            baseConfig: config,
            scope: scope,
          )
        : config;
    final effectiveCfg = dark == null
        ? scopedConfig
        : configForBrightness(scopedConfig, baseVariant: baseVariant, dark: dark);

    final rawCanvas = effectiveCfg.canvasHex != null
        ? Color(effectiveCfg.canvasHex!)
        : base.colors.canvas;
    final intensity = effectiveCfg.backgroundIntensity.clamp(0.0, 1.0);
    final dim = effectiveCfg.wallpaperDim.clamp(0.0, 1.0);

    // 结合背景强度与暗化遮罩计算实际画布色
    final neutralAnchor = OxContrastAudit.relativeLuminance(rawCanvas) < 0.32
        ? const Color(0xFF0A0C10)
        : const Color(0xFFF6F3EB);
    final intensityCanvas =
        Color.lerp(neutralAnchor, rawCanvas, intensity) ?? rawCanvas;
    final resolvedCanvas = dim > 0.001
        ? Color.lerp(
                intensityCanvas,
                const Color(0xFF000000),
                (dim * 0.55).clamp(0.0, 0.72),
              ) ??
              intensityCanvas
        : intensityCanvas;

    final isDark = dark ?? OxContrastAudit.relativeLuminance(resolvedCanvas) < 0.32;
    final resolvedBrightness = isDark ? Brightness.dark : Brightness.light;

    final rawSurface = Color(effectiveCfg.surfaceHex);
    final surfaceAlpha = rawSurface.a < 1.0
        ? rawSurface.a
        : (effectiveCfg.glassTier == OxGlassPerformanceTier.offFallback
              ? 1.0
              : (1.0 - effectiveCfg.glassStrength * 0.14).clamp(0.76, 1.0));
    final resolvedSurface = rawSurface.withValues(alpha: surfaceAlpha);
    final compositeSurface = OxContrastAudit.alphaComposite(
      resolvedSurface,
      resolvedCanvas,
    );

    final elevatedTarget = isDark
        ? const Color(0xFFFFFFFF)
        : const Color(0xFFFFFFFF);
    final resolvedSurfaceElevated = Color.lerp(
      compositeSurface,
      elevatedTarget,
      isDark ? 0.06 : 0.45,
    )!;
    final resolvedSurfaceSubtle = (resolvedBrightness == base.brightness &&
            rawCanvas.toARGB32() == base.colors.canvas.toARGB32() &&
            rawSurface.toARGB32() == base.colors.surface.toARGB32())
        ? base.colors.surfaceSubtle
        : Color.lerp(
            resolvedCanvas,
            compositeSurface,
            0.5,
          )!;

    // 文字三级颜色：显式指定优先，否则在明暗翻转时自动保证对比度
    Color resolvedInkPrimary;
    if (effectiveCfg.inkHex != null) {
      resolvedInkPrimary = Color(effectiveCfg.inkHex!);
    } else if (resolvedBrightness != base.brightness) {
      resolvedInkPrimary = isDark
          ? const Color(0xFFF2F4F8)
          : const Color(0xFF1C1B18);
    } else {
      resolvedInkPrimary = base.colors.inkPrimary;
    }
    if (OxContrastAudit.contrastRatio(resolvedInkPrimary, compositeSurface) <
            2.6 &&
        effectiveCfg.inkHex == null) {
      resolvedInkPrimary = isDark
          ? const Color(0xFFF2F4F8)
          : const Color(0xFF1C1B18);
    }
    Color? canvasInk;
    if (document?.meta['sourceFormat'] == 'oxtheme') {
      canvasInk = _readableInk(
        resolvedInkPrimary,
        base.colors.inkPrimary,
        resolvedCanvas,
      );
      resolvedInkPrimary = _readableInk(
        resolvedInkPrimary,
        base.colors.inkPrimary,
        compositeSurface,
      );
    }

    final bool sameBaseSurface = resolvedBrightness == base.brightness &&
        rawCanvas.toARGB32() == base.colors.canvas.toARGB32() &&
        rawSurface.toARGB32() == base.colors.surface.toARGB32() &&
        resolvedInkPrimary.toARGB32() == base.colors.inkPrimary.toARGB32();

    Color ensureInkContrast(Color candidate, double minRatio) {
      var cur = candidate;
      for (final step in const <double>[0.0, 0.20, 0.38, 0.56, 0.74, 0.90, 1.0]) {
        final test = Color.lerp(candidate, resolvedInkPrimary, step)!;
        final crSurf = OxContrastAudit.contrastRatio(test, compositeSurface);
        final crCanv = OxContrastAudit.contrastRatio(test, resolvedCanvas);
        if (crSurf >= minRatio && crCanv >= minRatio) {
          cur = test;
          break;
        }
        cur = test;
      }
      return cur;
    }

    final resolvedInkSecondary = sameBaseSurface
        ? ensureInkContrast(base.colors.inkSecondary, 5.5)
        : ensureInkContrast(
            Color.lerp(
              resolvedInkPrimary,
              compositeSurface,
              isDark ? 0.24 : 0.28,
            )!,
            5.5,
          );
    final resolvedInkMuted = sameBaseSurface
        ? ensureInkContrast(base.colors.inkMuted, 4.6)
        : ensureInkContrast(
            Color.lerp(
              resolvedInkPrimary,
              compositeSurface,
              isDark ? 0.34 : 0.38,
            )!,
            4.6,
          );

    // 强调色与关联角色
    final resolvedAccent = Color(effectiveCfg.accentHex);
    const lightOn = Color(0xFFFDFBF7);
    const darkOn = Color(0xFF0B1017);
    final resolvedAccentOn =
        OxContrastAudit.contrastRatio(lightOn, resolvedAccent) >=
            OxContrastAudit.contrastRatio(darkOn, resolvedAccent)
        ? lightOn
        : darkOn;
    final resolvedAccentSoft = resolvedAccent.withValues(
      alpha: isDark ? 0.18 : 0.14,
    );
    final resolvedSelectionBg = resolvedAccent.withValues(
      alpha: isDark ? 0.22 : 0.16,
    );

    final resolvedReadingSurface = effectiveCfg.bubbleInHex != null
        ? Color(effectiveCfg.bubbleInHex!)
        : compositeSurface;

    final resolvedBorder = effectiveCfg.borderHex != null
        ? Color(effectiveCfg.borderHex!)
        : (resolvedBrightness == base.brightness
              ? base.colors.border
              : resolvedInkPrimary.withValues(alpha: isDark ? 0.14 : 0.16));
    final resolvedBorderStrong = effectiveCfg.borderHex != null
        ? Color.lerp(Color(effectiveCfg.borderHex!), resolvedInkPrimary, 0.28)!
        : (resolvedBrightness == base.brightness
              ? base.colors.borderStrong
              : resolvedInkPrimary.withValues(alpha: isDark ? 0.42 : 0.48));

    // 状态色可选覆盖（若皮肤文档明确声明）
    Color? docDanger;
    Color? docWarning;
    Color? docSuccess;
    if (document != null && identical(effectiveCfg, scopedConfig)) {
      final docColors = _optMap(document.tokens['color']);
      docDanger = OxColorParser.tryParse(docColors['error']);
      docWarning = OxColorParser.tryParse(docColors['warning']);
      docSuccess = OxColorParser.tryParse(docColors['success']);
    }

    final resolvedSurfaceTinted = sameBaseSurface
        ? base.colors.surfaceTinted
        : (isDark
            ? resolvedAccent.withValues(alpha: 0.16)
            : Color.lerp(compositeSurface, resolvedAccent, 0.08)!);
    final resolvedSurfaceMuted = sameBaseSurface
        ? base.colors.surfaceMuted
        : Color.lerp(
            resolvedCanvas,
            resolvedInkPrimary,
            isDark ? 0.10 : 0.06,
          )!;
    final resolvedBorderSubtle = isDark
        ? resolvedInkPrimary.withValues(alpha: 0.09)
        : resolvedInkPrimary.withValues(alpha: 0.10);
    Color resolvedAccentInk;
    if (isDark) {
      if (resolvedAccent.toARGB32() == base.colors.accent.toARGB32() &&
          base.brightness == Brightness.dark) {
        resolvedAccentInk = base.colors.accentInk;
      } else {
        var lifted = resolvedAccent;
        for (final blend in const <double>[0.0, 0.22, 0.38, 0.54, 0.68]) {
          final cand = Color.lerp(resolvedAccent, const Color(0xFFFFFFFF), blend)!;
          if (OxContrastAudit.contrastRatio(cand, compositeSurface) >= 5.2) {
            lifted = cand;
            break;
          }
          lifted = cand;
        }
        resolvedAccentInk = lifted;
      }
    } else {
      resolvedAccentInk =
          Color.lerp(resolvedAccent, resolvedInkPrimary, 0.25) ??
              resolvedAccent;
    }
    final resolvedOverlay = (isDark
            ? const Color(0xFF05070B)
            : const Color(0xFF18130E))
        .withValues(alpha: (0.36 + dim * 0.44).clamp(0.28, 0.80));
    final resolvedRailSurface = Color.lerp(
      resolvedCanvas,
      resolvedBorder,
      isDark ? 0.18 : 0.34,
    )!;
    final resolvedRailDivider = resolvedBorderStrong.withValues(alpha: 0.45);
    final resolvedControlTrack = resolvedInkPrimary.withValues(
      alpha: isDark ? 0.22 : 0.16,
    );
    final resolvedRimHighlight = isDark
        ? const Color(0x26FFFFFF)
        : const Color(0xC8FFFFFF);
    final resolvedShadow = isDark
        ? const Color(0x2E000000)
        : const Color(0x162A2118);

    final projectedColors = base.colors.copyWith(
      canvas: resolvedCanvas,
      surface: resolvedSurface,
      surfaceElevated: resolvedSurfaceElevated,
      surfaceSubtle: resolvedSurfaceSubtle,
      inkPrimary: resolvedInkPrimary,
      canvasInk: canvasInk,
      inkSecondary: resolvedInkSecondary,
      inkMuted: resolvedInkMuted,
      accent: resolvedAccent,
      accentOn: resolvedAccentOn,
      accentSoft: resolvedAccentSoft,
      border: resolvedBorder,
      borderStrong: resolvedBorderStrong,
      danger: docDanger,
      warning: docWarning,
      success: docSuccess,
      glassTint: compositeSurface.withValues(
        alpha: (1.0 - effectiveCfg.glassStrength * 0.25).clamp(0.68, 0.96),
      ),
      glassFallback: compositeSurface,
      glassBorder: resolvedBorder,
      readingSurface: resolvedReadingSurface,
      actionSurface: compositeSurface.withValues(alpha: 0.92),
      focusRing: resolvedAccent,
      selectionBg: resolvedSelectionBg,
      surfaceOverlay: resolvedOverlay,
      surfaceTinted: resolvedSurfaceTinted,
      surfaceMuted: resolvedSurfaceMuted,
      borderSubtle: resolvedBorderSubtle,
      accentInk: resolvedAccentInk,
      controlTrack: resolvedControlTrack,
      rimHighlight: resolvedRimHighlight,
      shadowColor: resolvedShadow,
      railSurface: resolvedRailSurface,
      railDivider: resolvedRailDivider,
    );

    final projectedTypography = projectTypography(
      base.typography,
      effectiveCfg,
      baseVariant: baseVariant,
      colors: projectedColors,
      externalFontScale: externalFontScale,
      previewFonts: previewFonts,
    );

    // 间距、圆角、组件描边、材质参数与动效投影
    final projectedSpacing = base.spacing.scaled(
      effectiveCfg.customSpacingScale,
    );
    final projectedRadius = base.radius.withCardRadius(
      effectiveCfg.customRadius,
    );
    final effectiveBorderWidth =
        effectiveCfg.borderWidth ?? base.glass.borderWidth;
    final projectedComponents = base.components.copyWith(
      borderThin: effectiveBorderWidth,
    );
    final effectiveBlur =
        effectiveCfg.glassTier == OxGlassPerformanceTier.offFallback
        ? 0.0
        : (effectiveCfg.wallpaperBlur * effectiveCfg.glassStrength).clamp(
            0.0,
            40.0,
          );
    final projectedGlass = base.glass.copyWith(
      blurSigma: effectiveBlur,
      borderWidth: effectiveBorderWidth,
      defaultBackgroundIntensity: intensity,
      overlayScrimOpacity: (0.36 + dim * 0.44).clamp(0.2, 0.88),
    );
    final projectedMotion = base.motion.withMotionOverrides(
      enabled: effectiveCfg.motionEnabled,
      reduceMotion: effectiveCfg.reduceMotion,
      durationScale: effectiveCfg.motionScale,
    );

    final secondaryCanvas = effectiveCfg.canvasSecondaryHex != null
        ? Color.lerp(
                neutralAnchor,
                Color(effectiveCfg.canvasSecondaryHex!),
                intensity,
              ) ??
              Color(effectiveCfg.canvasSecondaryHex!)
        : Color.lerp(
            resolvedCanvas,
            isDark ? const Color(0xFF161A24) : const Color(0xFFEAE2D3),
            0.35,
          )!;
    final shellBg = _optMap(document?.shell['background']);
    final legacyGradientIndex = _tryDouble(shellBg['gradientIndex'])?.round();
    final (gradientStart, gradientEnd) = switch (legacyGradientIndex) {
      1 => (Alignment.centerLeft, Alignment.centerRight),
      2 => (Alignment.topLeft, Alignment.bottomRight),
      _ => (Alignment.topCenter, Alignment.bottomCenter),
    };
    final legacySolid = legacyGradientIndex != null && shellBg['mode'] == 'solid';
    final legacyGradient = legacyGradientIndex != null && shellBg['mode'] == 'gradient';
    final projectedGradient = legacySolid || legacyGradient
        ? LinearGradient(
            begin: gradientStart,
            end: gradientEnd,
            colors: [resolvedCanvas, legacySolid ? resolvedCanvas : secondaryCanvas],
          )
        : LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: <Color>[
        Color.lerp(
          resolvedCanvas,
          isDark ? const Color(0xFF05070B) : const Color(0xFFFAF7F0),
          0.25,
        )!,
        resolvedCanvas,
        secondaryCanvas,
      ],
      stops: const <double>[0.0, 0.58, 1.0],
    );

    final projected = base.copyWith(
      brightness: resolvedBrightness,
      colors: projectedColors,
      typography: projectedTypography,
      spacing: projectedSpacing,
      radius: projectedRadius,
      glass: projectedGlass,
      components: projectedComponents,
      motion: projectedMotion,
      canvasGradient: projectedGradient,
    );

    if (!highContrast) return projected;
    return projected.withAccessibility(fontScale: 1.0, highContrast: true);
  }

  /// 另一明暗模式继承当前版式与材质，使用对应主题的语义色。
  static OxAppearanceConfig configForBrightness(
    OxAppearanceConfig config, {
    required OxThemeVariant baseVariant,
    required bool dark,
  }) {
    final originalBase = OxThemes.of(baseVariant);
    final canvas = Color(config.canvasHex ?? originalBase.colors.canvas.toARGB32());
    final savedDark = OxContrastAudit.relativeLuminance(canvas) < 0.32;
    if (savedDark == dark) return config;
    final colors = OxThemes.of(baseVariant, dark: dark).colors;
    final originalAccent = OxThemes.of(baseVariant, dark: savedDark)
        .colors.accent.toARGB32();
    return config.copyWith(
      accentHex: config.accentHex == originalAccent
          ? colors.accent.toARGB32()
          : config.accentHex,
      surfaceHex: colors.surface.toARGB32(),
      canvasHex: colors.canvas.toARGB32(),
      clearCanvasSecondaryHex: true,
      inkHex: colors.inkPrimary.toARGB32(),
      bubbleInHex: colors.readingSurface.toARGB32(),
      clearBubbleOutHex: true,
      borderHex: colors.border.toARGB32(),
    );
  }

  static bool hasCustomCanvas(OxAppearanceConfig config, OxThemeVariant variant) {
    final canvas = config.canvasHex;
    return canvas != null &&
        canvas != OxThemes.of(variant, dark: false).colors.canvas.toARGB32() &&
        canvas != OxThemes.of(variant, dark: true).colors.canvas.toARGB32();
  }

  static OxTypographyTokens projectTypography(
    OxTypographyTokens base,
    OxAppearanceConfig config, {
    required OxThemeVariant baseVariant,
    required OxColorTokens colors,
    double externalFontScale = 1.0,
    OxSkinFontFamilies? previewFonts,
  }) {
    final (uiFamily, uiFallback) = _resolveUiFontStack(
      config.uiFontFamily,
      baseVariant,
    );
    final (monoFamily, monoFallback) = _resolveMonoFontStack(config.monoFontFamily);
    return base.withAppearance(
      uiFamily:
          previewFonts?.chat ?? OxSkinFont.familyAtPath(config.customFontPath) ?? uiFamily,
      uiFallback: uiFallback,
      monoFamily:
          previewFonts?.code ?? OxSkinFont.familyAtPath(config.customCodeFontPath) ?? monoFamily,
      monoFallback: monoFallback,
      fontScale: (config.fontScale * externalFontScale).clamp(0.75, 1.65),
      bodyLineHeight: config.lineHeight,
      bodyFontWeight: _resolveFontWeight(config.fontWeightValue),
      inkPrimary: colors.inkPrimary,
      inkSecondary: colors.inkSecondary,
      inkMuted: colors.inkMuted,
      monoColor: baseVariant == OxThemeVariant.terminalMono
          ? colors.accent
          : colors.inkPrimary,
    );
  }

  static (String, List<String>) _resolveUiFontStack(
    String rawFamily,
    OxThemeVariant baseVariant,
  ) {
    final trimmed = rawFamily.trim();
    if (trimmed.isEmpty || trimmed == 'System' || trimmed == 'sans') {
      if (baseVariant == OxThemeVariant.terminalMono) {
        return (monoFontFamily, monoFallback);
      }
      return (uiFontFamily, cjkFontFallback);
    }
    if (trimmed == paperFontFamily || trimmed == 'serif') {
      return (paperFontFamily, serifCjkFallback);
    }
    if (trimmed == 'Cormorant Garamond') {
      return (trimmed, serifCjkFallback);
    }
    if (trimmed == 'Noto Sans SC') {
      return ('Noto Sans SC', cjkFontFallback);
    }
    if (trimmed == 'monospace' || trimmed == 'mono') {
      return (monoFontFamily, monoFallback);
    }
    if (OxSkinAssetAuditor.checkUiFontFamily(trimmed) == null) {
      return (trimmed, cjkFontFallback);
    }
    return (uiFontFamily, cjkFontFallback);
  }

  static (String, List<String>) _resolveMonoFontStack(String rawFamily) {
    final trimmed = rawFamily.trim();
    if (trimmed.isEmpty || trimmed == 'mono' || trimmed == 'monospace') {
      return ('monospace', monoFallback);
    }
    if (OxSkinAssetAuditor.checkMonoFontFamily(trimmed) == null) {
      return (trimmed, monoFallback);
    }
    return (monoFontFamily, monoFallback);
  }

  static FontWeight _resolveFontWeight(int weight) {
    if (weight >= 700) return FontWeight.w700;
    if (weight >= 600) return FontWeight.w600;
    if (weight >= 500) return FontWeight.w500;
    if (weight <= 300) return FontWeight.w300;
    return FontWeight.w400;
  }

  static String _normalizeUiFamilyLabel(String raw) {
    switch (raw.trim()) {
      case 'sans':
      case 'IBM Plex Sans':
      case 'System':
        return 'System';
      case 'serif':
      case paperFontFamily:
        return paperFontFamily;
      case 'Noto Sans SC':
        return 'Noto Sans SC';
      case 'mono':
      case 'monospace':
        return 'monospace';
      default:
        return OxSkinAssetAuditor.checkUiFontFamily(raw) == null
            ? raw.trim()
            : 'System';
    }
  }

  static String _normalizeMonoFamilyLabel(String raw) {
    switch (raw.trim()) {
      case 'mono':
      case 'monospace':
        return 'monospace';
      case 'JetBrains Mono':
        return 'JetBrains Mono';
      case 'Fira Code':
        return 'Fira Code';
      case 'IBM Plex Mono':
        return 'IBM Plex Mono';
      default:
        return OxSkinAssetAuditor.checkMonoFontFamily(raw) == null
            ? raw.trim()
            : 'IBM Plex Mono';
    }
  }

  static bool _inferDarkMode(
    OxSkinDocument doc,
    Map<String, dynamic> rawTokens,
    OxThemeVariant variant,
  ) {
    final mode = doc.meta['mode']?.toString().toLowerCase();
    if (mode == 'dark') return true;
    if (mode == 'light') return false;
    final colors = _optMap(rawTokens['color']);
    final bg = OxColorParser.tryParse(colors['bg'] ?? colors['background']);
    if (bg != null) {
      return OxContrastAudit.relativeLuminance(bg) < 0.32;
    }
    return OxThemes.of(variant).brightness == Brightness.dark;
  }

  static Object? _extractRadiusValue(Object? raw) {
    if (raw is Map) return raw['value'];
    return raw;
  }

  static double? _tryDouble(Object? raw) {
    if (raw is num) return raw.toDouble();
    if (raw is String) return double.tryParse(raw.trim());
    return null;
  }

  static String? _nonEmptyStr(Object? raw) {
    if (raw is String && raw.trim().isNotEmpty) return raw.trim();
    return null;
  }

  static Map<String, dynamic> _optMap(Object? raw) {
    if (raw is Map) {
      return <String, dynamic>{
        for (final e in raw.entries) e.key.toString(): e.value,
      };
    }
    return <String, dynamic>{};
  }
}
