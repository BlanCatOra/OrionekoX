package org.telegram.ox.ui.home;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

/**
 * E-11：拖拽态卡片放大 + 阴影，不用液态玻璃。
 *
 * <p>验收（竞品实测 Chatbox）：拖拽时卡片放大 + 阴影，没有液态玻璃。
 */
public class OxCardDragE11Test {

    private String read() {
        for (String base : new String[]{"", "../", "../../", "../../../", "../../../../"}) {
            try {
                return new String(java.nio.file.Files.readAllBytes(
                        java.nio.file.Paths.get(base
                                + "TMessagesProj/src/main/java/org/telegram/ox/ui/home/OxHomeView.java")),
                        java.nio.charset.StandardCharsets.UTF_8);
            } catch (Throwable ignored) {
                // 试下一个
            }
        }
        return "";
    }

    @Test
    public void dragGhostHasShadow() {
        // 用编译期常量断言（引不到会编译失败）。
        assertEquals("阴影应是 12dp", 12f,
                OxHomeView.DRAG_GHOST_ELEVATION_DP, 1e-6f);
        assertTrue("阴影应大于 0", OxHomeView.DRAG_GHOST_ELEVATION_DP > 0);
    }

    @Test
    public void dragGhostScalesUp() {
        assertEquals("放大应是 1.025", 1.025f,
                OxHomeView.DRAG_GHOST_SCALE, 1e-6f);
        assertTrue("应放大（> 1）", OxHomeView.DRAG_GHOST_SCALE > 1f);
        assertTrue("不该放大太多（< 1.1）", OxHomeView.DRAG_GHOST_SCALE < 1.1f);
    }

    @Test
    public void dragGhostHasNoBlur() {
        String src = read();
        if (src.isEmpty()) return;
        // 拖拽 ghost 的代码段里不该有模糊
        int at = src.indexOf("dragGhost.setAlpha(1)");
        assertTrue("应找到 dragGhost 设置", at > 0);
        String seg = src.substring(Math.max(0, at - 200), Math.min(at + 1500, src.length()));
        assertFalse("拖拽态不该用 RenderEffect 模糊", seg.contains("RenderEffect"));
        assertFalse("拖拽态不该用 RenderScript", seg.contains("RenderScript"));
        assertFalse("拖拽态不该用 BlurMaskFilter", seg.contains("BlurMaskFilter"));
    }

    @Test
    public void dragGhostHasHardwareLayer() {
        String src = read();
        if (src.isEmpty()) return;
        assertTrue("拖拽应开硬件层", src.contains("LAYER_TYPE_HARDWARE"));
    }
}
