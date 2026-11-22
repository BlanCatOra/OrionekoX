import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ox_motion/ox_motion.dart';

import 'ox_palette.dart';
import 'ox_tokens.dart';

enum OxThemeVariant {
  paperInk,
  obsidianGlass,
  terminalMono,
  orreryAstral,
}

/// 界面字体族。与 pubspec.yaml 中声明的 family 一致。
const String uiFontFamily = 'IBM Plex Sans';

/// 标题字体族（默认与界面无衬线字体统一，避免宋体/黑体混排割裂；用户可在外观中手动切换衬线）。
const String displayFontFamily = 'IBM Plex Sans';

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

/// 内置主题映射层：仅引用 [OxPalette] 构建完整语义令牌。
abstract final class OxThemes {
  static const OxThemeTokens paperInk = OxThemeTokens(
    id: 'paper_ink',
    brightness: Brightness.light,
    colors: OxColorTokens(
      canvas: OxPalette.paperCanvas,
      surface: OxPalette.paperSurface,
      surfaceElevated: OxPalette.paperSurfaceElevated,
      surfaceSubtle: OxPalette.paperSurfaceSubtle,
      inkPrimary: OxPalette.paperInkPrimary,
      inkSecondary: OxPalette.paperInkSecondary,
      inkMuted: OxPalette.paperInkMuted,
      accent: OxPalette.paperAccent,
      accentOn: OxPalette.paperAccentOn,
      accentSoft: OxPalette.paperAccentSoft,
      border: OxPalette.paperBorder,
      borderStrong: OxPalette.paperBorderStrong,
      danger: OxPalette.paperDanger,
      success: OxPalette.paperSuccess,
      warning: OxPalette.paperWarning,
      glassTint: OxPalette.paperGlassTint,
      glassFallback: OxPalette.paperGlassFallback,
      glassBorder: OxPalette.paperGlassBorder,
      glassHighlight: OxPalette.paperGlassHighlight,
      readingSurface: OxPalette.paperReadingSurface,
      actionSurface: OxPalette.paperActionSurface,
      focusRing: OxPalette.paperAccent,
      selectionBg: OxPalette.paperSelectionBg,
      disabledInk: OxPalette.paperDisabledInk,
      disabledBg: OxPalette.paperDisabledBg,
      info: OxPalette.paperInfo,
      surfaceOverlay: OxPalette.paperSurfaceOverlay,
      surfaceTinted: OxPalette.paperSurfaceTinted,
      surfaceMuted: OxPalette.paperSurfaceMuted,
      borderSubtle: OxPalette.paperBorderSubtle,
      accentInk: OxPalette.paperAccentInk,
      controlTrack: OxPalette.paperControlTrack,
      controlThumb: OxPalette.paperControlThumb,
      rimHighlight: OxPalette.paperRimHighlight,
      shadowColor: OxPalette.paperShadow,
      railSurface: OxPalette.paperRailSurface,
      railDivider: OxPalette.paperRailDivider,
    ),
    canvasGradient: LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: <Color>[
        OxPalette.paperCanvas,
        OxPalette.paperCanvasMid,
        OxPalette.paperCanvasEnd,
      ],
      stops: <double>[0.0, 0.58, 1.0],
    ),
    cardShadows: <BoxShadow>[
      BoxShadow(
        color: OxPalette.paperShadow,
        blurRadius: 8,
        offset: Offset(0, 2),
      ),
    ],
    typography: OxTypographyTokens(
      display: TextStyle(
        fontFamily: displayFontFamily,
        fontFamilyFallback: cjkFontFallback,
        fontSize: 34,
        height: 1.15,
        fontWeight: FontWeight.w500,
        letterSpacing: -0.68,
        color: OxPalette.paperInkPrimary,
      ),
      pageTitle: TextStyle(
        fontFamily: displayFontFamily,
        fontFamilyFallback: cjkFontFallback,
        fontSize: 22,
        height: 1.32,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.45,
        color: OxPalette.paperInkPrimary,
      ),
      sectionTitle: TextStyle(
        fontFamily: displayFontFamily,
        fontFamilyFallback: cjkFontFallback,
        fontSize: 16,
        height: 1.35,
        fontWeight: FontWeight.w600,
        color: OxPalette.paperInkPrimary,
      ),
      topBarTitle: TextStyle(
        fontFamily: displayFontFamily,
        fontFamilyFallback: cjkFontFallback,
        fontSize: 18.0,
        height: 1.18,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.3,
        color: OxPalette.paperInkPrimary,
      ),
      topBarSubtitle: TextStyle(
        fontFamily: uiFontFamily,
        fontFamilyFallback: cjkFontFallback,
        fontSize: 11.5,
        height: 1.25,
        fontWeight: FontWeight.w500,
        letterSpacing: 0.2,
        color: OxPalette.paperInkMuted,
      ),
      cardTitle: TextStyle(
        fontFamily: displayFontFamily,
        fontFamilyFallback: cjkFontFallback,
        fontSize: 15.5,
        height: 1.35,
        fontWeight: FontWeight.w600,
        color: OxPalette.paperInkPrimary,
      ),
      body: TextStyle(
        fontFamily: uiFontFamily,
        fontFamilyFallback: cjkFontFallback,
        fontSize: 15,
        height: 1.6,
        fontWeight: FontWeight.w400,
        color: OxPalette.paperInkPrimary,
      ),
      bodyMuted: TextStyle(
        fontFamily: uiFontFamily,
        fontFamilyFallback: cjkFontFallback,
        fontSize: 13.5,
        height: 1.52,
        fontWeight: FontWeight.w400,
        color: OxPalette.paperInkSecondary,
      ),
      label: TextStyle(
        fontFamily: uiFontFamily,
        fontFamilyFallback: cjkFontFallback,
        fontSize: 12.5,
        height: 1.3,
        fontWeight: FontWeight.w500,
        letterSpacing: 0.15,
        color: OxPalette.paperInkMuted,
      ),
      mono: TextStyle(
        fontFamily: monoFontFamily,
        fontFamilyFallback: monoFallback,
        fontSize: 12.5,
        height: 1.48,
        fontWeight: FontWeight.w400,
        color: OxPalette.paperInkPrimary,
      ),
      bodyReading: TextStyle(
        fontFamily: displayFontFamily,
        fontFamilyFallback: cjkFontFallback,
        fontSize: 16,
        height: 1.75,
        fontWeight: FontWeight.w400,
        color: OxPalette.paperInkPrimary,
      ),
      timestamp: TextStyle(
        fontFamily: monoFontFamily,
        fontFamilyFallback: monoFallback,
        fontSize: 11,
        height: 1.2,
        fontWeight: FontWeight.w400,
        color: OxPalette.paperInkMuted,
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
      canvas: OxPalette.obsidianCanvas,
      surface: OxPalette.obsidianSurface,
      surfaceElevated: OxPalette.obsidianSurfaceElevated,
      surfaceSubtle: OxPalette.obsidianSurfaceSubtle,
      inkPrimary: OxPalette.obsidianInkPrimary,
      inkSecondary: OxPalette.obsidianInkSecondary,
      inkMuted: OxPalette.obsidianInkMuted,
      accent: OxPalette.obsidianAccent,
      accentOn: OxPalette.obsidianAccentOn,
      accentSoft: OxPalette.obsidianAccentSoft,
      border: OxPalette.obsidianBorder,
      borderStrong: OxPalette.obsidianBorderStrong,
      danger: OxPalette.obsidianDanger,
      success: OxPalette.obsidianSuccess,
      warning: OxPalette.obsidianWarning,
      glassTint: OxPalette.obsidianGlassTint,
      glassFallback: OxPalette.obsidianGlassFallback,
      glassBorder: OxPalette.obsidianGlassBorder,
      glassHighlight: OxPalette.obsidianGlassHighlight,
      readingSurface: OxPalette.obsidianReadingSurface,
      actionSurface: OxPalette.obsidianActionSurface,
      focusRing: OxPalette.obsidianAccent,
      selectionBg: OxPalette.obsidianSelectionBg,
      disabledInk: OxPalette.obsidianDisabledInk,
      disabledBg: OxPalette.obsidianDisabledBg,
      info: OxPalette.obsidianAccent,
      surfaceOverlay: OxPalette.obsidianSurfaceOverlay,
      surfaceTinted: OxPalette.obsidianSurfaceTinted,
      surfaceMuted: OxPalette.obsidianSurfaceMuted,
      borderSubtle: OxPalette.obsidianBorderSubtle,
      accentInk: OxPalette.obsidianAccentInk,
      controlTrack: OxPalette.obsidianControlTrack,
      controlThumb: OxPalette.paperControlThumb,
      rimHighlight: OxPalette.obsidianRimHighlight,
      shadowColor: OxPalette.obsidianShadow,
      railSurface: OxPalette.obsidianRailSurface,
      railDivider: OxPalette.obsidianRailDivider,
    ),
    canvasGradient: LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: <Color>[
        OxPalette.obsidianCanvasTop,
        OxPalette.obsidianCanvas,
        OxPalette.obsidianCanvasEnd,
      ],
      stops: <double>[0.0, 0.58, 1.0],
    ),
    cardShadows: <BoxShadow>[
      BoxShadow(
        color: OxPalette.obsidianShadow,
        blurRadius: 24,
        offset: Offset(0, 8),
      ),
    ],
    typography: OxTypographyTokens(
      display: TextStyle(
        fontFamily: displayFontFamily,
        fontFamilyFallback: cjkFontFallback,
        fontSize: 34,
        height: 1.15,
        fontWeight: FontWeight.w300,
        letterSpacing: -0.68,
        color: OxPalette.obsidianInkPrimary,
      ),
      pageTitle: TextStyle(
        fontFamily: uiFontFamily,
        fontFamilyFallback: cjkFontFallback,
        fontSize: 23,
        height: 1.25,
        fontWeight: FontWeight.w500,
        letterSpacing: -0.23,
        color: OxPalette.obsidianInkPrimary,
      ),
      sectionTitle: TextStyle(
        fontFamily: uiFontFamily,
        fontFamilyFallback: cjkFontFallback,
        fontSize: 15.5,
        height: 1.3,
        fontWeight: FontWeight.w600,
        color: OxPalette.obsidianInkPrimary,
      ),
      topBarTitle: TextStyle(
        fontFamily: uiFontFamily,
        fontFamilyFallback: cjkFontFallback,
        fontSize: 17.0,
        height: 1.2,
        fontWeight: FontWeight.w600,
        color: OxPalette.obsidianInkPrimary,
      ),
      topBarSubtitle: TextStyle(
        fontFamily: uiFontFamily,
        fontFamilyFallback: cjkFontFallback,
        fontSize: 11,
        height: 1.2,
        fontWeight: FontWeight.w500,
        letterSpacing: 0.4,
        color: OxPalette.obsidianInkMuted,
      ),
      cardTitle: TextStyle(
        fontFamily: uiFontFamily,
        fontFamilyFallback: cjkFontFallback,
        fontSize: 15.5,
        height: 1.3,
        fontWeight: FontWeight.w600,
        color: OxPalette.obsidianInkPrimary,
      ),
      body: TextStyle(
        fontFamily: uiFontFamily,
        fontFamilyFallback: cjkFontFallback,
        fontSize: 15,
        height: 1.6,
        fontWeight: FontWeight.w400,
        color: OxPalette.obsidianInkPrimary,
      ),
      bodyMuted: TextStyle(
        fontFamily: uiFontFamily,
        fontFamilyFallback: cjkFontFallback,
        fontSize: 13.5,
        height: 1.5,
        fontWeight: FontWeight.w400,
        color: OxPalette.obsidianInkSecondary,
      ),
      label: TextStyle(
        fontFamily: uiFontFamily,
        fontFamilyFallback: cjkFontFallback,
        fontSize: 11,
        height: 1.2,
        fontWeight: FontWeight.w600,
        letterSpacing: 1.32,
        color: OxPalette.obsidianInkMuted,
      ),
      mono: TextStyle(
        fontFamily: monoFontFamily,
        fontFamilyFallback: monoFallback,
        fontSize: 12.5,
        height: 1.45,
        fontWeight: FontWeight.w400,
        color: OxPalette.obsidianMonoInk,
      ),
      bodyReading: TextStyle(
        fontFamily: uiFontFamily,
        fontFamilyFallback: cjkFontFallback,
        fontSize: 15.5,
        height: 1.6,
        fontWeight: FontWeight.w400,
        color: OxPalette.obsidianInkPrimary,
      ),
      timestamp: TextStyle(
        fontFamily: monoFontFamily,
        fontFamilyFallback: monoFallback,
        fontSize: 11,
        height: 1.2,
        fontWeight: FontWeight.w500,
        color: OxPalette.obsidianInkMuted,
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
      canvas: OxPalette.terminalCanvas,
      surface: OxPalette.terminalSurface,
      surfaceElevated: OxPalette.terminalSurfaceElevated,
      surfaceSubtle: OxPalette.terminalSurfaceSubtle,
      inkPrimary: OxPalette.terminalInkPrimary,
      inkSecondary: OxPalette.terminalInkSecondary,
      inkMuted: OxPalette.terminalInkMuted,
      accent: OxPalette.terminalAccent,
      accentOn: OxPalette.terminalAccentOn,
      accentSoft: OxPalette.terminalAccentSoft,
      border: OxPalette.terminalBorder,
      borderStrong: OxPalette.terminalBorderStrong,
      danger: OxPalette.terminalDanger,
      success: OxPalette.terminalSuccess,
      warning: OxPalette.terminalWarning,
      glassTint: OxPalette.terminalGlassTint,
      glassFallback: OxPalette.terminalGlassFallback,
      glassBorder: OxPalette.terminalGlassBorder,
      glassHighlight: OxPalette.terminalGlassHighlight,
      readingSurface: OxPalette.terminalReadingSurface,
      actionSurface: OxPalette.terminalActionSurface,
      focusRing: OxPalette.terminalAccent,
      selectionBg: OxPalette.terminalSelectionBg,
      disabledInk: OxPalette.terminalDisabledInk,
      disabledBg: OxPalette.terminalDisabledBg,
      info: OxPalette.terminalAccent,
      surfaceOverlay: OxPalette.terminalSurfaceOverlay,
      surfaceTinted: OxPalette.terminalSurfaceTinted,
      surfaceMuted: OxPalette.terminalSurfaceMuted,
      borderSubtle: OxPalette.terminalBorderSubtle,
      accentInk: OxPalette.terminalAccent,
      controlTrack: OxPalette.terminalControlTrack,
      controlThumb: OxPalette.paperControlThumb,
      rimHighlight: OxPalette.terminalRimHighlight,
      shadowColor: OxPalette.terminalShadow,
      railSurface: OxPalette.terminalRailSurface,
      railDivider: OxPalette.terminalRailDivider,
    ),
    canvasGradient: LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: <Color>[
        OxPalette.terminalCanvasTop,
        OxPalette.terminalCanvasMid,
        OxPalette.terminalCanvasEnd,
      ],
      stops: <double>[0.0, 0.58, 1.0],
    ),
    cardShadows: <BoxShadow>[
      BoxShadow(
        color: OxPalette.terminalShadow,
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
        color: OxPalette.terminalInkPrimary,
      ),
      pageTitle: TextStyle(
        fontFamily: monoFontFamily,
        fontFamilyFallback: monoFallback,
        fontSize: 22,
        height: 1.25,
        fontWeight: FontWeight.w500,
        letterSpacing: -0.22,
        color: OxPalette.terminalInkPrimary,
      ),
      sectionTitle: TextStyle(
        fontFamily: monoFontFamily,
        fontFamilyFallback: monoFallback,
        fontSize: 15,
        height: 1.3,
        fontWeight: FontWeight.w600,
        color: OxPalette.terminalInkPrimary,
      ),
      topBarTitle: TextStyle(
        fontFamily: monoFontFamily,
        fontFamilyFallback: monoFallback,
        fontSize: 17.0,
        height: 1.2,
        fontWeight: FontWeight.w600,
        color: OxPalette.terminalInkPrimary,
      ),
      topBarSubtitle: TextStyle(
        fontFamily: monoFontFamily,
        fontFamilyFallback: monoFallback,
        fontSize: 11,
        height: 1.2,
        fontWeight: FontWeight.w500,
        letterSpacing: 0.6,
        color: OxPalette.terminalInkMuted,
      ),
      cardTitle: TextStyle(
        fontFamily: monoFontFamily,
        fontFamilyFallback: monoFallback,
        fontSize: 15,
        height: 1.3,
        fontWeight: FontWeight.w600,
        color: OxPalette.terminalInkPrimary,
      ),
      body: TextStyle(
        fontFamily: monoFontFamily,
        fontFamilyFallback: monoFallback,
        fontSize: 14.5,
        height: 1.6,
        fontWeight: FontWeight.w400,
        color: OxPalette.terminalInkPrimary,
      ),
      bodyMuted: TextStyle(
        fontFamily: monoFontFamily,
        fontFamilyFallback: monoFallback,
        fontSize: 13.5,
        height: 1.5,
        fontWeight: FontWeight.w400,
        color: OxPalette.terminalInkSecondary,
      ),
      label: TextStyle(
        fontFamily: monoFontFamily,
        fontFamilyFallback: monoFallback,
        fontSize: 11,
        height: 1.2,
        fontWeight: FontWeight.w600,
        letterSpacing: 1.32,
        color: OxPalette.terminalInkMuted,
      ),
      mono: TextStyle(
        fontFamily: monoFontFamily,
        fontFamilyFallback: monoFallback,
        fontSize: 12.5,
        height: 1.45,
        fontWeight: FontWeight.w400,
        color: OxPalette.terminalAccent,
      ),
      bodyReading: TextStyle(
        fontFamily: monoFontFamily,
        fontFamilyFallback: monoFallback,
        fontSize: 15,
        height: 1.6,
        fontWeight: FontWeight.w400,
        color: OxPalette.terminalInkPrimary,
      ),
      timestamp: TextStyle(
        fontFamily: monoFontFamily,
        fontFamilyFallback: monoFallback,
        fontSize: 11,
        height: 1.2,
        fontWeight: FontWeight.w500,
        color: OxPalette.terminalInkMuted,
      ),
    ),
    spacing: OxSpacingTokens(),
    radius: OxRadiusTokens(
      xs: 2,
      sm: 4,
      md: 6,
      lg: 8,
      xl: 10,
      xxl: 12,
      pill: 14,
      capsule: 16,
      panel: 18,
      sheet: 24,
    ),
    glass: OxGlassTokens(blurSigma: 0.0, saturation: 1.0, borderWidth: 1.0),
  );

  static const OxThemeTokens orreryAstral = OxThemeTokens(
    id: 'orrery_astral',
    brightness: Brightness.light,
    colors: OxColorTokens(
      canvas: OxPalette.orreryCanvas,
      surface: OxPalette.orrerySurface,
      surfaceElevated: OxPalette.orrerySurfaceElevated,
      surfaceSubtle: OxPalette.orrerySurfaceSubtle,
      inkPrimary: OxPalette.orreryInkPrimary,
      inkSecondary: OxPalette.orreryInkSecondary,
      inkMuted: OxPalette.orreryInkMuted,
      accent: OxPalette.orreryAccent,
      accentOn: OxPalette.orreryAccentOn,
      accentSoft: OxPalette.orreryAccentSoft,
      border: OxPalette.orreryBorder,
      borderStrong: OxPalette.orreryBorderStrong,
      danger: OxPalette.orreryDanger,
      success: OxPalette.orrerySuccess,
      warning: OxPalette.orreryWarning,
      glassTint: OxPalette.orreryGlassTint,
      glassFallback: OxPalette.orreryGlassFallback,
      glassBorder: OxPalette.orreryGlassBorder,
      glassHighlight: OxPalette.orreryGlassHighlight,
      readingSurface: OxPalette.orreryReadingSurface,
      actionSurface: OxPalette.orreryActionSurface,
      focusRing: OxPalette.orreryAccent,
      selectionBg: OxPalette.orrerySelectionBg,
      disabledInk: OxPalette.orreryDisabledInk,
      disabledBg: OxPalette.orreryDisabledBg,
      info: OxPalette.orreryInfo,
      surfaceOverlay: OxPalette.orrerySurfaceOverlay,
      surfaceTinted: OxPalette.orrerySurfaceTinted,
      surfaceMuted: OxPalette.orrerySurfaceMuted,
      borderSubtle: OxPalette.orreryBorderSubtle,
      accentInk: OxPalette.orreryAccentInk,
      controlTrack: OxPalette.orreryControlTrack,
      controlThumb: OxPalette.orreryControlThumb,
      rimHighlight: OxPalette.orreryRimHighlight,
      shadowColor: OxPalette.orreryShadow,
      railSurface: OxPalette.orreryRailSurface,
      railDivider: OxPalette.orreryRailDivider,
    ),
    canvasGradient: LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: <Color>[
        OxPalette.orreryCanvasTop,
        OxPalette.orreryCanvas,
        OxPalette.orreryCanvasEnd,
      ],
      stops: <double>[0.0, 0.55, 1.0],
    ),
    cardShadows: <BoxShadow>[
      BoxShadow(
        color: OxPalette.orreryShadow,
        blurRadius: 16,
        offset: Offset(0, 4),
      ),
    ],
    typography: OxTypographyTokens(
      display: TextStyle(
        fontFamily: displayFontFamily,
        fontFamilyFallback: cjkFontFallback,
        fontSize: 36,
        height: 1.12,
        fontWeight: FontWeight.w500,
        letterSpacing: -0.75,
        color: OxPalette.orreryInkPrimary,
      ),
      pageTitle: TextStyle(
        fontFamily: displayFontFamily,
        fontFamilyFallback: cjkFontFallback,
        fontSize: 23,
        height: 1.30,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.45,
        color: OxPalette.orreryInkPrimary,
      ),
      sectionTitle: TextStyle(
        fontFamily: displayFontFamily,
        fontFamilyFallback: cjkFontFallback,
        fontSize: 16,
        height: 1.35,
        fontWeight: FontWeight.w600,
        color: OxPalette.orreryInkPrimary,
      ),
      topBarTitle: TextStyle(
        fontFamily: displayFontFamily,
        fontFamilyFallback: cjkFontFallback,
        fontSize: 18.0,
        height: 1.18,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.25,
        color: OxPalette.orreryInkPrimary,
      ),
      topBarSubtitle: TextStyle(
        fontFamily: monoFontFamily,
        fontFamilyFallback: monoFallback,
        fontSize: 11.0,
        height: 1.25,
        fontWeight: FontWeight.w500,
        letterSpacing: 0.4,
        color: OxPalette.orreryInkMuted,
      ),
      cardTitle: TextStyle(
        fontFamily: displayFontFamily,
        fontFamilyFallback: cjkFontFallback,
        fontSize: 16,
        height: 1.38,
        fontWeight: FontWeight.w600,
        color: OxPalette.orreryInkPrimary,
      ),
      body: TextStyle(
        fontFamily: uiFontFamily,
        fontFamilyFallback: cjkFontFallback,
        fontSize: 15,
        height: 1.65,
        fontWeight: FontWeight.w400,
        color: OxPalette.orreryInkPrimary,
      ),
      bodyMuted: TextStyle(
        fontFamily: uiFontFamily,
        fontFamilyFallback: cjkFontFallback,
        fontSize: 13.5,
        height: 1.55,
        fontWeight: FontWeight.w400,
        color: OxPalette.orreryInkSecondary,
      ),
      bodyReading: TextStyle(
        fontFamily: displayFontFamily,
        fontFamilyFallback: cjkFontFallback,
        fontSize: 15.5,
        height: 1.72,
        fontWeight: FontWeight.w400,
        color: OxPalette.orreryInkPrimary,
      ),
      label: TextStyle(
        fontFamily: uiFontFamily,
        fontFamilyFallback: cjkFontFallback,
        fontSize: 12,
        height: 1.35,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.35,
        color: OxPalette.orreryInkSecondary,
      ),
      mono: TextStyle(
        fontFamily: monoFontFamily,
        fontFamilyFallback: monoFallback,
        fontSize: 12.5,
        height: 1.45,
        fontWeight: FontWeight.w400,
        color: OxPalette.orreryInkPrimary,
      ),
      timestamp: TextStyle(
        fontFamily: monoFontFamily,
        fontFamilyFallback: monoFallback,
        fontSize: 11,
        height: 1.25,
        fontWeight: FontWeight.w400,
        letterSpacing: 0.4,
        color: OxPalette.orreryInkMuted,
      ),
    ),
    spacing: OxSpacingTokens(),
    radius: OxRadiusTokens(),
    glass: OxGlassTokens(blurSigma: 14.0, saturation: 1.06, borderWidth: 0.8),
  );

  static OxThemeTokens of(OxThemeVariant variant) {
    switch (variant) {
      case OxThemeVariant.paperInk:
        return paperInk;
      case OxThemeVariant.obsidianGlass:
        return obsidianGlass;
      case OxThemeVariant.terminalMono:
        return terminalMono;
      case OxThemeVariant.orreryAstral:
        return orreryAstral;
    }
  }

  /// 按当前主题亮度返回系统状态栏与导航栏样式，避免主题切换时闪白或图标反色。
  static SystemUiOverlayStyle systemOverlayStyle(OxThemeTokens tokens) {
    final isDark = tokens.brightness == Brightness.dark;
    return SystemUiOverlayStyle(
      statusBarColor: OxPalette.transparent,
      statusBarIconBrightness: isDark ? Brightness.light : Brightness.dark,
      statusBarBrightness: isDark ? Brightness.dark : Brightness.light,
      systemNavigationBarColor: OxPalette.transparent,
      systemNavigationBarDividerColor: OxPalette.transparent,
      systemNavigationBarContrastEnforced: false,
      systemNavigationBarIconBrightness:
          isDark ? Brightness.light : Brightness.dark,
    );
  }

  static ThemeData toMaterialTheme(OxThemeTokens tokens) {
    final c = tokens.colors;
    final motionEnabled = tokens.motion.stateMs > 0 ||
        tokens.motion.pageEntranceMs > 0;
    final reduceMotion = tokens.motion.pageEntranceMs <= 100 && motionEnabled;
    final PageTransitionsBuilder pageBuilder = OxUnifiedPageTransitionsBuilder(
      motionEnabled: motionEnabled,
      reduceMotion: reduceMotion,
    );
    return ThemeData(
      brightness: tokens.brightness,
      fontFamily: tokens.typography.body.fontFamily ??
          (tokens.id == 'terminal_mono' ? monoFontFamily : uiFontFamily),
      fontFamilyFallback: tokens.typography.body.fontFamilyFallback,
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
            const WidgetStatePropertyAll<Color>(OxPalette.transparent),
        thumbColor: WidgetStateProperty.resolveWith<Color>((states) {
          if (states.contains(WidgetState.disabled)) {
            return c.disabledInk;
          }
          return c.controlThumb;
        }),
        trackColor: WidgetStateProperty.resolveWith<Color>((states) {
          if (states.contains(WidgetState.disabled)) {
            return c.disabledBg;
          }
          if (states.contains(WidgetState.selected)) {
            return c.accent;
          }
          return c.controlTrack;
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
