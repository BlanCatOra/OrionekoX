import 'dart:ui' show Color;

/// 原始色板层（Palette Layer）。
///
/// 全应用内置主题的具体色值集中定义于此文件；
/// 主题映射层（[OxThemes]）引用本文件常量构建语义令牌（[OxColorTokens]），
/// 组件层仅消费语义令牌，不直接引用原始色值。
abstract final class OxPalette {
  // ── 通用透明度 / 中性基准 ──────────────────────────────────────────────
  static const Color transparent = Color(0x00000000);
  static const Color pureWhite = Color(0xFFFFFFFF);
  static const Color pureBlack = Color(0xFF000000);

  // ── 浅色纸墨（Paper Ink）色板 ──────────────────────────────────────────
  static const Color paperCanvas = Color(0xFFFBF9F3);
  static const Color paperCanvasMid = Color(0xFFF8F4EB);
  static const Color paperCanvasEnd = Color(0xFFF3EDE1);
  static const Color paperSurface = Color(0xD9FFFDF8);
  static const Color paperSurfaceElevated = Color(0xFFFDFBF7);
  static const Color paperSurfaceSubtle = Color(0xFFF2ECE1);
  static const Color paperSurfaceMuted = Color(0xFFEFE9DD);
  static const Color paperSurfaceTinted = Color(0xFFF7EFDF);
  static const Color paperSurfaceOverlay = Color(0x7318130E);
  static const Color paperRailSurface = Color(0xFFF0E8DA);
  static const Color paperRailDivider = Color(0xFFD5C9B8);
  static const Color paperReadingSurface = Color(0xFFEEE5D8);
  static const Color paperActionSurface = Color(0xEBFAF6ED);
  static const Color paperInkPrimary = Color(0xFF252019);
  static const Color paperInkSecondary = Color(0xFF554C41);
  static const Color paperInkMuted = Color(0xFF6E6459);
  static const Color paperAccent = Color(0xFF9E3B24);
  static const Color paperAccentInk = Color(0xFF7B311B);
  static const Color paperAccentOn = Color(0xFFFAF6F0);
  static const Color paperAccentSoft = Color(0x1E9E3B24);
  static const Color paperSelectionBg = Color(0x269E3B24);
  static const Color paperBorder = Color(0xFFE3DBCE);
  static const Color paperBorderSubtle = Color(0x1C342B22);
  static const Color paperBorderStrong = Color(0xFF8A7F6B);
  static const Color paperDanger = Color(0xFFB3261E);
  static const Color paperSuccess = Color(0xFF3D6841);
  static const Color paperWarning = Color(0xFFA15C07);
  static const Color paperInfo = Color(0xFF3B6E9C);
  static const Color paperGlassTint = Color(0xEBFCF9F2);
  static const Color paperGlassFallback = Color(0xFFFCF8EF);
  static const Color paperGlassBorder = Color(0xFFE5DCCE);
  static const Color paperGlassHighlight = Color(0xE6FFFFFF);
  static const Color paperRimHighlight = Color(0xC8FFFFFF);
  static const Color paperControlTrack = Color(0x28241E18);
  static const Color paperControlThumb = Color(0xFFFFFCF7);
  static const Color paperDisabledInk = Color(0xFFA8A196);
  static const Color paperDisabledBg = Color(0xFFEBE4D6);
  static const Color paperShadow = Color(0x0E2A2118);

