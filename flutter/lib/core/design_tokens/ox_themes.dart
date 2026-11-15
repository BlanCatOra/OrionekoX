import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'ox_tokens.dart';

enum OxThemeVariant {
  paperInk,
  obsidianGlass,
  terminalMono,
}

/// 界面字体族。与 pubspec.yaml 中声明的 family 一致。
const String uiFontFamily = 'IBM Plex Sans';

/// 等宽字体族，终端与代码块使用。
const String monoFontFamily = 'monospace';

/// 中日韩字形回退链。
const List<String> cjkFontFallback = <String>[
  'Noto Sans CJK SC',
  'Source Han Sans SC',
  'PingFang SC',
  'Microsoft YaHei',
  'sans-serif',
];

abstract final class OxThemes {
  static const OxThemeTokens paperInk = OxThemeTokens(
    id: 'paper_ink',
    brightness: Brightness.light,
    colors: OxColorTokens(
      canvas: Color(0xFFF6F3EC),
      surface: Color(0xFFFDFBF7),
      surfaceElevated: Color(0xFFFFFFFF),
      surfaceSubtle: Color(0xFFECE6DA),
      inkPrimary: Color(0xFF1C1B18),
      inkSecondary: Color(0xFF4F4B42),
      inkMuted: Color(0xFF7D776B),
      accent: Color(0xFF9E3B24),
      accentOn: Color(0xFFFDFBF7),
      accentSoft: Color(0x1A9E3B24),
      border: Color(0xFFDCD4C4),
      borderStrong: Color(0xFF8A7F6B),
      danger: Color(0xFFB3261E),
      success: Color(0xFF2E6B47),
      warning: Color(0xFF9A6700),
      glassTint: Color(0xCCFFFFFF),
      glassFallback: Color(0xFFFDFBF7),
      glassBorder: Color(0xFFDCD4C4),
      glassHighlight: Color(0x80FFFFFF),
      readingSurface: Color(0xFFFDFBF7),
      actionSurface: Color(0xE6ECE6DA),
      focusRing: Color(0xFF9E3B24),
      selectionBg: Color(0x249E3B24),
      disabledInk: Color(0xFFA0998C),
      disabledBg: Color(0xFFE6E0D3),
      info: Color(0xFF2B5B84),
    ),
    typography: OxTypographyTokens(
      display: TextStyle(
        fontFamily: uiFontFamily,
        fontFamilyFallback: cjkFontFallback,
        fontSize: 24,
        height: 1.25,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.3,
        color: Color(0xFF1C1B18),
      ),
      sectionTitle: TextStyle(
        fontFamily: uiFontFamily,
        fontFamilyFallback: cjkFontFallback,
        fontSize: 15,
        height: 1.3,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.1,
        color: Color(0xFF1C1B18),
      ),
      topBarTitle: TextStyle(
        fontFamily: uiFontFamily,
        fontFamilyFallback: cjkFontFallback,
        fontSize: 16.0,
        height: 1.2,
        fontWeight: FontWeight.w600,
        color: Color(0xFF1C1B18),
      ),
      topBarSubtitle: TextStyle(
        fontFamily: uiFontFamily,
        fontFamilyFallback: cjkFontFallback,
        fontSize: 11,
        height: 1.2,
        fontWeight: FontWeight.w500,
        color: Color(0xFF7D776B),
      ),
      cardTitle: TextStyle(
        fontFamily: uiFontFamily,
        fontFamilyFallback: cjkFontFallback,
        fontSize: 15,
        height: 1.3,
        fontWeight: FontWeight.w600,
        color: Color(0xFF1C1B18),
      ),
      body: TextStyle(
        fontFamily: uiFontFamily,
        fontFamilyFallback: cjkFontFallback,
        fontSize: 14,
        height: 1.5,
        fontWeight: FontWeight.w400,
        color: Color(0xFF1C1B18),
      ),
      bodyMuted: TextStyle(
        fontFamily: uiFontFamily,
        fontFamilyFallback: cjkFontFallback,
        fontSize: 13,
        height: 1.45,
        fontWeight: FontWeight.w400,
        color: Color(0xFF4F4B42),
      ),
      label: TextStyle(
        fontFamily: uiFontFamily,
        fontFamilyFallback: cjkFontFallback,
        fontSize: 12,
        height: 1.2,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.2,
        color: Color(0xFF4F4B42),
      ),
      mono: TextStyle(
        fontFamily: monoFontFamily,
        fontFamilyFallback: cjkFontFallback,
        fontSize: 12.5,
        height: 1.45,
        fontWeight: FontWeight.w400,
        color: Color(0xFF1C1B18),
      ),
    ),
    spacing: OxSpacingTokens(),
    radius: OxRadiusTokens(sm: 6.0, md: 12.0, lg: 16.0, capsule: 24.0),
    glass: OxGlassTokens(blurSigma: 0.0, saturation: 1.0, borderWidth: 1.0),
  );

