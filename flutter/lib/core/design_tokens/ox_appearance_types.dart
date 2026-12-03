import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:ox_motion/ox_motion.dart' show OxMotionConfig;

import 'ox_skin_document.dart';
import 'ox_themes.dart';

enum OxGlassPerformanceTier { highLive, balancedStatic, offFallback }

enum OxShaderMaterialKind {
  none,
  meshGradient,
  filmGrain,
  ditherMatrix,
  liquidMetal,
}

enum OxWallpaperCropMode { center, topFocus, fullFit }

@immutable
class OxAppearancePreset {
  const OxAppearancePreset({
    required this.id,
    required this.name,
    required this.isBuiltin,
    required this.config,
    this.baseVariant = OxThemeVariant.paperInk,
    this.document,
  });

  final String id;
  final String name;
  final bool isBuiltin;
  final OxAppearanceConfig config;
  final OxThemeVariant baseVariant;
  final OxSkinDocument? document;

  OxAppearancePreset copyWith({
    String? id,
    String? name,
    bool? isBuiltin,
    OxAppearanceConfig? config,
    OxThemeVariant? baseVariant,
    OxSkinDocument? document,
  }) {
    return OxAppearancePreset(
      id: id ?? this.id,
      name: name ?? this.name,
      isBuiltin: isBuiltin ?? this.isBuiltin,
      config: config ?? this.config,
      baseVariant: baseVariant ?? this.baseVariant,
      document: document ?? this.document,
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'id': id,
      'name': name,
      'isBuiltin': isBuiltin,
      'baseVariant': baseVariant.name,
      'config': config.toJson(),
      if (document != null) 'document': document!.toJson(),
    };
  }

  factory OxAppearancePreset.fromJson(Map<String, dynamic> json) {
    final variantName = json['baseVariant']?.toString() ?? '';
    final variant = OxThemeVariant.values.firstWhere(
      (v) => v.name == variantName,
      orElse: () => OxThemeVariant.paperInk,
    );
    final rawConfig = json['config'];
    final config = rawConfig is Map
        ? OxAppearanceConfig.fromJson(<String, dynamic>{
            for (final e in rawConfig.entries) e.key.toString(): e.value,
          })
        : OxAppearanceConfig.forVariant(variant);
    final rawDoc = json['document'];
    final doc = rawDoc is Map
        ? OxSkinDocument.fromJson(<String, dynamic>{
            for (final e in rawDoc.entries) e.key.toString(): e.value,
          })
        : null;
    return OxAppearancePreset(
      id: json['id']?.toString() ?? 'preset_custom',
      name: json['name']?.toString() ?? '自定义预设',
      isBuiltin: json['isBuiltin'] == true,
      baseVariant: variant,
      config: config,
      document: doc,
    );
  }
}

@immutable
class OxAppearanceConfig {
  static const minFontScale = 0.85;
  static const maxFontScale = 1.35;
  static const minBodyLineHeight = 0.8;
  static const maxBodyLineHeight = 2.2;

  static double normalizeFontScale(double value) =>
      value.isFinite ? value.clamp(minFontScale, maxFontScale) : 1.0;

  static double normalizeBodyLineHeight(double value) =>
      value.clamp(minBodyLineHeight, maxBodyLineHeight).toDouble();

  const OxAppearanceConfig({
    this.customRadius = 12.0,
    this.customSpacingScale = 1.0,
    this.accentHex = 0xFF9E3B24,
    this.surfaceHex = 0xFFFDFBF7,
    this.canvasHex,
    this.canvasSecondaryHex,
    this.inkHex,
    this.bubbleInHex,
    this.bubbleOutHex,
    this.borderHex,
    this.borderWidth,
    this.uiFontFamily = 'System',
    this.monoFontFamily = 'JetBrains Mono',
    this.customFontPath,
    this.customCodeFontPath,
    this.fontScale = 1.0,
    this.lineHeight = 1.45,
    this.fontWeightValue = 400,
    this.wallpaperPreset = '纸张纹理',
    this.customWallpaperPath,
    this.wallpaperCrop = OxWallpaperCropMode.center,
    this.wallpaperPageOverride = '仅首页与对话',
    this.wallpaperBlur = 16.0,
    this.wallpaperDim = 0.20,
    this.backgroundIntensity = 1.0,
    this.glassTier = OxGlassPerformanceTier.highLive,
    this.glassStrength = 0.85,
    this.shaderMaterial = OxShaderMaterialKind.meshGradient,
    this.shaderLoopSpeed = 1.0,
    this.motionEnabled = true,
    this.reduceMotion = false,
    this.motionScale = 1.0,
    this.extensions = const <String, dynamic>{},
  });

