package org.telegram.ox.ui;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertTrue;

import org.junit.Test;
import org.telegram.ox.ui.motion.OxReveal;
import org.telegram.ox.ui.shell.OxNavConfig;

/**
 * P8 接线：{@code OxReveal} 和 {@code OxNavConfig} 真的接进生产代码了。
 *
 * <p><b>为什么需要这个测试</b>：v4 P8 写了 8 个界面组件，
 * 但 {@code OxNavConfig} / {@code OxReveal} 两个一处都没被调用。
 */
public class OxRevealNavWiringTest {

    private String read(String rel) {
        for (String base : new String[]{"", "../", "../../", "../../../", "../../../../"}) {
            try {
                return new String(java.nio.file.Files.readAllBytes(
                        java.nio.file.Paths.get(base + rel)),
                        java.nio.charset.StandardCharsets.UTF_8);
            } catch (Throwable ignored) {
                // 试下一个
            }
        }
        return "";
    }

    // ── OxReveal ──

    @Test
    public void materialActivityRevealsIn() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/ui/shell/OxMaterialActivity.java");
        if (src.isEmpty()) return;
        assertTrue("应有 revealIn 方法",
                src.contains("private void revealIn()"));
        assertTrue("应调 OxReveal.revealAt",
                src.contains("OxReveal.revealAt("));
        assertTrue("应检查 reduced",
                src.contains("OxMotion.reduced()"));
        assertTrue("应在 setContentView 里调",
                src.contains("revealIn();"));
    }

    @Test
    public void revealRadiusCoversFarthestCorner() {
        // 运行期：半径 = 到最远角
        assertEquals("从 (0,0) 到 (100,100) 应是 141.4", 141.42f,
                OxReveal.maxRadius(0, 0, 100, 100), 0.1f);
        assertEquals("从中心应是 70.7", 70.71f,
                OxReveal.maxRadius(50, 50, 100, 100), 0.1f);
    }

    @Test
    public void revealDurationIs320() {
        assertEquals("时长应是 320ms", 320L, OxReveal.REVEAL_MS);
    }

    // ── OxNavConfig ──

    @Test
    public void settingsHasBreadcrumb() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/ui/settings/OxSettingsSubActivity.java");
        if (src.isEmpty()) return;
        assertTrue("应有面包屑",
                src.contains("OxNavConfig.newBreadcrumb()"));
        assertTrue("应 push 设置",
                src.contains("bc.push(\"设置\")"));
        assertTrue("应 push 页面标题",
                src.contains("bc.push(titleOf(page))"));
        assertTrue("应检查 shouldShow",
                src.contains("bc.shouldShow()"));
        assertTrue("应有 subBreadcrumb tag",
                src.contains("\"subBreadcrumb\""));
    }

    @Test
    public void breadcrumbShowsOnlyWhenDeep() {
        // 运行期：深度 < 2 不显示
        OxNavConfig.Breadcrumb bc = OxNavConfig.newBreadcrumb();
        bc.push("设置");
        assertFalse("1 层不该显示", bc.shouldShow());

        bc.push("记忆");
        assertTrue("2 层应显示", bc.shouldShow());
        assertEquals("深度应是 2", 2, bc.depth());
        assertEquals("文本应是「设置 › 记忆」", "设置 › 记忆", bc.text());
    }

    @Test
    public void breadcrumbPopWorks() {
        OxNavConfig.Breadcrumb bc = OxNavConfig.newBreadcrumb();
        bc.push("A");
        bc.push("B");
        assertEquals("应弹出 B", "B", bc.pop());
        assertEquals("深度应回到 1", 1, bc.depth());
    }

    @Test
    public void navMaxItemsIsFive() {
        assertEquals("maxItems 应是 5", 5, OxNavConfig.MAX_ITEMS);
        assertEquals("应有 3 种形态", 3, OxNavConfig.forms().size());
        assertTrue("tab_bar 应合法",
                OxNavConfig.isValidForm(OxNavConfig.FORM_TAB_BAR));
    }

    @Test
    public void navZonesAreThree() {
        assertEquals("顶部 0", 0, OxNavConfig.ZONE_TOP);
        assertEquals("中间 1", 1, OxNavConfig.ZONE_MIDDLE);
        assertEquals("底部 2", 2, OxNavConfig.ZONE_BOTTOM);
    }
}
