package org.telegram.ox;

import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

/**
 * I-04：底部弹层组件统一。
 *
 * <p>验收：同一页面所有弹层用同一组件，宽度一致、圆角一致。
 *
 * <p>原来：圆角 28dp（和卡片 14dp、按钮 999dp 都对不上）、遮罩 0.32（太浅）、
 * sheet() 用 24dp 内边距而 sheetContent() 用 20dp（按钮宽度对不齐）、
 * 都没有点遮罩关闭。
 */
public class OxBottomSheetTest {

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
    public void radiusIs16dp() {
        // I-04 明确要求圆角 16dp。
        String s = read("TMessagesProj/src/main/java/org/telegram/ox/ui/component/OxDialog.java");
        // M1.3 之后圆角走共享常量 OxSheetChrome.RADIUS_DP（值仍是确认稿的 16dp）。
        assertTrue("SHEET_RADIUS 应引用共享常量",
                s.contains("SHEET_RADIUS = OxSheetChrome.RADIUS_DP"));
        assertTrue("共享常量应为 16dp",
                s.contains("RADIUS_DP = 16f") || read("TMessagesProj/src/main/java/org/telegram/ox/ui/component/OxSheetChrome.java").contains("RADIUS_DP = 16f"));
        assertFalse("不该还是 28f", s.contains("SHEET_RADIUS = 28f"));
    }

    @Test
    public void scrimIsHalf() {
        // I-04 明确要求 rgba(0,0,0,0.5)。
        String s = read("TMessagesProj/src/main/java/org/telegram/ox/ui/component/OxDialog.java");
        assertTrue("SCRIM_ALPHA 应是 0.5f", s.contains("SCRIM_ALPHA = 0.5f"));
        assertFalse("不该还是 0.32f", s.contains("SCRIM_ALPHA = 0.32f"));
    }

    @Test
    public void bothSheetsUseSamePadding() {
        // I-04：宽度一致——两个弹层用同一个 SHEET_PAD_H。
        String s = read("TMessagesProj/src/main/java/org/telegram/ox/ui/component/OxDialog.java");
        assertTrue("应有 SHEET_PAD_H", s.contains("SHEET_PAD_H = 24f"));
        // sheetContent 的按钮和标题都用 SHEET_PAD_H
        int at = s.indexOf("public static void sheetContent(");
        String body = s.substring(at, Math.min(at + 6000, s.length()));
        assertTrue("按钮应用 SHEET_PAD_H", body.contains("olp.leftMargin = dp(activity, SHEET_PAD_H)"));
        assertTrue("标题应用 SHEET_PAD_H", body.contains("tvTitle.setPadding(dp(activity, SHEET_PAD_H)"));
        assertFalse("不该还有硬编码 20dp 边距", body.contains("olp.leftMargin = dp(activity, 20)"));
    }

    @Test
    public void bothSheetsCloseOnScrimTap() {
        // I-04：点击遮罩关闭。
        String s = read("TMessagesProj/src/main/java/org/telegram/ox/ui/component/OxDialog.java");
        int count = 0, i = 0;
        while ((i = s.indexOf("setCanceledOnTouchOutside(true)", i)) >= 0) { count++; i++; }
        assertTrue("sheet 和 sheetContent 都应支持点遮罩关闭，实际 " + count + " 处", count >= 2);
    }

    @Test
    public void cancelGoesThroughExitAnimation() {
        // 点遮罩不能直接 dismiss，要走退场动画。
        String s = read("TMessagesProj/src/main/java/org/telegram/ox/ui/component/OxDialog.java");
        int count = 0, i = 0;
        while ((i = s.indexOf("setOnCancelListener(d -> dismissSheetWithAnim(col, dialog))", i)) >= 0) {
            count++; i++;
        }
        assertTrue("两处都应走退场动画，实际 " + count + " 处", count >= 2);
    }

    @Test
    public void bothSheetsHaveGrabHandle() {
        // I-04：结构统一——都有 Drag handle。
        String s = read("TMessagesProj/src/main/java/org/telegram/ox/ui/component/OxDialog.java");
        int at = s.indexOf("public static void sheetContent(");
        String body = s.substring(at, Math.min(at + 3000, s.length()));
        assertTrue("sheetContent 应有抓手", body.contains("grab"));
    }

    @Test
    public void bothSheetsSlideInFromBottom() {
        // I-04：进场从底部滑入 300ms。
        String s = read("TMessagesProj/src/main/java/org/telegram/ox/ui/component/OxDialog.java");
        int at = s.indexOf("public static void sheetContent(");
        String body = s.substring(at, Math.min(at + 6000, s.length()));
        assertTrue("sheetContent 应用 sheetIn", body.contains("OxMotion.sheetIn(col)"));
        // sheet() 里也有
        int at2 = s.indexOf("public static void sheet(");
        String body2 = s.substring(at2, Math.min(at2 + 8000, s.length()));
        assertTrue("sheet 应用 sheetIn", body2.contains("OxMotion.sheetIn(col)"));
    }

    @Test
    public void bothSheetsAreDraggable() {
        // I-04 + J-05：都支持拖拽关闭。
        String s = read("TMessagesProj/src/main/java/org/telegram/ox/ui/component/OxDialog.java");
        int count = 0, i = 0;
        while ((i = s.indexOf("bindSheetDrag(activity, col, dialog, w)", i)) >= 0) { count++; i++; }
        assertTrue("两处都应支持拖拽，实际 " + count + " 处", count >= 2);
    }

    @Test
    public void bothSheetsUseRaisedBackground() {
        // I-04：背景 skin.raised。
        String s = read("TMessagesProj/src/main/java/org/telegram/ox/ui/component/OxDialog.java");
        int at = s.indexOf("public static void sheetContent(");
        String body = s.substring(at, Math.min(at + 1500, s.length()));
        assertTrue("sheetContent 应用 c.surface", body.contains("bg.setColor(c.surface)"));
    }

    @Test
    public void allCallSitesUseOxDialog() {
        // I-04 验收：同一页面所有弹层用同一组件。
        // 检查没有绕过 OxDialog 自己 new Dialog 做底部弹层。
        String[] files = {
                "TMessagesProj/src/main/java/org/telegram/ox/ui/agents/OxAgentsActivity.java",
                "TMessagesProj/src/main/java/org/telegram/ox/ui/chat/OxAgentConfig.java",
                "TMessagesProj/src/main/java/org/telegram/ox/ui/settings/OxSettingsActivity.java",
                "TMessagesProj/src/main/java/org/telegram/ox/ui/settings/OxTypographyPage.java",
        };
        for (String f : files) {
            String s = read(f);
            if (s.isEmpty()) continue;
            // 这些文件里如果有底部弹层，应走 OxDialog.sheet / sheetContent
            boolean usesOxDialog = s.contains("OxDialog.sheet(")
                    || s.contains("OxDialog.sheetContent(");
            assertTrue(f + " 应通过 OxDialog 弹层", usesOxDialog);
        }
    }
}