  static const OxThemeTokens obsidianGlass = OxThemeTokens(
    id: 'obsidian_glass',
    brightness: Brightness.dark,
    colors: OxColorTokens(
      canvas: Color(0xFF0D0F14),
      surface: Color(0xFF161922),
      surfaceElevated: Color(0xFF1E222E),
      surfaceSubtle: Color(0xFF12151C),
      inkPrimary: Color(0xFFF2F4F8),
      inkSecondary: Color(0xFFB4BCCB),
      inkMuted: Color(0xFF838CA2),
      accent: Color(0xFF6BA6FF),
      accentOn: Color(0xFF08111F),
      accentSoft: Color(0x266BA6FF),
      border: Color(0x1FFFFFFF),
      borderStrong: Color(0x66FFFFFF),
      danger: Color(0xFFFF6B6B),
      success: Color(0xFF4ADE80),
      warning: Color(0xFFFBBF24),
      glassTint: Color(0x14FFFFFF),
      glassFallback: Color(0xFF181A1F),
      glassBorder: Color(0x26FFFFFF),
      glassHighlight: Color(0x24FFFFFF),
      readingSurface: Color(0xFF13161E),
      actionSurface: Color(0xCC1E222E),
      focusRing: Color(0xFF6BA6FF),
      selectionBg: Color(0x2E6BA6FF),
      disabledInk: Color(0xFF5A6275),
      disabledBg: Color(0xFF1A1D26),
      info: Color(0xFF60A5FA),
    ),
    typography: OxTypographyTokens(
      display: TextStyle(
        fontFamily: uiFontFamily,
        fontFamilyFallback: cjkFontFallback,
        fontSize: 24,
        height: 1.25,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.3,
        color: Color(0xFFF2F4F8),
      ),
      sectionTitle: TextStyle(
        fontFamily: uiFontFamily,
        fontFamilyFallback: cjkFontFallback,
        fontSize: 15,
        height: 1.3,
        fontWeight: FontWeight.w600,
        color: Color(0xFFF2F4F8),
      ),
      topBarTitle: TextStyle(
        fontFamily: uiFontFamily,
        fontFamilyFallback: cjkFontFallback,
        fontSize: 16.0,
        height: 1.2,
        fontWeight: FontWeight.w600,
        color: Color(0xFFF2F4F8),
      ),
      topBarSubtitle: TextStyle(
        fontFamily: uiFontFamily,
        fontFamilyFallback: cjkFontFallback,
        fontSize: 11,
        height: 1.2,
        fontWeight: FontWeight.w500,
        color: Color(0xFF838CA2),
      ),
      cardTitle: TextStyle(
        fontFamily: uiFontFamily,
        fontFamilyFallback: cjkFontFallback,
        fontSize: 15,
        height: 1.3,
        fontWeight: FontWeight.w600,
        color: Color(0xFFF2F4F8),
      ),
      body: TextStyle(
        fontFamily: uiFontFamily,
        fontFamilyFallback: cjkFontFallback,
        fontSize: 14,
        height: 1.5,
        fontWeight: FontWeight.w400,
        color: Color(0xFFF2F4F8),
      ),
      bodyMuted: TextStyle(
        fontFamily: uiFontFamily,
        fontFamilyFallback: cjkFontFallback,
        fontSize: 13,
        height: 1.45,
        fontWeight: FontWeight.w400,
        color: Color(0xFFB4BCCB),
      ),
      label: TextStyle(
        fontFamily: uiFontFamily,
        fontFamilyFallback: cjkFontFallback,
        fontSize: 12,
        height: 1.2,
        fontWeight: FontWeight.w600,
        color: Color(0xFFB4BCCB),
      ),
      mono: TextStyle(
        fontFamily: monoFontFamily,
        fontFamilyFallback: cjkFontFallback,
        fontSize: 12.5,
        height: 1.45,
        fontWeight: FontWeight.w400,
        color: Color(0xFFF2F4F8),
      ),
    ),
    spacing: OxSpacingTokens(),
    radius: OxRadiusTokens(sm: 8.0, md: 12.0, lg: 16.0, capsule: 24.0),
    glass: OxGlassTokens(blurSigma: 20.0, saturation: 1.15, borderWidth: 1.0),
  );

