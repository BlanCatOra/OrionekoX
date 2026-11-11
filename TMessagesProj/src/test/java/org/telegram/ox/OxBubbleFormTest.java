package org.telegram.ox;

import static org.junit.Assert.assertTrue;

import org.junit.Test;

import java.io.File;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;

/**
 * 消息形态：竖线 / 气泡（UI-14）。
 *
 * <p>之前 {@code OxMessageCardStyle.bubbleFor} 写好了但零调用点——
 * 用户消息没有气泡底，圆角无从谈起。
 */
public class OxBubbleFormTest {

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

    // ── 一、OxChatSpec 有形态常量 ──

    @Test
    public void specHasBubbleForm() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/ui/chat/OxChatSpec.java");
        if (src.isEmpty()) return;
        assertTrue("应有 BUBBLE_NONE", src.contains("int BUBBLE_NONE = 0"));
        assertTrue("应有 BUBBLE_ON", src.contains("int BUBBLE_ON = 1"));
        assertTrue("应有 bubbleForm 字段", src.contains("int bubbleForm = BUBBLE_NONE"));
    }

    // ── 二、OxMode 有偏好 ──

    @Test
    public void modeHasBubbleForm() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/OxMode.java");
        if (src.isEmpty()) return;
        assertTrue("应有 getBubbleForm", src.contains("public static int getBubbleForm()"));
        assertTrue("应有 setBubbleForm", src.contains("public static void setBubbleForm(int v)"));
        assertTrue("应有 bubbleFormName", src.contains("public static String bubbleFormName()"));
    }

    // ── 三、MessageRow 真的用 bubbleFor ──

    @Test
    public void messageRowCallsBubbleFor() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/ui/chat/MessageRow.java");
        if (src.isEmpty()) return;
        assertTrue("MessageRow 应调 OxMessageCardStyle.bubbleFor",
                src.contains("OxMessageCardStyle.bubbleFor("));
        assertTrue("应读 OxChatSpec.bubbleForm",
                src.contains("OxChatSpec.bubbleForm"));
    }

    @Test
    public void messageRowClearsBackgroundWhenLine() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/ui/chat/MessageRow.java");
        if (src.isEmpty()) return;
        int start = src.indexOf("OxChatSpec.bubbleForm");
        // 范围放宽到 3000：气泡分支加宽度/gravity 调整后变长了
        String body = src.substring(start, Math.min(start + 3000, src.length()));
        assertTrue("竖线形态应清背景", body.contains("body.setBackground(null)"));
        assertTrue("气泡形态应设背景", body.contains("body.setBackground(bubble)"));
        assertTrue("气泡应按内容收缩", body.contains("WRAP_CONTENT"));
        assertTrue("气泡应有最大宽度", body.contains("setMaxWidth"));
    }

    // ── 四、OxChatActivity 读偏好 ──

    @Test
    public void chatActivityReadsBubbleForm() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/ui/chat/OxChatActivity.java");
        if (src.isEmpty()) return;
        assertTrue("OxChatActivity 应读 OxMode.getBubbleForm",
                src.contains("OxMode.getBubbleForm()"));
        assertTrue("应支持 intent 覆盖", src.contains("getIntExtra(\"bubble\""));
    }

    // ── 五、UI 入口 ──

    @Test
    public void typographyPageHasBubbleRow() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/ui/settings/OxTypographyPage.java");
        if (src.isEmpty()) return;
        assertTrue("排版页应有 pickBubbleForm",
                src.contains("private void pickBubbleForm()"));
        assertTrue("应调 OxMode.bubbleFormName",
                src.contains("OxMode.bubbleFormName()"));
        assertTrue("应调 OxMode.setBubbleForm",
                src.contains("OxMode.setBubbleForm("));
    }

    // ── 六、bubbleFor 对入向返回 null ──

    @Test
    public void bubbleForReturnsNullForInbound() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/ui/chat/OxMessageCardStyle.java");
        if (src.isEmpty()) return;
        int start = src.indexOf("public static GradientDrawable bubbleFor(");
        String body = src.substring(start, Math.min(start + 600, src.length()));
        assertTrue("入向应返回 null（助手消息不要背景）",
                body.contains("if (!out) return null;"));
        assertTrue("圆角应用 BUBBLE_RADIUS", body.contains("BUBBLE_RADIUS"));
    }
}