  // ── 深色玻璃（Obsidian Glass）色板 ─────────────────────────────────────
  static const Color obsidianCanvasTop = Color(0xFF0A0C11);
  static const Color obsidianCanvas = Color(0xFF0D0F16);
  static const Color obsidianCanvasEnd = Color(0xFF12141C);
  static const Color obsidianSurface = Color(0xB3161922);
  static const Color obsidianSurfaceElevated = Color(0xCC1E222E);
  static const Color obsidianSurfaceSubtle = Color(0x9912151C);
  static const Color obsidianSurfaceMuted = Color(0xCC171B26);
  static const Color obsidianSurfaceTinted = Color(0x297DA8E8);
  static const Color obsidianSurfaceOverlay = Color(0x8F05070B);
  static const Color obsidianRailSurface = Color(0xFF12151E);
  static const Color obsidianRailDivider = Color(0x38FFFFFF);
  static const Color obsidianReadingSurface = Color(0xFF12151E);
  static const Color obsidianActionSurface = Color(0xCC1E222E);
  static const Color obsidianInkPrimary = Color(0xFFF2F4F8);
  static const Color obsidianInkSecondary = Color(0xFFB4BCCB);
  static const Color obsidianInkMuted = Color(0xFF838CA2);
  static const Color obsidianMonoInk = Color(0xFFE2E8F0);
  static const Color obsidianAccent = Color(0xFF7DA8E8);
  static const Color obsidianAccentOn = Color(0xFF08111F);
  static const Color obsidianAccentSoft = Color(0x247DA8E8);
  static const Color obsidianSelectionBg = Color(0x2E7DA8E8);
  static const Color obsidianBorder = Color(0x1FFFFFFF);
  static const Color obsidianBorderSubtle = Color(0x14FFFFFF);
  static const Color obsidianBorderStrong = Color(0x66FFFFFF);
  static const Color obsidianDanger = Color(0xFFFF6B6B);
  static const Color obsidianSuccess = Color(0xFF4ADE80);
  static const Color obsidianWarning = Color(0xFFFBBF24);
  static const Color obsidianGlassTint = Color(0xB3161922);
  static const Color obsidianGlassFallback = Color(0xFF181A22);
  static const Color obsidianGlassBorder = Color(0x26FFFFFF);
  static const Color obsidianGlassHighlight = Color(0x2EFFFFFF);
  static const Color obsidianRimHighlight = Color(0x24FFFFFF);
  static const Color obsidianControlTrack = Color(0x38F2F4F8);
  static const Color obsidianDisabledInk = Color(0xFF5A6275);
  static const Color obsidianDisabledBg = Color(0xFF1A1D26);
  static const Color obsidianShadow = Color(0x2E000000);

  // ── 深色终端（Terminal Mono）色板 ──────────────────────────────────────
  static const Color terminalCanvasTop = Color(0xFF050705);
  static const Color terminalCanvas = Color(0xFF060806);
  static const Color terminalCanvasMid = Color(0xFF0A0C0A);
  static const Color terminalCanvasEnd = Color(0xFF0E120E);
  static const Color terminalSurface = Color(0xCC0E120E);
  static const Color terminalSurfaceElevated = Color(0xE6151B15);
  static const Color terminalSurfaceSubtle = Color(0xFF0A0D0A);
  static const Color terminalSurfaceMuted = Color(0xFF121712);
  static const Color terminalSurfaceTinted = Color(0x24F59E0B);
  static const Color terminalSurfaceOverlay = Color(0x99020402);
  static const Color terminalRailSurface = Color(0xFF0B0F0B);
  static const Color terminalRailDivider = Color(0xFF2D3C2D);
  static const Color terminalReadingSurface = Color(0xFF0B0F0B);
  static const Color terminalActionSurface = Color(0xFF151B15);
  static const Color terminalInkPrimary = Color(0xFFE2ECE2);
  static const Color terminalInkSecondary = Color(0xFF9BB09B);
  static const Color terminalInkMuted = Color(0xFF6F846F);
  static const Color terminalAccent = Color(0xFFF59E0B);
  static const Color terminalAccentOn = Color(0xFF0A0802);
  static const Color terminalAccentSoft = Color(0x24F59E0B);
  static const Color terminalSelectionBg = Color(0x2EF59E0B);
  static const Color terminalBorder = Color(0xFF253025);
  static const Color terminalBorderSubtle = Color(0xFF1B241B);
  static const Color terminalBorderStrong = Color(0xFF4E6A4E);
  static const Color terminalDanger = Color(0xFFF87171);
  static const Color terminalSuccess = Color(0xFF4ADE80);
  static const Color terminalWarning = Color(0xFFF59E0B);
  static const Color terminalGlassTint = Color(0xCC0E120E);
  static const Color terminalGlassFallback = Color(0xFF0E120E);
  static const Color terminalGlassBorder = Color(0xFF2C3A2C);
  static const Color terminalGlassHighlight = Color(0x1AF59E0B);
  static const Color terminalRimHighlight = Color(0x18F59E0B);
  static const Color terminalControlTrack = Color(0x38E2ECE2);
  static const Color terminalDisabledInk = Color(0xFF4A5C4A);
  static const Color terminalDisabledBg = Color(0xFF101410);
  static const Color terminalShadow = Color(0x28000000);

  // ── 终端专用表面常量（用于全黑 PTY 顶栏与浮层） ────────────────────────
  static const Color ptyBarSurface = Color(0xFF0E0F0D);
  static const Color ptyPopoverSurface = Color(0xEB1E201D);
  static const Color ptyInkPrimary = Color(0xFFE8E5DC);
  static const Color ptyInkMuted = Color(0xFFC2BAAA);
  static const Color ptyBorderSubtle = Color(0x14FFFFFF);
  static const Color ptyBorder = Color(0x26FFFFFF);
}