  static const OxThemeTokens terminalMono = OxThemeTokens(
    id: 'terminal_mono',
    brightness: Brightness.dark,
    colors: OxColorTokens(
      canvas: Color(0xFF0A0C0A),
      surface: Color(0xFF111411),
      surfaceElevated: Color(0xFF181D18),
      surfaceSubtle: Color(0xFF0E100E),
      inkPrimary: Color(0xFFE2ECE2),
      inkSecondary: Color(0xFF9BB09B),
      inkMuted: Color(0xFF6F846F),
      accent: Color(0xFF4ADE80),
      accentOn: Color(0xFF051A0B),
      accentSoft: Color(0x1F4ADE80),
      border: Color(0xFF253025),
      borderStrong: Color(0xFF4E6A4E),
      danger: Color(0xFFF87171),
      success: Color(0xFF4ADE80),
      warning: Color(0xFFFACC15),
      glassTint: Color(0xE6111411),
      glassFallback: Color(0xFF111411),
      glassBorder: Color(0xFF253025),
      glassHighlight: Color(0x144ADE80),
      readingSurface: Color(0xFF0E110E),
      actionSurface: Color(0xE6181D18),
      focusRing: Color(0xFF4ADE80),
      selectionBg: Color(0x2E4ADE80),
      disabledInk: Color(0xFF4A594A),
      disabledBg: Color(0xFF141814),
      info: Color(0xFF4ADE80),
    ),
    typography: OxTypographyTokens(
      display: TextStyle(
        fontFamily: monoFontFamily,
        fontFamilyFallback: cjkFontFallback,
        fontSize: 22,
        height: 1.25,
        fontWeight: FontWeight.w700,
        color: Color(0xFFE2ECE2),
      ),
      sectionTitle: TextStyle(
        fontFamily: monoFontFamily,
        fontFamilyFallback: cjkFontFallback,
        fontSize: 14,
        height: 1.25,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.4,
        color: Color(0xFFE2ECE2),
      ),
      topBarTitle: TextStyle(
        fontFamily: monoFontFamily,
        fontFamilyFallback: cjkFontFallback,
        fontSize: 15.5,
        height: 1.2,
        fontWeight: FontWeight.w700,
        color: Color(0xFFE2ECE2),
      ),
      topBarSubtitle: TextStyle(
        fontFamily: monoFontFamily,
        fontFamilyFallback: cjkFontFallback,
        fontSize: 11,
        height: 1.2,
        fontWeight: FontWeight.w500,
        color: Color(0xFF6F846F),
      ),
      cardTitle: TextStyle(
        fontFamily: monoFontFamily,
        fontFamilyFallback: cjkFontFallback,
        fontSize: 14,
        height: 1.3,
        fontWeight: FontWeight.w700,
        color: Color(0xFFE2ECE2),
      ),
      body: TextStyle(
        fontFamily: monoFontFamily,
        fontFamilyFallback: cjkFontFallback,
        fontSize: 13.5,
        height: 1.45,
        fontWeight: FontWeight.w400,
        color: Color(0xFFE2ECE2),
      ),
      bodyMuted: TextStyle(
        fontFamily: monoFontFamily,
        fontFamilyFallback: cjkFontFallback,
        fontSize: 12.5,
        height: 1.4,
        fontWeight: FontWeight.w400,
        color: Color(0xFF9BB09B),
      ),
      label: TextStyle(
        fontFamily: monoFontFamily,
        fontFamilyFallback: cjkFontFallback,
        fontSize: 11.5,
        height: 1.2,
        fontWeight: FontWeight.w600,
        color: Color(0xFF9BB09B),
      ),
      mono: TextStyle(
        fontFamily: monoFontFamily,
        fontFamilyFallback: cjkFontFallback,
        fontSize: 12.5,
        height: 1.45,
        fontWeight: FontWeight.w400,
        color: Color(0xFFE2ECE2),
      ),
    ),
    spacing: OxSpacingTokens(),
    radius: OxRadiusTokens(sm: 4.0, md: 6.0, lg: 10.0, capsule: 16.0),
    glass: OxGlassTokens(blurSigma: 0.0, saturation: 1.0, borderWidth: 1.0),
  );

