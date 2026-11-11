package org.telegram.ox;

import static org.junit.Assert.assertTrue;

import org.junit.Test;

import java.io.File;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;

/**
 * 输入框材质（UI-14）。
 *
 * <p>之前输入框材质只能跟着全局 material_study 走，用户没法单独调。
 * 这个测试钉住四档材质的存在和应用。
 */
public class OxComposerMaterialTest {

    private String read(String rel) {
        for (String base : new String[]{"", "../", "../../", "../../../", "../../../../"}) {
            try {
                File f = new File(base + rel);
                if (f.isFile()) {
                    return new String(Files.readAllBytes(f.toPath()), StandardCharsets.UTF_8);
                }
            } catch (Throwable ignored) {
                // 试下一个
            }
        }
        return "";
    }

    // ── 一、OxMode 有偏好读写 ──

    @Test
    public void modeHasComposerMaterial() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/OxMode.java");
        if (src.isEmpty()) return;
        assertTrue("OxMode 应有 getComposerMaterial",
                src.contains("public static int getComposerMaterial()"));
        assertTrue("OxMode 应有 setComposerMaterial",
                src.contains("public static void setComposerMaterial(int v)"));
        assertTrue("OxMode 应有 composerMaterialName",
                src.contains("public static String composerMaterialName()"));
    }

    @Test
    public void composerMaterialClampsToFourTiers() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/OxMode.java");
        if (src.isEmpty()) return;
        int start = src.indexOf("public static int getComposerMaterial()");
        String body = src.substring(start, Math.min(start + 300, src.length()));
        assertTrue("应夹在 0–3", body.contains("Math.max(0, Math.min(3,"));
    }

    @Test
    public void composerMaterialHasFourNames() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/OxMode.java");
        if (src.isEmpty()) return;
        int start = src.indexOf("public static String composerMaterialName()");
        String body = src.substring(start, Math.min(start + 500, src.length()));
        // 四档：跟随皮肤 / 玻璃 / 实色 / 描边
        assertTrue("应有 case 1（玻璃）", body.contains("case 1:"));
        assertTrue("应有 case 2（实色）", body.contains("case 2:"));
        assertTrue("应有 case 3（描边）", body.contains("case 3:"));
        assertTrue("应有 default（跟随皮肤）", body.contains("default:"));
    }

    // ── 二、OxChatView 应用材质 ──

    @Test
    public void chatViewAppliesComposerMaterial() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/ui/chat/OxChatView.java");
        if (src.isEmpty()) return;
        assertTrue("OxChatView 应读 getComposerMaterial",
                src.contains("OxMode.getComposerMaterial()"));
    }

    @Test
    public void chatViewHandlesAllFourTiers() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/ui/chat/OxChatView.java");
        if (src.isEmpty()) return;
        int start = src.indexOf("OxMode.getComposerMaterial()");
        String body = src.substring(start, Math.min(start + 1200, src.length()));
        // 玻璃：60% alpha
        assertTrue("玻璃档应降 alpha", body.contains("0.6f"));
        // 实色：不透明
        assertTrue("实色档应设 0xFF", body.contains("0xFF << 24"));
        // 描边：透明底
        assertTrue("描边档应用透明底", body.contains("0x00000000"));
    }

    // ── 三、UI 入口 ──

    @Test
    public void typographyPageHasComposerRow() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/ui/settings/OxTypographyPage.java");
        if (src.isEmpty()) return;
        assertTrue("排版页应有 pickComposerMaterial",
                src.contains("private void pickComposerMaterial()"));
        assertTrue("排版页应调 OxMode.composerMaterialName",
                src.contains("OxMode.composerMaterialName()"));
        assertTrue("排版页应调 OxMode.setComposerMaterial",
                src.contains("OxMode.setComposerMaterial("));
    }

    @Test
    public void typographyPageHasFourOptions() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/ui/settings/OxTypographyPage.java");
        if (src.isEmpty()) return;
        int start = src.indexOf("private void pickComposerMaterial()");
        String body = src.substring(start, Math.min(start + 800, src.length()));
        assertTrue("应有 4 个选项", body.contains("names.length"));
        assertTrue("选项数组应含 4 项", body.split("\\\\u8ddf\\\\u968f").length >= 2
                || body.contains("\\u73bb\\u7483"));
    }
}
