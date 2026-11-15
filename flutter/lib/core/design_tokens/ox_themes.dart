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

/// 品牌与大标题衬线字体族（Cormorant Garamond + 中文字体回退）。
const String displayFontFamily = 'Cormorant Garamond';

/// 等宽字体族，终端、代码块与时间戳使用。
const String monoFontFamily = 'IBM Plex Mono';

/// 中日韩无衬线字形回退链。
const List<String> cjkFontFallback = <String>[
  'Noto Sans SC',
  'Noto Sans CJK SC',
  'PingFang SC',
  'Hiragino Sans GB',
  'Microsoft YaHei',
  'sans-serif',
];

/// 中日韩衬线字形回退链。
const List<String> serifCjkFallback = <String>[
  'Noto Serif SC',
  'Songti SC',
  'STSong',
  'PingFang SC',
  'serif',
];

/// 等宽字形回退链。
const List<String> monoFallback = <String>[
  'JetBrains Mono',
  'SF Mono',
  'Fira Code',
  'Noto Sans Mono CJK SC',
  'monospace',
];

abstract final class OxThemes {
  static const OxThemeTokens paperInk = OxThemeTokens(
    id: 'paper_ink',
    brightness: Brightness.light,
    colors: OxColorTokens(
      canvas: Color(0xFFF4EFE4),
      surface: Color(0xCCFCF9F2),
      surfaceElevated: Color(0xF2FFFFFF),
      surfaceSubtle: Color(0xFFEBE4D5),
      inkPrimary: Color(0xFF1C1B18),
      inkSecondary: Color(0xFF4F4B42),
      inkMuted: Color(0xFF7A7367),
      accent: Color(0xFF9E3B24),
      accentOn: Color(0xFFFDFBF7),
      accentSoft: Color(0x1E9E3B24),
      border: Color(0x261C1B18),
      borderStrong: Color(0xFF8A7F6B),
      danger: Color(0xFFB3261E),
      success: Color(0xFF2E6F40),
      warning: Color(0xFFA15C07),
      glassTint: Color(0xBDFAF7F0),
      glassFallback: Color(0xFFF9F6EE),
      glassBorder: Color(0x381C1B18),
      glassHighlight: Color(0xB3FFFFFF),
      readingSurface: Color(0xFFFDFBF7),
      actionSurface: Color(0xE6F4EFE4),
      focusRing: Color(0xFF9E3B24),
      selectionBg: Color(0x269E3B24),
      disabledInk: Color(0xFFA8A196),
      disabledBg: Color(0xFFEBE4D6),
      info: Color(0xFF2B6CB0),
    ),
    canvasGradient: LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: <Color>[
        Color(0xFFFAF7F0),
        Color(0xFFF4EFE4),
        Color(0xFFEAE2D3),
      ],
      stops: <double>[0.0, 0.58, 1.0],
    ),
    cardShadows: <BoxShadow>[
      BoxShadow(
        color: Color(0x141C1B18),
        blurRadius: 28,
        offset: Offset(0, 12),
      ),
      BoxShadow(
        color: Color(0x181C1B18),
        blurRadius: 0,
        spreadRadius: 1,
      ),
    ],
    typography: OxTypographyTokens(
      display: TextStyle(
        fontFamily: displayFontFamily,
        fontFamilyFallback: serifCjkFallback,
        fontSize: 34,
        height: 1.15,
        fontWeight: FontWeight.w400,
        letterSpacing: -0.68,
        color: Color(0xFF1C1B18),
      ),
      pageTitle: TextStyle(
        fontFamily: displayFontFamily,
        fontFamilyFallback: serifCjkFallback,
        fontSize: 24,
        height: 1.25,
        fontWeight: FontWeight.w500,
        letterSpacing: -0.24,
        color: Color(0xFF1C1B18),
      ),
      sectionTitle: TextStyle(
        fontFamily: uiFontFamily,
        fontFamilyFallback: cjkFontFallback,
        fontSize: 15.5,
        height: 1.3,
        fontWeight: FontWeight.w600,
        color: Color(0xFF1C1B18),
      ),
      topBarTitle: TextStyle(
        fontFamily: displayFontFamily,
        fontFamilyFallback: serifCjkFallback,
        fontSize: 17.0,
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
        letterSpacing: 0.4,
        color: Color(0xFF7A7367),
      ),
      cardTitle: TextStyle(
        fontFamily: displayFontFamily,
        fontFamilyFallback: serifCjkFallback,
        fontSize: 17,
        height: 1.3,
        fontWeight: FontWeight.w600,
        color: Color(0xFF1C1B18),
      ),
      body: TextStyle(
        fontFamily: uiFontFamily,
        fontFamilyFallback: cjkFontFallback,
        fontSize: 15,
        height: 1.6,
        fontWeight: FontWeight.w400,
        color: Color(0xFF1C1B18),
      ),
      bodyMuted: TextStyle(
        fontFamily: uiFontFamily,
        fontFamilyFallback: cjkFontFallback,
        fontSize: 13.5,
        height: 1.5,
        fontWeight: FontWeight.w400,
        color: Color(0xFF4F4B42),
      ),
      label: TextStyle(
        fontFamily: uiFontFamily,
        fontFamilyFallback: cjkFontFallback,
        fontSize: 11,
        height: 1.2,
        fontWeight: FontWeight.w600,
        letterSpacing: 1.32,
        color: Color(0xFF7A7367),
      ),
      mono: TextStyle(
        fontFamily: monoFontFamily,
        fontFamilyFallback: monoFallback,
        fontSize: 12.5,
        height: 1.45,
        fontWeight: FontWeight.w400,
        color: Color(0xFF1C1B18),
      ),
      bodyReading: TextStyle(
        fontFamily: uiFontFamily,
        fontFamilyFallback: cjkFontFallback,
        fontSize: 15.5,
        height: 1.65,
        fontWeight: FontWeight.w400,
        color: Color(0xFF1C1B18),
      ),
      timestamp: TextStyle(
        fontFamily: monoFontFamily,
        fontFamilyFallback: monoFallback,
        fontSize: 11,
        height: 1.2,
        fontWeight: FontWeight.w500,
        color: Color(0xFF7A7367),
      ),
    ),
    spacing: OxSpacingTokens(),
    radius: OxRadiusTokens(),
    glass: OxGlassTokens(blurSigma: 8.0, saturation: 1.05, borderWidth: 1.0),
  );

  static const OxThemeTokens obsidianGlass = OxThemeTokens(
    id: 'obsidian_glass',
    brightness: Brightness.dark,
    colors: OxColorTokens(
      canvas: Color(0xFF0D0F16),
      surface: Color(0xB3161922),
      surfaceElevated: Color(0xCC1E222E),
      surfaceSubtle: Color(0x9912151C),
      inkPrimary: Color(0xFFF2F4F8),
      inkSecondary: Color(0xFFB4BCCB),
      inkMuted: Color(0xFF838CA2),
      accent: Color(0xFF7DA8E8),
      accentOn: Color(0xFF08111F),
      accentSoft: Color(0x247DA8E8),
      border: Color(0x1FFFFFFF),
      borderStrong: Color(0x66FFFFFF),
      danger: Color(0xFFFF6B6B),
      success: Color(0xFF4ADE80),
      warning: Color(0xFFFBBF24),
      glassTint: Color(0xB3161922),
      glassFallback: Color(0xFF181A22),
      glassBorder: Color(0x26FFFFFF),
      glassHighlight: Color(0x2EFFFFFF),
      readingSurface: Color(0xFF12151E),
      actionSurface: Color(0xCC1E222E),
      focusRing: Color(0xFF7DA8E8),
      selectionBg: Color(0x2E7DA8E8),
      disabledInk: Color(0xFF5A6275),
      disabledBg: Color(0xFF1A1D26),
      info: Color(0xFF7DA8E8),
    ),
    canvasGradient: LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: <Color>[
        Color(0xFF0A0C11),
        Color(0xFF0D0F16),
        Color(0xFF12141C),
      ],
      stops: <double>[0.0, 0.58, 1.0],
    ),
    cardShadows: <BoxShadow>[
      BoxShadow(
        color: Color(0x33000000),
        blurRadius: 28,
        offset: Offset(0, 12),
      ),
      BoxShadow(
        color: Color(0x14FFFFFF),
        blurRadius: 0,
        spreadRadius: 1,
      ),
    ],
    typography: OxTypographyTokens(
      display: TextStyle(
        fontFamily: displayFontFamily,
        fontFamilyFallback: serifCjkFallback,
        fontSize: 34,
        height: 1.15,
        fontWeight: FontWeight.w300,
        letterSpacing: -0.68,
        color: Color(0xFFF2F4F8),
      ),
      pageTitle: TextStyle(
        fontFamily: uiFontFamily,
        fontFamilyFallback: cjkFontFallback,
        fontSize: 23,
        height: 1.25,
        fontWeight: FontWeight.w500,
        letterSpacing: -0.23,
        color: Color(0xFFF2F4F8),
      ),
      sectionTitle: TextStyle(
        fontFamily: uiFontFamily,
        fontFamilyFallback: cjkFontFallback,
        fontSize: 15.5,
        height: 1.3,
        fontWeight: FontWeight.w600,
        color: Color(0xFFF2F4F8),
      ),
      topBarTitle: TextStyle(
        fontFamily: uiFontFamily,
        fontFamilyFallback: cjkFontFallback,
        fontSize: 17.0,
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
        letterSpacing: 0.4,
        color: Color(0xFF838CA2),
      ),
      cardTitle: TextStyle(
        fontFamily: uiFontFamily,
        fontFamilyFallback: cjkFontFallback,
        fontSize: 15.5,
        height: 1.3,
        fontWeight: FontWeight.w600,
        color: Color(0xFFF2F4F8),
      ),
      body: TextStyle(
        fontFamily: uiFontFamily,
        fontFamilyFallback: cjkFontFallback,
        fontSize: 15,
        height: 1.6,
        fontWeight: FontWeight.w400,
        color: Color(0xFFF2F4F8),
      ),
      bodyMuted: TextStyle(
        fontFamily: uiFontFamily,
        fontFamilyFallback: cjkFontFallback,
        fontSize: 13.5,
        height: 1.5,
        fontWeight: FontWeight.w400,
        color: Color(0xFFB4BCCB),
      ),
      label: TextStyle(
        fontFamily: uiFontFamily,
        fontFamilyFallback: cjkFontFallback,
        fontSize: 11,
        height: 1.2,
        fontWeight: FontWeight.w600,
        letterSpacing: 1.32,
        color: Color(0xFF838CA2),
      ),
      mono: TextStyle(
        fontFamily: monoFontFamily,
        fontFamilyFallback: monoFallback,
        fontSize: 12.5,
        height: 1.45,
        fontWeight: FontWeight.w400,
        color: Color(0xFFE2E8F0),
      ),
      bodyReading: TextStyle(
        fontFamily: uiFontFamily,
        fontFamilyFallback: cjkFontFallback,
        fontSize: 15.5,
        height: 1.6,
        fontWeight: FontWeight.w400,
        color: Color(0xFFF2F4F8),
      ),
      timestamp: TextStyle(
        fontFamily: monoFontFamily,
        fontFamilyFallback: monoFallback,
        fontSize: 11,
        height: 1.2,
        fontWeight: FontWeight.w500,
        color: Color(0xFF838CA2),
      ),
    ),
    spacing: OxSpacingTokens(),
    radius: OxRadiusTokens(),
    glass: OxGlassTokens(blurSigma: 16.0, saturation: 1.18, borderWidth: 1.0),
  );

  static const OxThemeTokens terminalMono = OxThemeTokens(
    id: 'terminal_mono',
    brightness: Brightness.dark,
    colors: OxColorTokens(
      canvas: Color(0xFF060806),
      surface: Color(0xCC0E120E),
      surfaceElevated: Color(0xE6151B15),
      surfaceSubtle: Color(0xFF0A0D0A),
      inkPrimary: Color(0xFFE2ECE2),
      inkSecondary: Color(0xFF9BB09B),
      inkMuted: Color(0xFF6F846F),
      accent: Color(0xFFF59E0B),
      accentOn: Color(0xFF0A0802),
      accentSoft: Color(0x24F59E0B),
      border: Color(0xFF253025),
      borderStrong: Color(0xFF4E6A4E),
      danger: Color(0xFFF87171),
      success: Color(0xFF4ADE80),
      warning: Color(0xFFF59E0B),
      glassTint: Color(0xCC0E120E),
      glassFallback: Color(0xFF0E120E),
      glassBorder: Color(0xFF2C3A2C),
      glassHighlight: Color(0x1AF59E0B),
      readingSurface: Color(0xFF0B0F0B),
      actionSurface: Color(0xFF151B15),
      focusRing: Color(0xFFF59E0B),
      selectionBg: Color(0x2EF59E0B),
      disabledInk: Color(0xFF4A5C4A),
      disabledBg: Color(0xFF101410),
      info: Color(0xFFF59E0B),
    ),
    canvasGradient: LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: <Color>[
        Color(0xFF050705),
        Color(0xFF0A0C0A),
        Color(0xFF0E120E),
      ],
      stops: <double>[0.0, 0.58, 1.0],
    ),
    cardShadows: <BoxShadow>[
      BoxShadow(
        color: Color(0x2E000000),
        blurRadius: 20,
        offset: Offset(0, 8),
      ),
      BoxShadow(
        color: Color(0x334A6B4A),
        blurRadius: 0,
        spreadRadius: 1,
      ),
    ],
    typography: OxTypographyTokens(
      display: TextStyle(
        fontFamily: monoFontFamily,
        fontFamilyFallback: monoFallback,
        fontSize: 32,
        height: 1.15,
        fontWeight: FontWeight.w400,
        letterSpacing: -0.64,
        color: Color(0xFFE2ECE2),
      ),
      pageTitle: TextStyle(
        fontFamily: monoFontFamily,
        fontFamilyFallback: monoFallback,
        fontSize: 22,
        height: 1.25,
        fontWeight: FontWeight.w500,
        letterSpacing: -0.22,
        color: Color(0xFFE2ECE2),
      ),
      sectionTitle: TextStyle(
        fontFamily: monoFontFamily,
        fontFamilyFallback: monoFallback,
        fontSize: 15,
        height: 1.3,
        fontWeight: FontWeight.w600,
        color: Color(0xFFE2ECE2),
      ),
      topBarTitle: TextStyle(
        fontFamily: monoFontFamily,
        fontFamilyFallback: monoFallback,
        fontSize: 17.0,
        height: 1.2,
        fontWeight: FontWeight.w600,
        color: Color(0xFFE2ECE2),
      ),
      topBarSubtitle: TextStyle(
        fontFamily: monoFontFamily,
        fontFamilyFallback: monoFallback,
        fontSize: 11,
        height: 1.2,
        fontWeight: FontWeight.w500,
        letterSpacing: 0.6,
        color: Color(0xFF6F846F),
      ),
      cardTitle: TextStyle(
        fontFamily: monoFontFamily,
        fontFamilyFallback: monoFallback,
        fontSize: 15,
        height: 1.3,
        fontWeight: FontWeight.w600,
        color: Color(0xFFE2ECE2),
      ),
      body: TextStyle(
        fontFamily: monoFontFamily,
        fontFamilyFallback: monoFallback,
        fontSize: 14.5,
        height: 1.6,
        fontWeight: FontWeight.w400,
        color: Color(0xFFE2ECE2),
      ),
      bodyMuted: TextStyle(
        fontFamily: monoFontFamily,
        fontFamilyFallback: monoFallback,
        fontSize: 13.5,
        height: 1.5,
        fontWeight: FontWeight.w400,
        color: Color(0xFF9BB09B),
      ),
      label: TextStyle(
        fontFamily: monoFontFamily,
        fontFamilyFallback: monoFallback,
        fontSize: 11,
        height: 1.2,
        fontWeight: FontWeight.w600,
        letterSpacing: 1.32,
        color: Color(0xFF6F846F),
      ),
      mono: TextStyle(
        fontFamily: monoFontFamily,
        fontFamilyFallback: monoFallback,
        fontSize: 12.5,
        height: 1.45,
        fontWeight: FontWeight.w400,
        color: Color(0xFFF59E0B),
      ),
      bodyReading: TextStyle(
        fontFamily: monoFontFamily,
        fontFamilyFallback: monoFallback,
        fontSize: 15,
        height: 1.6,
        fontWeight: FontWeight.w400,
        color: Color(0xFFE2ECE2),
      ),
      timestamp: TextStyle(
        fontFamily: monoFontFamily,
        fontFamilyFallback: monoFallback,
        fontSize: 11,
        height: 1.2,
        fontWeight: FontWeight.w500,
        color: Color(0xFF6F846F),
      ),
    ),
    spacing: OxSpacingTokens(),
    radius: OxRadiusTokens(xs: 2, sm: 4, md: 6, lg: 8, xl: 10, xxl: 12, pill: 14, capsule: 16, panel: 18, sheet: 24),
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

  /// 按当前主题亮度返回系统状态栏与导航栏样式，避免主题切换时闪白或图标反色。
  static SystemUiOverlayStyle systemOverlayStyle(OxThemeTokens tokens) {
    final isDark = tokens.brightness == Brightness.dark;
    return SystemUiOverlayStyle(
      statusBarColor: const Color(0x00000000),
      statusBarIconBrightness: isDark ? Brightness.light : Brightness.dark,
      statusBarBrightness: isDark ? Brightness.dark : Brightness.light,
      systemNavigationBarColor: tokens.colors.canvas,
      systemNavigationBarIconBrightness:
          isDark ? Brightness.light : Brightness.dark,
    );
  }

  static ThemeData toMaterialTheme(OxThemeTokens tokens) {
    final c = tokens.colors;
    return ThemeData(
      brightness: tokens.brightness,
      fontFamily: tokens.id == 'terminal_mono' ? monoFontFamily : uiFontFamily,
      scaffoldBackgroundColor: c.canvas,
      colorScheme: ColorScheme(
        brightness: tokens.brightness,
        primary: c.accent,
        onPrimary: c.accentOn,
        secondary: c.accent,
        onSecondary: c.accentOn,
        error: c.danger,
        onError: c.accentOn,
        surface: c.surface,
        onSurface: c.inkPrimary,
      ),
      textTheme: TextTheme(
        displaySmall: tokens.typography.display,
        titleLarge: tokens.typography.resolvedPageTitle,
        titleMedium: tokens.typography.sectionTitle,
        titleSmall: tokens.typography.cardTitle,
        bodyLarge: tokens.typography.resolvedBodyReading,
        bodyMedium: tokens.typography.body,
        bodySmall: tokens.typography.bodyMuted,
        labelMedium: tokens.typography.label,
      ),
      dividerColor: c.border,
      extensions: <ThemeExtension<dynamic>>[tokens],
    );
  }
}