  /// 从内置主题变体生成对齐默认令牌的外观配置。
  factory OxAppearanceConfig.forVariant(
    OxThemeVariant variant, {
    double fontScale = 1.0,
    bool? dark,
  }) {
    final base = OxThemes.of(variant, dark: dark);
    final wallpaper = switch (variant) {
      OxThemeVariant.paperInk => '纸张纹理',
      OxThemeVariant.obsidianGlass => '深色渐变',
      OxThemeVariant.terminalMono => '纯色无图',
      OxThemeVariant.orreryAstral => '纸张纹理',
    };
    return OxAppearanceConfig(
      customRadius: base.radius.lg,
      customSpacingScale: 1.0,
      accentHex: base.colors.accent.toARGB32(),
      surfaceHex: base.colors.surface.toARGB32(),
      canvasHex: base.colors.canvas.toARGB32(),
      inkHex: base.colors.inkPrimary.toARGB32(),
      bubbleInHex: base.colors.readingSurface.toARGB32(),
      borderHex: base.colors.border.toARGB32(),
      borderWidth: base.glass.borderWidth,
      uiFontFamily: switch (variant) {
        OxThemeVariant.paperInk => paperFontFamily,
        OxThemeVariant.terminalMono => 'monospace',
        _ => 'System',
      },
      fontScale: normalizeFontScale(fontScale),
      lineHeight: base.typography.body.height ?? 1.6,
      fontWeightValue: 400,
      wallpaperPreset: wallpaper,
      wallpaperBlur: base.glass.blurSigma,
      wallpaperDim: (variant == OxThemeVariant.paperInk ||
              variant == OxThemeVariant.orreryAstral)
          ? 0.12
          : 0.24,
      backgroundIntensity: 1.0,
      glassTier: variant == OxThemeVariant.terminalMono
          ? OxGlassPerformanceTier.offFallback
          : OxGlassPerformanceTier.highLive,
      glassStrength: variant == OxThemeVariant.terminalMono ? 0.0 : 0.85,
      shaderMaterial: variant == OxThemeVariant.terminalMono
          ? OxShaderMaterialKind.none
          : OxShaderMaterialKind.meshGradient,
    );
  }

  final double customRadius;
  final double customSpacingScale;
  final int accentHex;
  final int surfaceHex;
  final int? canvasHex;
  final int? canvasSecondaryHex;
  final int? inkHex;
  final int? bubbleInHex;
  final int? bubbleOutHex;
  final int? borderHex;
  final double? borderWidth;
  final String uiFontFamily;
  final String monoFontFamily;
  final String? customFontPath;
  final String? customCodeFontPath;
  final double fontScale;
  final double lineHeight;
  final int fontWeightValue;
  final String wallpaperPreset;
  final String? customWallpaperPath;
  final OxWallpaperCropMode wallpaperCrop;
  final String wallpaperPageOverride;
  final double wallpaperBlur;
  final double wallpaperDim;
  final double backgroundIntensity;
  final OxGlassPerformanceTier glassTier;
  final double glassStrength;
  final OxShaderMaterialKind shaderMaterial;
  final double shaderLoopSpeed;
  final bool motionEnabled;
  final bool reduceMotion;
  final double motionScale;
  final Map<String, dynamic> extensions;

  OxMotionConfig motionConfig({bool hapticsEnabled = true}) => OxMotionConfig(
    enabled: motionEnabled,
    reduceMotion: reduceMotion,
    durationScale: motionScale,
    hapticsEnabled: hapticsEnabled,
  );

  OxAppearanceConfig withMotion(OxMotionConfig motion) => copyWith(
    motionEnabled: motion.enabled,
    reduceMotion: motion.reduceMotion,
    motionScale: motion.durationScale,
  );

