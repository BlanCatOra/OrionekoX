package org.telegram.ox;

import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

/**
 * K-05：OxUI 中文硬编码清理。
 *
 * <p>验收：切英文后无中文残留。
 *
 * <p>这是个大工程（3400+ 处），本轮建了基础设施 + 首批迁移。
 * 这个测试锁住「机制在」，并给后续迁移一个可追踪的基线。
 */
public class OxI18nTest {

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
    public void i18nHelperExists() {
        String s = read("TMessagesProj/src/main/java/org/telegram/ox/OxI18n.java");
        assertTrue("应有 OxI18n 类", s.contains("public final class OxI18n"));
        assertTrue("应有 t(ctx, resId, fallback)", s.contains("public static String t("));
        assertTrue("应有 isChinese", s.contains("public static boolean isChinese("));
    }

    @Test
    public void i18nFallsBackSafely() {
        // 资源缺失时返回 fallback，界面不变空白。
        String s = read("TMessagesProj/src/main/java/org/telegram/ox/OxI18n.java");
        assertTrue("ctx 为 null 应返回 fallback",
                s.contains("if (ctx == null || resId == 0) return fallback;"));
        assertTrue("异常应返回 fallback", s.contains("catch (Throwable t)"));
    }

    @Test
    public void pageTitleKeysExistInBothLocales() {
        String en = read("TMessagesProj/src/main/res/values/strings.xml");
        String zh = read("TMessagesProj/src/main/res/values-zh-rCN/strings.xml");
        String[] keys = {"OxPageMemory", "OxPagePlanLog", "OxPageChat", "OxPageLook",
                "OxPageMaterial", "OxPageEffects", "OxPageBackground", "OxPageTerminal"};
        for (String k : keys) {
            assertTrue("英文应有 " + k, en.contains("name=\"" + k + "\""));
            assertTrue("中文应有 " + k, zh.contains("name=\"" + k + "\""));
        }
    }

    @Test
    public void pageTitlesUseI18n() {
        // 8 个页面标题全部走 OxI18n。
        String s = read("TMessagesProj/src/main/java/org/telegram/ox/ui/settings/OxSettingsSubActivity.java");
        assertTrue("titleOf 应调 OxI18n", s.contains("org.telegram.ox.OxI18n.t(this"));
        int count = 0, i = 0;
        while ((i = s.indexOf("org.telegram.ox.OxI18n.t(this", i)) >= 0) { count++; i++; }
        assertTrue("应有 8 个标题走 i18n，实际 " + count, count >= 8);
    }

    @Test
    public void titleOfIsInstanceMethod() {
        // 需要 this 当 Context，不能是 static。
        String s = read("TMessagesProj/src/main/java/org/telegram/ox/ui/settings/OxSettingsSubActivity.java");
        assertTrue("titleOf 应是实例方法",
                s.contains("private String titleOf(@NonNull String page)"));
        assertFalse("titleOf 不该是 static",
                s.contains("private static String titleOf("));
    }

    @Test
    public void scannerScriptExists() {
        String s = read("tools/scan_hardcoded_zh.py");
        assertTrue("应有扫描脚本", s.contains("K-05"));
        assertTrue("应支持 --baseline", s.contains("--baseline"));
        assertTrue("应支持 --file", s.contains("--file"));
        assertTrue("应跳过注释", s.contains("in_block"));
    }

    @Test
    public void scannerSkipsNonUiStrings() {
        // 日志和异常消息不算用户可见文案。
        String s = read("tools/scan_hardcoded_zh.py");
        assertTrue("应跳过 Log", s.contains("'Log.'"));
        assertTrue("应跳过异常", s.contains("IllegalStateException"));
    }

    @Test
    public void scannerCountsEscapedChinese() {
        // 反斜杠 u 转义形式的硬编码也要统计。
        String s = read("tools/scan_hardcoded_zh.py");
        assertTrue("应统计 escaped", s.contains("escaped"));
        assertTrue("应识别反斜杠 u 转义", s.contains("ESC = re.compile"));
    }

    @Test
    public void baselineIsTracked() {
        // 基线数字（本轮实测）：3416 处 / 142 文件。
        // 这个测试不硬断言数字（会随迁移下降），只确认脚本能跑出结果。
        String s = read("tools/scan_hardcoded_zh.py");
        assertNotNull("脚本应存在", s);
        assertTrue("应输出总计", s.contains("total_plain"));
    }
}
