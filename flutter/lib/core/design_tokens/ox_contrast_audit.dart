import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';

class OxContrastEntry {
  const OxContrastEntry({
    required this.themeName,
    required this.pairName,
    required this.foreground,
    required this.background,
    required this.ratio,
    required this.target,
    required this.passed,
    this.note,
  });

  final String themeName;
  final String pairName;
  final Color foreground;
  final Color background;
  final double ratio;
  final double target;
  final bool passed;
  final String? note;
}

/// WCAG 2.1 相对亮度、Alpha 叠层合成与语义色对比度审计工具。
class OxContrastAudit {
  static double _linearize(int channel) {
    final c = channel / 255.0;
    return c <= 0.03928 ? c / 12.92 : math.pow((c + 0.055) / 1.055, 2.4).toDouble();
  }

  static double relativeLuminance(Color color) {
    final r = _linearize((color.r * 255.0).round());
    final g = _linearize((color.g * 255.0).round());
    final b = _linearize((color.b * 255.0).round());
    return 0.2126 * r + 0.7152 * g + 0.0722 * b;
  }

  static double contrastRatio(Color foreground, Color background) {
    final fg = foreground.a < 1.0 ? alphaComposite(foreground, background) : foreground;
    final l1 = relativeLuminance(fg);
    final l2 = relativeLuminance(background);
    final lighter = math.max(l1, l2);
    final darker = math.min(l1, l2);
    return (lighter + 0.05) / (darker + 0.05);
  }

  /// 将半透明前景色按 Porter-Duff SrcOver 合成到不透明背景色上。
  static Color alphaComposite(Color fg, Color bg) {
    final a = fg.a;
    final inv = 1.0 - a;
    final r = ((fg.r * a + bg.r * inv) * 255.0).round().clamp(0, 255);
    final g = ((fg.g * a + bg.g * inv) * 255.0).round().clamp(0, 255);
    final b = ((fg.b * a + bg.b * inv) * 255.0).round().clamp(0, 255);
    return Color.fromARGB(255, r, g, b);
  }

  static List<OxContrastEntry> auditTheme(
    OxThemeTokens tokens, {
    required String name,
  }) {
    final c = tokens.colors;
    final glassComposite = alphaComposite(c.glassTint, c.canvas);
    final brightWallpaperGlass = alphaComposite(c.glassFallback, const Color(0xFFFFFFFF));
    final darkWallpaperGlass = alphaComposite(c.glassFallback, const Color(0xFF0A0B10));
    final texturedWallpaperGlass = alphaComposite(c.glassFallback, const Color(0xFF7A8090));

    OxContrastEntry check(
      String pairName,
      Color fg,
      Color bg,
      double target, {
      String? note,
    }) {
      final ratio = contrastRatio(fg, bg);
      return OxContrastEntry(
        themeName: name,
        pairName: pairName,
        foreground: fg,
        background: bg,
        ratio: ratio,
        target: target,
        passed: ratio >= target,
        note: note,
      );
    }

    return [
      check('inkPrimary / canvas', c.inkPrimary, c.canvas, 4.5),
      check('inkSecondary / canvas', c.inkSecondary, c.canvas, 4.5),
      check('inkPrimary / readingSurface', c.inkPrimary, c.readingSurface, 4.5),
      check('inkPrimary / glassComposite', c.inkPrimary, glassComposite, 4.5),
      check('borderStrong / canvas', c.borderStrong, c.canvas, 3.0),
      check('focusRing / canvas', c.focusRing, c.canvas, 3.0),
      check('accent / canvas', c.accent, c.canvas, 3.0),
      check('danger / canvas', c.danger, c.canvas, 3.0),
      check(
        'inkPrimary / brightWallpaperGlass',
        c.inkPrimary,
        brightWallpaperGlass,
        4.5,
        note: '最亮壁纸下通过 glassFallback 遮罩保证阅读对比度',
      ),
      check(
        'inkPrimary / darkWallpaperGlass',
        c.inkPrimary,
        darkWallpaperGlass,
        4.5,
        note: '最暗壁纸下通过 glassFallback 遮罩保证阅读对比度',
      ),
      check(
        'inkPrimary / texturedWallpaperGlass',
        c.inkPrimary,
        texturedWallpaperGlass,
        4.5,
        note: '高纹理中灰壁纸下合成对比度',
      ),
    ];
  }

  static List<OxContrastEntry> auditAllThemes() {
    return [
      ...auditTheme(OxThemes.obsidianGlass, name: 'obsidianGlass'),
      ...auditTheme(OxThemes.paperInk, name: 'paperInk'),
      ...auditTheme(OxThemes.terminalMono, name: 'terminalMono'),
    ];
  }
}