  OxAppearanceConfig copyWith({
    double? customRadius,
    double? customSpacingScale,
    int? accentHex,
    int? surfaceHex,
    int? canvasHex,
    bool clearCanvasHex = false,
    int? canvasSecondaryHex,
    bool clearCanvasSecondaryHex = false,
    int? inkHex,
    bool clearInkHex = false,
    int? bubbleInHex,
    bool clearBubbleInHex = false,
    int? bubbleOutHex,
    bool clearBubbleOutHex = false,
    int? borderHex,
    bool clearBorderHex = false,
    double? borderWidth,
    bool clearBorderWidth = false,
    String? uiFontFamily,
    String? monoFontFamily,
    String? customFontPath,
    bool clearCustomFontPath = false,
    String? customCodeFontPath,
    bool clearCustomCodeFontPath = false,
    double? fontScale,
    double? lineHeight,
    int? fontWeightValue,
    String? wallpaperPreset,
    String? customWallpaperPath,
    bool clearCustomWallpaperPath = false,
    OxWallpaperCropMode? wallpaperCrop,
    String? wallpaperPageOverride,
    double? wallpaperBlur,
    double? wallpaperDim,
    double? backgroundIntensity,
    OxGlassPerformanceTier? glassTier,
    double? glassStrength,
    OxShaderMaterialKind? shaderMaterial,
    double? shaderLoopSpeed,
    bool? motionEnabled,
    bool? reduceMotion,
    double? motionScale,
    Map<String, dynamic>? extensions,
  }) {
    return OxAppearanceConfig(
      customRadius: customRadius ?? this.customRadius,
      customSpacingScale: customSpacingScale ?? this.customSpacingScale,
      accentHex: accentHex ?? this.accentHex,
      surfaceHex: surfaceHex ?? this.surfaceHex,
      canvasHex: clearCanvasHex ? null : (canvasHex ?? this.canvasHex),
      canvasSecondaryHex: clearCanvasSecondaryHex
          ? null
          : (canvasSecondaryHex ?? this.canvasSecondaryHex),
      inkHex: clearInkHex ? null : (inkHex ?? this.inkHex),
      bubbleInHex: clearBubbleInHex ? null : (bubbleInHex ?? this.bubbleInHex),
      bubbleOutHex: clearBubbleOutHex
          ? null
          : (bubbleOutHex ?? this.bubbleOutHex),
      borderHex: clearBorderHex ? null : (borderHex ?? this.borderHex),
      borderWidth: clearBorderWidth ? null : (borderWidth ?? this.borderWidth),
      uiFontFamily: uiFontFamily ?? this.uiFontFamily,
      monoFontFamily: monoFontFamily ?? this.monoFontFamily,
      customFontPath: clearCustomFontPath
          ? null
          : (customFontPath ?? this.customFontPath),
      customCodeFontPath: clearCustomCodeFontPath
          ? null
          : (customCodeFontPath ?? this.customCodeFontPath),
      fontScale: normalizeFontScale(fontScale ?? this.fontScale),
      lineHeight: lineHeight ?? this.lineHeight,
      fontWeightValue: fontWeightValue ?? this.fontWeightValue,
      wallpaperPreset: wallpaperPreset ?? this.wallpaperPreset,
      customWallpaperPath: clearCustomWallpaperPath
          ? null
          : (customWallpaperPath ?? this.customWallpaperPath),
      wallpaperCrop: wallpaperCrop ?? this.wallpaperCrop,
      wallpaperPageOverride:
          wallpaperPageOverride ?? this.wallpaperPageOverride,
      wallpaperBlur: wallpaperBlur ?? this.wallpaperBlur,
      wallpaperDim: wallpaperDim ?? this.wallpaperDim,
      backgroundIntensity: backgroundIntensity ?? this.backgroundIntensity,
      glassTier: glassTier ?? this.glassTier,
      glassStrength: glassStrength ?? this.glassStrength,
      shaderMaterial: shaderMaterial ?? this.shaderMaterial,
      shaderLoopSpeed: shaderLoopSpeed ?? this.shaderLoopSpeed,
      motionEnabled: motionEnabled ?? this.motionEnabled,
      reduceMotion: reduceMotion ?? this.reduceMotion,
      motionScale: motionScale ?? this.motionScale,
      extensions: extensions == null
          ? this.extensions
          : Map<String, dynamic>.unmodifiable(
              OxSkinMerger.deepCopyMap(extensions),
            ),
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'radius': customRadius,
      'spacingScale': customSpacingScale,
      'accentHex': OxColorParser.toHexArgb(accentHex),
      'surfaceHex': OxColorParser.toHexArgb(surfaceHex),
      if (canvasHex != null) 'canvasHex': OxColorParser.toHexArgb(canvasHex!),
      if (canvasSecondaryHex != null)
        'canvasSecondaryHex': OxColorParser.toHexArgb(canvasSecondaryHex!),
      if (inkHex != null) 'inkHex': OxColorParser.toHexArgb(inkHex!),
      if (bubbleInHex != null)
        'bubbleInHex': OxColorParser.toHexArgb(bubbleInHex!),
      if (bubbleOutHex != null)
        'bubbleOutHex': OxColorParser.toHexArgb(bubbleOutHex!),
      if (borderHex != null) 'borderHex': OxColorParser.toHexArgb(borderHex!),
      if (borderWidth != null) 'borderWidth': borderWidth,
      'uiFont': uiFontFamily,
      'monoFont': monoFontFamily,
      if (customFontPath != null && customFontPath!.isNotEmpty)
        'fontPath': customFontPath,
      if (customCodeFontPath != null && customCodeFontPath!.isNotEmpty)
        'codeFontPath': customCodeFontPath,
      'fontScale': fontScale,
      'lineHeight': lineHeight,
      'fontWeight': fontWeightValue,
      'wallpaper': wallpaperPreset,
      if (customWallpaperPath != null && customWallpaperPath!.isNotEmpty)
        'customWallpaperPath': customWallpaperPath,
      'crop': wallpaperCrop.name,
      'wallpaperPageOverride': wallpaperPageOverride,
      'wallpaperBlur': wallpaperBlur,
      'wallpaperDim': wallpaperDim,
      'backgroundIntensity': backgroundIntensity,
      'glassTier': glassTier.name,
      'glassStrength': glassStrength,
      'shader': shaderMaterial.name,
      'shaderLoopSpeed': shaderLoopSpeed,
      'motionEnabled': motionEnabled,
      'reduceMotion': reduceMotion,
      'motionScale': motionScale,
      if (extensions.isNotEmpty)
        'extensions': OxSkinMerger.deepCopyMap(extensions),
    };
  }

