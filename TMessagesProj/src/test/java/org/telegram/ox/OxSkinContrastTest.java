package org.telegram.ox;

import org.json.JSONObject;
import org.junit.Test;

import java.io.File;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;

import static org.junit.Assert.*;

/**
 * 18 皮肤的状态对比度（O05.研究1）。
 *
 * <p>WCAG 2.1 AA 门槛：正文 4.5:1，三级字/弱化字 3:1。这条测试把
 * 「18 皮肤状态对比度」从一次性审计变成常驻门禁——改皮肤时如果哪一对
 * 掉到门槛以下，这里会直接失败。
 *
 * <p>覆盖的配对：正文/页面底、正文/卡片、次级字/卡片、三级字/卡片、
 * 强调文字/卡片、强调底上的字、错误色/卡片、错误底上的字、成功色/卡片、
 * 成功底上的字、警告色/卡片、警告底上的字、信息色/卡片、信息底上的字、
 * 链接/卡片。
 */
public class OxSkinContrastTest {

    private static final String[][] PAIRS = {
            // fg, bg, 最低对比度
            {"text", "bg", "4.5"},
            {"text", "surface", "4.5"},
            {"textSecondary", "surface", "4.5"},
            {"textTertiary", "surface", "3.0"},
            {"accentText", "surface", "4.5"},
            {"onAccent", "accent", "4.5"},
            {"error", "surface", "4.5"},
            {"onError", "error", "4.5"},
            {"success", "surface", "4.5"},
            {"onSuccess", "success", "4.5"},
            {"warning", "surface", "4.5"},
            {"onWarning", "warning", "4.5"},
            {"info", "surface", "4.5"},
            {"onInfo", "info", "4.5"},
            {"link", "surface", "4.5"},
    };

    private static int[] rgb(String hex) {
        String h = hex.startsWith("#") ? hex.substring(1) : hex;
        if (h.length() == 8) h = h.substring(0, 6);
        return new int[]{
                Integer.parseInt(h.substring(0, 2), 16),
                Integer.parseInt(h.substring(2, 4), 16),
                Integer.parseInt(h.substring(4, 6), 16)};
    }

    private static double relLum(int[] rgb) {
        double[] c = new double[3];
        for (int i = 0; i < 3; i++) {
            double v = rgb[i] / 255.0;
            c[i] = v <= 0.03928 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4);
        }
        return 0.2126 * c[0] + 0.7152 * c[1] + 0.0722 * c[2];
    }

    private static double contrast(String a, String b) {
        double la = relLum(rgb(a)), lb = relLum(rgb(b));
        double hi = Math.max(la, lb), lo = Math.min(la, lb);
        return (hi + 0.05) / (lo + 0.05);
    }

    /** 找到 all-skins.json。单测工作目录是模块根，往上找两三级。 */
    private static File skinsFile() {
        String[] candidates = {
                "src/main/assets/oxskin/all-skins.json",
                "TMessagesProj/src/main/assets/oxskin/all-skins.json",
                "../TMessagesProj/src/main/assets/oxskin/all-skins.json",
        };
        for (String p : candidates) {
            File f = new File(p);
            if (f.isFile()) return f;
        }
        // 从当前目录往上找
        File dir = new File(".").getAbsoluteFile();
        for (int i = 0; i < 5 && dir != null; i++) {
            File f = new File(dir, "TMessagesProj/src/main/assets/oxskin/all-skins.json");
            if (f.isFile()) return f;
            dir = dir.getParentFile();
        }
        return null;
    }

    @Test public void allEighteenSkinsMeetContrastThresholds() throws Exception {
        File f = skinsFile();
        assertNotNull("找不到 all-skins.json", f);
        JSONObject root = new JSONObject(
                new String(Files.readAllBytes(f.toPath()), StandardCharsets.UTF_8));

        assertEquals("皮肤数应是 18", 18, root.length());

        StringBuilder failures = new StringBuilder();
        int checked = 0;
        for (java.util.Iterator<String> it = root.keys(); it.hasNext(); ) {
            String sid = it.next();
            JSONObject color = root.getJSONObject(sid)
                    .getJSONObject("tokens").getJSONObject("color");
            for (String[] pair : PAIRS) {
                String fg = pair[0], bg = pair[1];
                double need = Double.parseDouble(pair[2]);
                if (!color.has(fg) || !color.has(bg)) continue;
                String fgHex = color.getString(fg), bgHex = color.getString(bg);
                if (fgHex.startsWith("rgba") || bgHex.startsWith("rgba")) continue;
                checked++;
                double ratio = contrast(fgHex, bgHex);
                if (ratio < need) {
                    failures.append(String.format(
                            "%n  %s: %s(%s) on %s(%s) = %.2f, 需 %.1f",
                            sid, fg, fgHex, bg, bgHex, ratio, need));
                }
            }
        }

        assertTrue("应检查到至少 200 个配对，实际 " + checked, checked >= 200);
        assertEquals("对比度不达标的配对：" + failures, 0, failures.length());
    }

    /** 每个皮肤都必须有完整的核心 token 集合。 */
    @Test public void everySkinHasCoreTokens() throws Exception {
        File f = skinsFile();
        assertNotNull(f);
        JSONObject root = new JSONObject(
                new String(Files.readAllBytes(f.toPath()), StandardCharsets.UTF_8));

        String[] required = {"bg", "surface", "text", "textSecondary", "textTertiary",
                "accent", "onAccent", "accentText", "error", "onError",
                "success", "onSuccess", "warning", "onWarning", "info", "onInfo", "link"};

        StringBuilder missing = new StringBuilder();
        for (java.util.Iterator<String> it = root.keys(); it.hasNext(); ) {
            String sid = it.next();
            JSONObject color = root.getJSONObject(sid)
                    .getJSONObject("tokens").getJSONObject("color");
            for (String tok : required) {
                if (!color.has(tok)) missing.append("\n  ").append(sid).append(": ").append(tok);
            }
        }
        assertEquals("缺 token：" + missing, 0, missing.length());
    }

    /** 每个皮肤都要声明 light 或 dark 模式。 */
    @Test public void everySkinDeclaresMode() throws Exception {
        File f = skinsFile();
        assertNotNull(f);
        JSONObject root = new JSONObject(
                new String(Files.readAllBytes(f.toPath()), StandardCharsets.UTF_8));

        int light = 0, dark = 0;
        for (java.util.Iterator<String> it = root.keys(); it.hasNext(); ) {
            String sid = it.next();
            String mode = root.getJSONObject(sid).getJSONObject("meta").optString("mode", "");
            assertTrue(sid + " 的 mode 应是 light 或 dark，实际「" + mode + "」",
                    "light".equals(mode) || "dark".equals(mode));
            if ("light".equals(mode)) light++; else dark++;
        }
        assertEquals("浅色皮肤数", 9, light);
        assertEquals("深色皮肤数", 9, dark);
    }

    /** 对比度函数自身的正确性：黑白 21:1，同色 1:1。 */
    @Test public void contrastMathIsCorrect() {
        assertEquals(21.0, contrast("#000000", "#FFFFFF"), 0.01);
        assertEquals(1.0, contrast("#808080", "#808080"), 0.01);
        // 对称
        assertEquals(contrast("#123456", "#ABCDEF"), contrast("#ABCDEF", "#123456"), 0.001);
    }
}
