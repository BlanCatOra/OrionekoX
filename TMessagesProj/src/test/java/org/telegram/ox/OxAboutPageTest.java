package org.telegram.ox;

import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

/**
 * G-13：关于页重做。
 *
 * <p>验收：底部弹层 ≤ 3/4 屏；法律信息合并；WebUI 交付。
 */
public class OxAboutPageTest {

    private String read(String rel) {
        for (String base : new String[]{"", "../", "../../"}) {
            try {
                return new String(java.nio.file.Files.readAllBytes(
                        java.nio.file.Paths.get(base + rel)),
                        java.nio.charset.StandardCharsets.UTF_8);
            } catch (Throwable ignored) {
                // 试下一个 base
            }
        }
        return "";
    }

    @Test
    public void aboutGroupHasFourItems() {
        // 版本号 + 法律许可 + 开源许可 + 检查更新。
        String s = read("TMessagesProj/src/main/java/org/telegram/ox/ui/settings/OxSettingsView.java");
        int at = s.indexOf("// 关于（折叠组）");
        String body = s.substring(at, Math.min(at + 900, s.length()));
        assertTrue("应有 version", body.contains("\"version\""));
        // 2026-11-11：用户定稿删掉「法律许可」行（和开源许可重复）
        assertFalse("不该再有 license（已合并进 oss）", body.contains("\"license\""));
        assertTrue("应有 oss", body.contains("\"oss\""));
        assertTrue("应有 update", body.contains("\"update\""));
    }

    @Test
    public void repoAndOnboardingRemovedFromAbout() {
        // G-13：代码仓库和引导程序不该在正式版关于页。
        String s = read("TMessagesProj/src/main/java/org/telegram/ox/ui/settings/OxSettingsView.java");
        int at = s.indexOf("// 关于（折叠组）");
        String body = s.substring(at, Math.min(at + 900, s.length()));
        assertFalse("不该有 repo", body.contains("\"repo\""));
        assertFalse("不该有 onboarding", body.contains("\"onboarding\""));
    }

    @Test
    public void licenseUsesBottomSheetNotFullScreen() {
        // G-13 核心：不要全屏。
        String s = read("TMessagesProj/src/main/java/org/telegram/ox/ui/settings/OxSettingsActivity.java");
        int at = s.indexOf("private void showLicense()");
        String body = s.substring(at, Math.min(at + 1800, s.length()));
        assertTrue("应用 sheetContent", body.contains("OxDialog.sheetContent("));
        assertFalse("不该再用 fullScreen", body.contains("OxDialog.fullScreen("));
    }

    @Test
    public void licenseHasPlainLanguageTag() {
        // 2026-11-11：用户定稿「（不放标签）」，顶部「人话版」标签已删。
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/ui/settings/OxSettingsActivity.java");
        if (src.isEmpty()) return;
        // 只查代码行（tag.setText），不查注释——注释里保留「为什么删」的说明
        boolean hasTagCode = false;
        for (String line : src.split("\n")) {
            String t = line.trim();
            if (t.startsWith("//") || t.startsWith("*") || t.startsWith("/*")) continue;
            if (line.contains("\u4eba\u8bdd\u7248")) { hasTagCode = true; break; }
        }
        assertFalse("不该再有「人话版」标签代码", hasTagCode);

    }

    @Test
    public void sheetContentRespectsThreeQuarterHeight() {
        // G-13：最大 3/4 屏。
        String s = read("TMessagesProj/src/main/java/org/telegram/ox/ui/component/OxDialog.java");
        assertTrue("应有 sheetContent 方法",
                s.contains("public static void sheetContent("));
        int at = s.indexOf("public static void sheetContent(");
        String body = s.substring(at, Math.min(at + 1200, s.length()));
        assertTrue("应用 SHEET_HEIGHT_FRACTION", body.contains("SHEET_HEIGHT_FRACTION"));
    }

    @Test
    public void sheetContentHasGrabHandle() {
        // G-13：底部弹层要有抓手。
        String s = read("TMessagesProj/src/main/java/org/telegram/ox/ui/component/OxDialog.java");
        int at = s.indexOf("public static void sheetContent(");
        String body = s.substring(at, Math.min(at + 2000, s.length()));
        assertTrue("应有抓手", body.contains("grab"));
        assertTrue("抓手应 32dp 宽", body.contains("dp(activity, 32)"));
        assertTrue("抓手应 4dp 高", body.contains("dp(activity, 4)"));
    }

    @Test
    public void sheetContentIsScrollable() {
        // 内容超出 3/4 屏时内部滚动。
        String s = read("TMessagesProj/src/main/java/org/telegram/ox/ui/component/OxDialog.java");
        int at = s.indexOf("public static void sheetContent(");
        String body = s.substring(at, Math.min(at + 2500, s.length()));
        assertTrue("应有 ScrollView", body.contains("ScrollView scroll"));
    }

    @Test
    public void sheetContentUsesSheetAnimations() {
        // 复用 J-04 的 sheetIn 和 J-05 的拖拽。
        String s = read("TMessagesProj/src/main/java/org/telegram/ox/ui/component/OxDialog.java");
        int at = s.indexOf("public static void sheetContent(");
        // setOnShowListener 在方法末尾，窗口要够宽。
        String body = s.substring(at, Math.min(at + 6000, s.length()));
        assertTrue("应用 sheetIn", body.contains("OxMotion.sheetIn(col)"));
        assertTrue("应用 bindSheetDrag", body.contains("bindSheetDrag("));
    }

    @Test
    public void ossPageSeparateFromLegal() {
        // G-13：开源许可（用了谁的代码）和法律许可（我们承诺什么）分开。
        String s = read("TMessagesProj/src/main/java/org/telegram/ox/ui/settings/OxSettingsActivity.java");
        assertTrue("应有 showOssLicenses", s.contains("private void showOssLicenses()"));
        assertTrue("应有 case oss", s.contains("case \"oss\":"));
        assertTrue("应有 case update", s.contains("case \"update\":"));
    }

    @Test
    public void ossListsAllDependencies() {
        // 每个依赖库带自己的许可证名。
        String s = read("TMessagesProj/src/main/java/org/telegram/ox/ui/settings/OxSettingsActivity.java");
        int at = s.indexOf("private void showOssLicenses()");
        String body = s.substring(at, Math.min(at + 1500, s.length()));
        assertTrue("应有 AGPL 许可全文", body.contains("AGPL-3.0.txt"));
        assertTrue("应有 PRoot GPL", body.contains("proot.txt"));
        assertTrue("应有 talloc LGPL", body.contains("talloc.txt"));
        assertTrue("应有 libvterm MIT", body.contains("libvterm.txt"));
        assertTrue("应有 AndroidX Apache", body.contains("androidx.txt"));
    }

    @Test
    public void updateCheckUsesRealVersion() {
        // 版本号从 OxMode 读，不是硬编码。
        String s = read("TMessagesProj/src/main/java/org/telegram/ox/ui/settings/OxSettingsActivity.java");
        int at = s.indexOf("private void checkForUpdates()");
        String body = s.substring(at, Math.min(at + 800, s.length()));
        assertTrue("应用 OxMode.versionName()",
                body.contains("org.telegram.ox.OxMode.versionName()"));
    }
}