  factory OxAppearanceConfig.fromJson(Map<String, dynamic> json) {
    const defaults = OxAppearanceConfig();
    final cropName = json['crop']?.toString() ?? '';
    final tierName = json['glassTier']?.toString() ?? '';
    final shaderName = json['shader']?.toString() ?? '';
    final rawExt = json['extensions'];
    final motionScale = _numDouble(json['motionScale'], defaults.motionScale);
    final parsedExt = rawExt is Map
        ? <String, dynamic>{
            for (final e in rawExt.entries) e.key.toString(): e.value,
          }
        : const <String, dynamic>{};

    return OxAppearanceConfig(
      customRadius: _numDouble(
        json['radius'] ?? json['customRadius'],
        defaults.customRadius,
      ).clamp(0.0, 32.0),
      customSpacingScale: _numDouble(
        json['spacingScale'] ?? json['customSpacingScale'],
        defaults.customSpacingScale,
      ).clamp(0.7, 1.5),
      accentHex: OxColorParser.parseArgb(json['accentHex'], defaults.accentHex),
      surfaceHex: OxColorParser.parseArgb(
        json['surfaceHex'],
        defaults.surfaceHex,
      ),
      canvasHex: OxColorParser.tryParse(json['canvasHex'])?.toARGB32(),
      canvasSecondaryHex: OxColorParser.tryParse(json['canvasSecondaryHex'])
          ?.toARGB32(),
      inkHex: OxColorParser.tryParse(json['inkHex'])?.toARGB32(),
      bubbleInHex: OxColorParser.tryParse(json['bubbleInHex'])?.toARGB32(),
      bubbleOutHex: OxColorParser.tryParse(json['bubbleOutHex'])?.toARGB32(),
      borderHex: OxColorParser.tryParse(json['borderHex'])?.toARGB32(),
      borderWidth: json['borderWidth'] is num
          ? (json['borderWidth'] as num).toDouble().clamp(0.0, 4.0)
          : null,
      uiFontFamily: _nonEmptyStr(
        json['uiFont'] ?? json['uiFontFamily'],
        defaults.uiFontFamily,
      ),
      monoFontFamily: _nonEmptyStr(
        json['monoFont'] ?? json['monoFontFamily'],
        defaults.monoFontFamily,
      ),
      customFontPath: _nullableStr(json['fontPath'] ?? json['customFontPath']),
      customCodeFontPath: _nullableStr(
        json['codeFontPath'] ?? json['customCodeFontPath'],
      ),
      fontScale: normalizeFontScale(
        _numDouble(json['fontScale'], defaults.fontScale),
      ),
      lineHeight: normalizeBodyLineHeight(
        _numDouble(json['lineHeight'], defaults.lineHeight),
      ),
      fontWeightValue: _numInt(
        json['fontWeight'] ?? json['fontWeightValue'],
        defaults.fontWeightValue,
      ).clamp(300, 700),
      wallpaperPreset: _nonEmptyStr(
        json['wallpaper'] ?? json['wallpaperPreset'],
        defaults.wallpaperPreset,
      ),
      customWallpaperPath: _nullableStr(
        json['customWallpaperPath'] ?? json['backgroundImage'],
      ),
      wallpaperCrop: OxWallpaperCropMode.values.firstWhere(
        (m) => m.name == cropName,
        orElse: () => defaults.wallpaperCrop,
      ),
      wallpaperPageOverride: _nonEmptyStr(
        json['wallpaperPageOverride'],
        defaults.wallpaperPageOverride,
      ),
      wallpaperBlur: _numDouble(
        json['wallpaperBlur'],
        defaults.wallpaperBlur,
      ).clamp(0.0, 40.0),
      wallpaperDim: _numDouble(
        json['wallpaperDim'],
        defaults.wallpaperDim,
      ).clamp(0.0, 1.0),
      backgroundIntensity: _numDouble(
        json['backgroundIntensity'],
        defaults.backgroundIntensity,
      ).clamp(0.0, 1.0),
      glassTier: OxGlassPerformanceTier.values.firstWhere(
        (t) => t.name == tierName,
        orElse: () => defaults.glassTier,
      ),
      glassStrength: _numDouble(
        json['glassStrength'],
        defaults.glassStrength,
      ).clamp(0.0, 1.0),
      shaderMaterial: OxShaderMaterialKind.values.firstWhere(
        (s) => s.name == shaderName,
        orElse: () => defaults.shaderMaterial,
      ),
      shaderLoopSpeed: _numDouble(
        json['shaderLoopSpeed'],
        defaults.shaderLoopSpeed,
      ).clamp(0.0, 4.0),
      motionEnabled: json['motionEnabled'] is bool
          ? json['motionEnabled'] as bool
          : defaults.motionEnabled,
      reduceMotion: json['reduceMotion'] is bool
          ? json['reduceMotion'] as bool
          : defaults.reduceMotion,
      motionScale: motionScale.isFinite && motionScale >= 0
          ? motionScale
          : defaults.motionScale,
      extensions: Map<String, dynamic>.unmodifiable(
        OxSkinMerger.deepCopyMap(parsedExt),
      ),
    );
  }

  String exportJson({bool pretty = false}) {
    if (pretty) {
      return const JsonEncoder.withIndent('  ').convert(toJson());
    }
    return jsonEncode(toJson());
  }

  static double _numDouble(Object? raw, double fallback) {
    if (raw is num) return raw.toDouble();
    if (raw is String) return double.tryParse(raw.trim()) ?? fallback;
    return fallback;
  }

  static int _numInt(Object? raw, int fallback) {
    if (raw is num) return raw.toInt();
    if (raw is String) return int.tryParse(raw.trim()) ?? fallback;
    return fallback;
  }

  static String _nonEmptyStr(Object? raw, String fallback) {
    if (raw is String && raw.trim().isNotEmpty) return raw.trim();
    return fallback;
  }

  static String? _nullableStr(Object? raw) {
    if (raw is String && raw.trim().isNotEmpty) return raw.trim();
    return null;
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! OxAppearanceConfig) return false;
    return jsonEncode(toJson()) == jsonEncode(other.toJson());
  }

  @override
  int get hashCode => jsonEncode(toJson()).hashCode;
}
