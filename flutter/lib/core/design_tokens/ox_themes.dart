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

/// 品牌与大标题衬线字体族（Android 原生映射 NotoSerif + NotoSerifCJK，桌面优先 Cormorant Garamond）。
const String displayFontFamily = 'serif';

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
  'Cormorant Garamond',
  'Noto Serif SC',
  'Noto Serif CJK SC',
  'Songti SC',
  'STSong',
  'serif',
  'PingFang SC',
  'Noto Sans CJK SC',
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
      canvas: Color(0xFFFBF9F3),
      surface: Color(0xD9FFFDF8),
      surfaceElevated: Color(0xFFFDFBF7),
      surfaceSubtle: Color(0xFFF2ECE1),
      inkPrimary: Color(0xFF252019),
      inkSecondary: Color(0xFF554C41),
      inkMuted: Color(0xFF6E6459),
      accent: Color(0xFF9E3B24),
      accentOn: Color(0xFFFAF6F0),
      accentSoft: Color(0x1E9E3B24),
      border: Color(0xFFE3DBCE),
      borderStrong: Color(0xFF8A7F6B),
      danger: Color(0xFFB3261E),
      success: Color(0xFF3D6841),
      warning: Color(0xFFA15C07),
      glassTint: Color(0xB8FFFDF8),
      glassFallback: Color(0xFFFCF8EF),
      glassBorder: Color(0xCCFFFFFF),
      glassHighlight: Color(0xE6FFFFFF),
      readingSurface: Color(0xFFEEE5D8),
      actionSurface: Color(0xEBFAF6ED),
      focusRing: Color(0xFF9E3B24),
      selectionBg: Color(0x269E3B24),
      disabledInk: Color(0xFFA8A196),
      disabledBg: Color(0xFFEBE4D6),
      info: Color(0xFF3B6E9C),
    ),
    canvasGradient: LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: <Color>[
        Color(0xFFFBF9F3),
        Color(0xFFF8F4EB),
        Color(0xFFF3EDE1),
      ],
      stops: <double>[0.0, 0.58, 1.0],
    ),
    cardShadows: <BoxShadow>[
      BoxShadow(
        color: Color(0x0A2A2118),
        blurRadius: 18,
        offset: Offset(0, 5),
      ),
    ],
    typography: OxTypographyTokens(
      display: TextStyle(
        fontFamily: displayFontFamily,
        fontFamilyFallback: serifCjkFallback,
        fontSize: 34,
        height: 1.15,
        fontWeight: FontWeight.w500,
        letterSpacing: -0.68,
        color: Color(0xFF252019),
      ),
      pageTitle: TextStyle(
        fontFamily: displayFontFamily,
        fontFamilyFallback: serifCjkFallback,
        fontSize: 22,
        height: 1.32,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.45,
        color: Color(0xFF252019),
      ),
      sectionTitle: TextStyle(
        fontFamily: displayFontFamily,
        fontFamilyFallback: serifCjkFallback,
        fontSize: 16,
        height: 1.35,
        fontWeight: FontWeight.w600,
        color: Color(0xFF252019),
      ),
      topBarTitle: TextStyle(
        fontFamily: displayFontFamily,
        fontFamilyFallback: serifCjkFallback,
        fontSize: 18.0,
        height: 1.18,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.3,
        color: Color(0xFF252019),
      ),
      topBarSubtitle: TextStyle(
        fontFamily: uiFontFamily,
        fontFamilyFallback: cjkFontFallback,
        fontSize: 11.5,
        height: 1.25,
        fontWeight: FontWeight.w500,
        letterSpacing: 0.2,
        color: Color(0xFF6E6459),
      ),
      cardTitle: TextStyle(
        fontFamily: displayFontFamily,
        fontFamilyFallback: serifCjkFallback,
        fontSize: 15.5,
        height: 1.35,
        fontWeight: FontWeight.w600,
        color: Color(0xFF252019),
      ),
      body: TextStyle(
        fontFamily: uiFontFamily,
        fontFamilyFallback: cjkFontFallback,
        fontSize: 15,
        height: 1.6,
        fontWeight: FontWeight.w400,
        color: Color(0xFF252019),
      ),
      bodyMuted: TextStyle(
        fontFamily: displayFontFamily,
        fontFamilyFallback: serifCjkFallback,
        fontSize: 13.5,
        height: 1.5,
        fontWeight: FontWeight.w400,
        color: Color(0xFF554C41),
      ),
      label: TextStyle(
        fontFamily: displayFontFamily,
        fontFamilyFallback: serifCjkFallback,
        fontSize: 12,
        height: 1.25,
        fontWeight: FontWeight.w500,
        letterSpacing: 0.3,
        color: Color(0xFF6E6459),
      ),
      mono: TextStyle(
        fontFamily: monoFontFamily,
        fontFamilyFallback: monoFallback,
        fontSize: 12.5,
        height: 1.48,
        fontWeight: FontWeight.w400,
        color: Color(0xFF252019),
      ),
      bodyReading: TextStyle(
        fontFamily: displayFontFamily,
        fontFamilyFallback: serifCjkFallback,
        fontSize: 16,
        height: 1.75,
        fontWeight: FontWeight.w400,
        color: Color(0xFF252019),
      ),
      timestamp: TextStyle(
        fontFamily: monoFontFamily,
        fontFamilyFallback: monoFallback,
        fontSize: 11,
        height: 1.2,
        fontWeight: FontWeight.w400,
        color: Color(0xFF6E6459),
      ),
    ),
    spacing: OxSpacingTokens(),
    radius: OxRadiusTokens(),
    glass: OxGlassTokens(blurSigma: 14.0, saturation: 1.25, borderWidth: 1.0),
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
        color: Color(0x2E000000),
        blurRadius: 24,
        offset: Offset(0, 8),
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
        color: Color(0x28000000),
        blurRadius: 18,
        offset: Offset(0, 6),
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
      systemNavigationBarColor: const Color(0x00000000),
      systemNavigationBarDividerColor: const Color(0x00000000),
      systemNavigationBarContrastEnforced: false,
      systemNavigationBarIconBrightness:
          isDark ? Brightness.light : Brightness.dark,
    );
  }

  static ThemeData toMaterialTheme(OxThemeTokens tokens) {
    final c = tokens.colors;
    final PageTransitionsBuilder pageBuilder = tokens.motion.stateMs == 0
        ? const _ZeroPageTransitionsBuilder()
        : const _OxParallaxPageTransitionsBuilder();
    return ThemeData(
      brightness: tokens.brightness,
      fontFamily: tokens.id == 'terminal_mono' ? monoFontFamily : uiFontFamily,
      scaffoldBackgroundColor: c.canvas,
      pageTransitionsTheme: PageTransitionsTheme(
        builders: <TargetPlatform, PageTransitionsBuilder>{
          TargetPlatform.android: pageBuilder,
          TargetPlatform.iOS: pageBuilder,
          TargetPlatform.linux: pageBuilder,
          TargetPlatform.macOS: pageBuilder,
          TargetPlatform.windows: pageBuilder,
        },
      ),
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
      switchTheme: SwitchThemeData(
        trackOutlineWidth: const WidgetStatePropertyAll<double>(0),
        trackOutlineColor:
            const WidgetStatePropertyAll<Color>(Color(0x00000000)),
        thumbColor: WidgetStateProperty.resolveWith<Color>((states) {
          if (states.contains(WidgetState.disabled)) {
            return c.disabledInk;
          }
          return const Color(0xFFFFFFFF);
        }),
        trackColor: WidgetStateProperty.resolveWith<Color>((states) {
          if (states.contains(WidgetState.disabled)) {
            return c.disabledBg;
          }
          if (states.contains(WidgetState.selected)) {
            return c.accent;
          }
          return c.inkPrimary.withValues(alpha: 0.16);
        }),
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

class _OxParallaxPageTransitionsBuilder extends PageTransitionsBuilder {
  const _OxParallaxPageTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final primaryCurve = CurvedAnimation(
      parent: animation,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
    final secondaryCurve = CurvedAnimation(
      parent: secondaryAnimation,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
    return SlideTransition(
      position: Tween<Offset>(
        begin: Offset.zero,
        end: const Offset(-0.24, 0.0),
      ).animate(secondaryCurve),
      child: SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(1.0, 0.0),
          end: Offset.zero,
        ).animate(primaryCurve),
        child: child,
      ),
    );
  }
}

class _ZeroPageTransitionsBuilder extends PageTransitionsBuilder {
  const _ZeroPageTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    return child;
  }
}
