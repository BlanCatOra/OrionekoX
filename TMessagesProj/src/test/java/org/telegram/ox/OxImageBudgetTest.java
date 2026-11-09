package org.telegram.ox;

import org.junit.Test;

import static org.junit.Assert.*;

/**
 * NX04 的 MIME 判定与预算常量。
 *
 * <p>真正的解码/缩放依赖 Android 的 BitmapFactory，JVM 里不能跑；那部分
 * 由设备实测覆盖。这里固定住「认哪些格式、不认哪些」和预算数值，避免
 * 以后悄悄放宽。
 */
public class OxImageBudgetTest {

    @Test public void recognisesCommonImageExtensions() {
        assertEquals("image/png", OxImageBudget.mimeOf("a.png"));
        assertEquals("image/png", OxImageBudget.mimeOf("A.PNG"));
        assertEquals("image/jpeg", OxImageBudget.mimeOf("b.jpg"));
        assertEquals("image/jpeg", OxImageBudget.mimeOf("b.jpeg"));
        assertEquals("image/webp", OxImageBudget.mimeOf("c.webp"));
    }

    @Test public void rejectsNonImageExtensions() {
        assertNull(OxImageBudget.mimeOf("a.txt"));
        assertNull(OxImageBudget.mimeOf("a.pdf"));
        assertNull(OxImageBudget.mimeOf("a.gif"));
        assertNull(OxImageBudget.mimeOf("a"));
        assertNull(OxImageBudget.mimeOf(null));
    }

    @Test public void budgetIsBounded() {
        assertTrue("单边上限必须有限", OxImageBudget.MAX_EDGE > 0 && OxImageBudget.MAX_EDGE <= 4096);
        assertTrue("字节上限必须有限", OxImageBudget.MAX_BYTES > 0 && OxImageBudget.MAX_BYTES <= 5_000_000);
    }

    @Test public void viewImageIsRegistered() {
        OxTool tool = OxBuiltinTools.ALL.get("view_image");
        assertNotNull("view_image 必须注册", tool);
        assertEquals(OxTool.POLICY_ASK, tool.defaultPolicy());
    }

    @Test public void viewImageFailsWithoutPath() {
        OxTool tool = OxBuiltinTools.ALL.get("view_image");
        OxToolResult result = tool.invoke(new org.json.JSONObject(), null);
        assertEquals(OxToolResult.State.FAILED, result.state);
        assertTrue(result.output.startsWith("error:"));
    }

    @Test public void toolResultCarriesImagePathWithoutLeakingIntoModelContent() throws Exception {
        OxToolResult result = OxToolResult.succeededWithImage("image a.png (10x10)", "/tmp/x.jpg");
        assertEquals(OxToolResult.State.SUCCEEDED, result.state);
        assertEquals("/tmp/x.jpg", result.imagePath);
        // 图片路径不能出现在 modelContent 里：tool 消息的 content 只能是文本。
        assertFalse(result.modelContent().contains("/tmp/x.jpg"));
        assertTrue(result.modelContent().contains("image a.png"));
    }

    @Test public void plainResultHasNoImagePath() {
        assertNull(OxToolResult.succeeded("ok").imagePath);
        assertNull(OxToolResult.failed("error: x", "s").imagePath);
    }
}
