import 'package:material_ui/material_ui.dart';

enum OxGlassPerformanceTier { highLive, balancedStatic, offFallback }

enum OxShaderMaterialKind { none, meshGradient, filmGrain, ditherMatrix, liquidMetal }

enum OxWallpaperCropMode { center, topFocus, fullFit }

@immutable
class OxAppearancePreset {
  const OxAppearancePreset({
    required this.id,
    required this.name,
    required this.isBuiltin,
    required this.config,
  });

  final String id;
  final String name;
  final bool isBuiltin;
  final OxAppearanceConfig config;
}

@immutable
class OxAppearanceConfig {
  const OxAppearanceConfig({
    this.customRadius = 12.0,
    this.customSpacingScale = 1.0,
    this.accentHex = 0xFF9E3B24,
    this.surfaceHex = 0xFFFDFBF7,
    this.uiFontFamily = 'System',
    this.monoFontFamily = 'JetBrains Mono',
    this.fontScale = 1.0,
    this.lineHeight = 1.45,
    this.fontWeightValue = 400,
    this.wallpaperPreset = '宣纸纹理',
    this.customWallpaperPath,
    this.wallpaperCrop = OxWallpaperCropMode.center,
    this.wallpaperPageOverride = '仅首页与对话',
    this.wallpaperBlur = 16.0,
    this.wallpaperDim = 0.20,
    this.glassTier = OxGlassPerformanceTier.highLive,
    this.glassStrength = 0.85,
    this.shaderMaterial = OxShaderMaterialKind.meshGradient,
    this.shaderLoopSpeed = 1.0,
    this.motionEnabled = true,
    this.reduceMotion = false,
    this.motionScale = 1.0,
  });

  final double customRadius;
  final double customSpacingScale;
  final int accentHex;
  final int surfaceHex;
  final String uiFontFamily;
  final String monoFontFamily;
  final double fontScale;
  final double lineHeight;
  final int fontWeightValue;
  final String wallpaperPreset;
  final String? customWallpaperPath;
  final OxWallpaperCropMode wallpaperCrop;
  final String wallpaperPageOverride;
  final double wallpaperBlur;
  final double wallpaperDim;
  final OxGlassPerformanceTier glassTier;
  final double glassStrength;
  final OxShaderMaterialKind shaderMaterial;
  final double shaderLoopSpeed;
  final bool motionEnabled;
  final bool reduceMotion;
  final double motionScale;

  OxAppearanceConfig copyWith({
    double? customRadius,
    double? customSpacingScale,
    int? accentHex,
    int? surfaceHex,
    String? uiFontFamily,
    String? monoFontFamily,
    double? fontScale,
    double? lineHeight,
    int? fontWeightValue,
    String? wallpaperPreset,
    String? customWallpaperPath,
    OxWallpaperCropMode? wallpaperCrop,
    String? wallpaperPageOverride,
    double? wallpaperBlur,
    double? wallpaperDim,
    OxGlassPerformanceTier? glassTier,
    double? glassStrength,
    OxShaderMaterialKind? shaderMaterial,
    double? shaderLoopSpeed,
    bool? motionEnabled,
    bool? reduceMotion,
    double? motionScale,
  }) {
    return OxAppearanceConfig(
      customRadius: customRadius ?? this.customRadius,
      customSpacingScale: customSpacingScale ?? this.customSpacingScale,
      accentHex: accentHex ?? this.accentHex,
      surfaceHex: surfaceHex ?? this.surfaceHex,
      uiFontFamily: uiFontFamily ?? this.uiFontFamily,
      monoFontFamily: monoFontFamily ?? this.monoFontFamily,
      fontScale: fontScale ?? this.fontScale,
      lineHeight: lineHeight ?? this.lineHeight,
      fontWeightValue: fontWeightValue ?? this.fontWeightValue,
      wallpaperPreset: wallpaperPreset ?? this.wallpaperPreset,
      customWallpaperPath: customWallpaperPath ?? this.customWallpaperPath,
      wallpaperCrop: wallpaperCrop ?? this.wallpaperCrop,
      wallpaperPageOverride: wallpaperPageOverride ?? this.wallpaperPageOverride,
      wallpaperBlur: wallpaperBlur ?? this.wallpaperBlur,
      wallpaperDim: wallpaperDim ?? this.wallpaperDim,
      glassTier: glassTier ?? this.glassTier,
      glassStrength: glassStrength ?? this.glassStrength,
      shaderMaterial: shaderMaterial ?? this.shaderMaterial,
      shaderLoopSpeed: shaderLoopSpeed ?? this.shaderLoopSpeed,
      motionEnabled: motionEnabled ?? this.motionEnabled,
      reduceMotion: reduceMotion ?? this.reduceMotion,
      motionScale: motionScale ?? this.motionScale,
    );
  }

  String exportJson() {
    return '{"radius":$customRadius,"spacingScale":$customSpacingScale,"accentHex":"0x${accentHex.toRadixString(16)}","uiFont":"$uiFontFamily","monoFont":"$monoFontFamily","fontScale":$fontScale,"lineHeight":$lineHeight,"fontWeight":$fontWeightValue,"wallpaper":"$wallpaperPreset","crop":"${wallpaperCrop.name}","glassTier":"${glassTier.name}","glassStrength":$glassStrength,"shader":"${shaderMaterial.name}","reduceMotion":$reduceMotion}';
  }
}