  static OxThemeTokens of(OxThemeVariant variant) {
    switch (variant) {
      case OxThemeVariant.paperInk:
        return paperInk;
      case OxThemeVariant.obsidianGlass:
        return obsidianGlass;
      case OxThemeVariant.terminalMono:
        return terminalMono;
    }
  }

  /// 系统栏样式：状态栏与导航栏图标亮度随主题亮度切换，
  /// 背景保持透明，由页面内容决定实际底色。
  static SystemUiOverlayStyle systemOverlayStyle(OxThemeTokens tokens) {
    final isDark = tokens.brightness == Brightness.dark;
    return SystemUiOverlayStyle(
      statusBarColor: const Color(0x00000000),
      statusBarIconBrightness: isDark ? Brightness.light : Brightness.dark,
      statusBarBrightness: isDark ? Brightness.dark : Brightness.light,
      systemNavigationBarColor: const Color(0x00000000),
      systemNavigationBarIconBrightness:
          isDark ? Brightness.light : Brightness.dark,
      systemNavigationBarDividerColor: const Color(0x00000000),
    );
  }

  static ThemeData toMaterialTheme(OxThemeTokens tokens) {
    final isDark = tokens.brightness == Brightness.dark;
    final baseScheme = isDark
        ? ColorScheme.dark(
            primary: tokens.colors.accent,
            onPrimary: tokens.colors.accentOn,
            surface: tokens.colors.surface,
            onSurface: tokens.colors.inkPrimary,
            error: tokens.colors.danger,
          )
        : ColorScheme.light(
            primary: tokens.colors.accent,
            onPrimary: tokens.colors.accentOn,
            surface: tokens.colors.surface,
            onSurface: tokens.colors.inkPrimary,
            error: tokens.colors.danger,
          );

    return ThemeData(
      brightness: tokens.brightness,
      scaffoldBackgroundColor: tokens.colors.canvas,
      colorScheme: baseScheme,
      dividerColor: tokens.colors.border,
      // 字体族与 CJK 回退链同时注入 ThemeData，
      // 使未显式消费令牌的 Material 组件也使用同一字体。
      fontFamily: uiFontFamily,
      fontFamilyFallback: cjkFontFallback,
      extensions: <ThemeExtension<dynamic>>[tokens],
    );
  }
}
