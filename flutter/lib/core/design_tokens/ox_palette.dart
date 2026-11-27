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
  static const Color paperCanvas = Color(0xFFEEE8DB);
  static const Color paperCanvasMid = Color(0xFFEBE4D6);
  static const Color paperCanvasEnd = Color(0xFFE7DFCF);
  static const Color paperSurface = Color(0xFFFFFDF9);
  static const Color paperSurfaceElevated = Color(0xFFFFFFFF);
  static const Color paperSurfaceSubtle = Color(0xFFF5F0E6);
  static const Color paperSurfaceMuted = Color(0xFFE8E0D1);
  static const Color paperSurfaceTinted = Color(0xFFF7E7DE);
  static const Color paperSurfaceOverlay = Color(0x6618130E);
  static const Color paperRailSurface = Color(0xFFE9E1D2);
  static const Color paperRailDivider = Color(0xFFD5C8B5);
  static const Color paperReadingSurface = Color(0xFFF4EFE4);
  static const Color paperActionSurface = Color(0xF5F4EFE5);
  static const Color paperInkPrimary = Color(0xFF1E1914);
  static const Color paperInkSecondary = Color(0xFF3F372F);
  static const Color paperInkMuted = Color(0xFF4F463D);
  static const Color paperAccent = Color(0xFF9E3B24);
  static const Color paperAccentInk = Color(0xFF7C2A17);
  static const Color paperAccentOn = Color(0xFFFFFFFF);
  static const Color paperAccentSoft = Color(0x1C9E3B24);
  static const Color paperSelectionBg = Color(0x249E3B24);
  static const Color paperBorder = Color(0xFFD7CDBA);
  static const Color paperBorderSubtle = Color(0xFFE5DDD0);
  static const Color paperBorderStrong = Color(0xFF7B7060);
  static const Color paperDanger = Color(0xFFB3261E);
  static const Color paperSuccess = Color(0xFF245B32);
  static const Color paperWarning = Color(0xFF6B3800);
  static const Color paperInfo = Color(0xFF475C72);
  static const Color paperGlassTint = Color(0xF2FCF9F2);
  static const Color paperGlassFallback = Color(0xFFFFFDF9);
  static const Color paperGlassBorder = Color(0xFFD8CEBC);
  static const Color paperGlassHighlight = Color(0xE6FFFFFF);
  static const Color paperRimHighlight = Color(0xD9FFFFFF);
  static const Color paperControlTrack = Color(0xFF9A9080);
  static const Color paperControlThumb = Color(0xFFFFFFFF);
  static const Color paperDisabledInk = Color(0xFF70675C);
  static const Color paperDisabledBg = Color(0xFFE4DCCD);
  static const Color paperShadow = Color(0x1248321A);

  // ── 深色玻璃（Obsidian Glass）色板 ─────────────────────────────────────
  static const Color obsidianCanvasTop = Color(0xFF0E1525);
  static const Color obsidianCanvas = Color(0xFF0B0F1A);
  static const Color obsidianCanvasEnd = Color(0xFF090C14);
  static const Color obsidianSurface = Color(0xE6161C2B);
  static const Color obsidianSurfaceElevated = Color(0xF220283D);
  static const Color obsidianSurfaceSubtle = Color(0xCC101522);
  static const Color obsidianSurfaceMuted = Color(0xFF0E1320);
  static const Color obsidianSurfaceTinted = Color(0x2B4C84E8);
  static const Color obsidianSurfaceOverlay = Color(0x9405070B);
  static const Color obsidianRailSurface = Color(0xFF101523);
  static const Color obsidianRailDivider = Color(0x38FFFFFF);
  static const Color obsidianReadingSurface = Color(0xFF0E1320);
  static const Color obsidianActionSurface = Color(0xE6141A29);
  static const Color obsidianInkPrimary = Color(0xFFF5F7FC);
  static const Color obsidianInkSecondary = Color(0xFFC5CDDE);
  static const Color obsidianInkMuted = Color(0xFF9EA8BE);
  static const Color obsidianMonoInk = Color(0xFFE2E8F0);
  static const Color obsidianAccent = Color(0xFF366BD4);
  static const Color obsidianAccentInk = Color(0xFF8AB5FA);
  static const Color obsidianAccentOn = Color(0xFFFFFFFF);
  static const Color obsidianAccentSoft = Color(0x294C84E8);
  static const Color obsidianSelectionBg = Color(0x334C84E8);
  static const Color obsidianBorder = Color(0x33FFFFFF);
  static const Color obsidianBorderSubtle = Color(0x1EFFFFFF);
  static const Color obsidianBorderStrong = Color(0x6BFFFFFF);
  static const Color obsidianDanger = Color(0xFFFF6B6B);
  static const Color obsidianSuccess = Color(0xFF4ADE80);
  static const Color obsidianWarning = Color(0xFFFBBF24);
  static const Color obsidianGlassTint = Color(0xE0171E2E);
  static const Color obsidianGlassFallback = Color(0xFF171E2E);
  static const Color obsidianGlassBorder = Color(0x36FFFFFF);
  static const Color obsidianGlassHighlight = Color(0x38FFFFFF);
  static const Color obsidianRimHighlight = Color(0x30FFFFFF);
  static const Color obsidianControlTrack = Color(0x2CE8EEF8);
  static const Color obsidianDisabledInk = Color(0xFF7B859C);
  static const Color obsidianDisabledBg = Color(0xFF1A2030);
  static const Color obsidianShadow = Color(0x38000000);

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
  static const Color terminalInkMuted = Color(0xFF859D85);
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

  // ── 星仪素纸（Orrery Astral）色板：美术馆素白纸 × 碳墨衬线 × 极细银灰分割 ──
  static const Color orreryCanvasTop = Color(0xFFF4F3EE);
  static const Color orreryCanvas = Color(0xFFF0EFE9);
  static const Color orreryCanvasEnd = Color(0xFFEBEAE3);
  static const Color orrerySurface = Color(0xFFFFFFFF);
  static const Color orrerySurfaceElevated = Color(0xFFFFFFFF);
  static const Color orrerySurfaceSubtle = Color(0xFFF2F1EC);
  static const Color orrerySurfaceMuted = Color(0xFFE5E4DD);
  static const Color orrerySurfaceTinted = Color(0xFFECEBE5);
  static const Color orrerySurfaceOverlay = Color(0x52141412);
  static const Color orreryRailSurface = Color(0xFFF2F1EC);
  static const Color orreryRailDivider = Color(0xFFE0DFD8);
  static const Color orreryReadingSurface = Color(0xFFF8F7F4);
  static const Color orreryActionSurface = Color(0xF5F7F6F3);
  static const Color orreryInkPrimary = Color(0xFF181816);
  static const Color orreryInkSecondary = Color(0xFF42413D);
  static const Color orreryInkMuted = Color(0xFF595852);
  static const Color orreryAccent = Color(0xFF232320);
  static const Color orreryAccentInk = Color(0xFF181816);
  static const Color orreryAccentOn = Color(0xFFFFFFFF);
  static const Color orreryAccentSoft = Color(0x14181816);
  static const Color orrerySelectionBg = Color(0x1C181816);
  static const Color orreryBorder = Color(0xFFDFDED8);
  static const Color orreryBorderSubtle = Color(0xFFEBEAE5);
  static const Color orreryBorderStrong = Color(0xFF6B6A64);
  static const Color orreryDanger = Color(0xFF9E2B25);
  static const Color orrerySuccess = Color(0xFF2B5C43);
  static const Color orreryWarning = Color(0xFF7A4D10);
  static const Color orreryInfo = Color(0xFF475569);
  static const Color orreryGlassTint = Color(0xD9FFFFFF);
  static const Color orreryGlassFallback = Color(0xFFFFFFFF);
  static const Color orreryGlassBorder = Color(0xFFE2E1DC);
  static const Color orreryGlassHighlight = Color(0xF0FFFFFF);
  static const Color orreryRimHighlight = Color(0xE6FFFFFF);
  static const Color orreryControlTrack = Color(0xFF9A9991);
  static const Color orreryControlThumb = Color(0xFFFFFFFF);
  static const Color orreryDisabledInk = Color(0xFF83827C);
  static const Color orreryDisabledBg = Color(0xFFEAE9E3);
  static const Color orreryShadow = Color(0x0D141412);

  // ── 终端专用表面常量（用于全黑 PTY 顶栏与浮层） ────────────────────────
  static const Color ptyCanvas = Color(0xFF0B0C0B);
  static const Color ptyBarSurface = Color(0xFF0E0F0D);
  static const Color ptyPopoverSurface = Color(0xEB1E201D);
  static const Color ptyInkPrimary = Color(0xFFE8E5DC);
  static const Color ptyInkMuted = Color(0xFFC2BAAA);
  static const Color ptyBorderSubtle = Color(0x14FFFFFF);
  static const Color ptyBorder = Color(0x26FFFFFF);
}
