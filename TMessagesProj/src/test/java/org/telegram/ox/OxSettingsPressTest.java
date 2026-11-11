package org.telegram.ox;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

/**
 * J-03：设置项点击动画。
 *
 * <p>验收：整行背景色变化（raised → raisedHover），150ms 淡入淡出；
 * 不用 ripple；右侧箭头右移 2dp 再回弹。
 */
public class OxSettingsPressTest {

    private String read(String rel) {
        try {
            return new String(java.nio.file.Files.readAllBytes(
                    java.nio.file.Paths.get("src/main/java/org/telegram/ox/" + rel)),
                    java.nio.charset.StandardCharsets.UTF_8);
        } catch (Throwable t) {
            return "";
        }
    }

    @Test
    public void hasHoverHighlight() {
        String s = read("ui/settings/OxRows.java");
        assertTrue("应有 hoverHighlight 方法", s.contains("static void hoverHighlight("));
    }

    @Test
    public void durationIsMicroConstant() {
        // J-03 原来要求 150ms；J-01 统一动画规范后改成走 OxMotion.MICRO_MS（120ms）。
        //
        // J-01 明确「所有动画走 OxMotion 常量，禁止各处硬编码时长」，
        // 所以这里断言的是常量引用，不是数字。
        String s = read("ui/settings/OxRows.java");
        int at = s.indexOf("static void hoverHighlight(");
        String body = s.substring(at, Math.min(at + 2000, s.length()));
        assertTrue("按下动画应走 OxMotion.MICRO_MS",
                body.contains("OxMotion.MICRO_MS"));
        assertFalse("不该再硬编码 150", body.contains("setDuration(150)"));
        // 按下 + 松开各一次，至少两处。
        int count = 0, i = 0;
        while ((i = body.indexOf("OxMotion.MICRO_MS", i)) >= 0) { count++; i++; }
        assertTrue("按下和松开都应 150ms，实际 " + count + " 处", count >= 2);
    }

    @Test
    public void usesRaisedColor() {
        String s = read("ui/settings/OxRows.java");
        assertTrue("背景色应取 raised", s.contains("color(c, \"raised\""));
    }

    @Test
    public void hoverColorIsLightened() {
        // raisedHover 不存在，从 raised 提亮派生。
        String s = read("ui/settings/OxRows.java");
        assertTrue("应有 lighten 方法", s.contains("static int lighten(int color, float amount)"));
        assertTrue("hover 应从 raised 提亮", s.contains("lighten(color(c, \"raised\""));
    }

    @Test
    public void lightenClampsTo255() {
        // 提亮不能溢出。
        String s = read("ui/settings/OxRows.java");
        assertTrue("应 Math.min(255, ...)", s.contains("Math.min(255, Math.round(r + (255 - r) * amount))"));
    }

    @Test
    public void noRippleUsed() {
        // J-03 明确说「不用 ripple（与 J-02 的阻尼感冲突）」。
        String s = read("ui/settings/OxRows.java");
        assertTrue("不该用 RippleDrawable", !s.contains("RippleDrawable"));
    }

    @Test
    public void chevronMovesTwoDp() {
        String s = read("ui/settings/OxRows.java");
        assertTrue("箭头应右移 2dp", s.contains("chevron.animate().translationX(dp(c, 2))"));
        assertTrue("松开应回弹到 0", s.contains("chevron.animate().translationX(0f)"));
    }

    @Test
    public void chevronHasTag() {
        String s = read("ui/settings/OxRows.java");
        assertTrue("chevron 应有 tag", s.contains("chev.setTag(\"chevron\")"));
        assertTrue("应有 findChevron", s.contains("private static View findChevron("));
    }

    @Test
    public void touchListenerDoesNotConsume() {
        // 不消费事件，onClick 才能照常触发。
        String s = read("ui/settings/OxRows.java");
        int at = s.indexOf("static void hoverHighlight(");
        String body = s.substring(at, Math.min(at + 2000, s.length()));
        assertTrue("应 return false 不消费", body.contains("return false;  // 不消费"));
    }

    @Test
    public void bothRowTypesUseIt() {
        String s = read("ui/settings/OxRows.java");
        int count = 0, i = 0;
        while ((i = s.indexOf("hoverHighlight(line)", i)) >= 0) { count++; i++; }
        assertTrue("row 和 actionRow 都应接入，实际 " + count + " 处", count >= 2);
    }

    @Test
    public void cancelRestoresBackground() {
        // 手指滑出（ACTION_CANCEL）也要淡回原色。
        String s = read("ui/settings/OxRows.java");
        int at = s.indexOf("static void hoverHighlight(");
        String body = s.substring(at, Math.min(at + 2500, s.length()));
        assertTrue("应处理 ACTION_CANCEL", body.contains("ACTION_CANCEL"));
        assertTrue("取消时 alpha 应归零", body.contains("ValueAnimator.ofInt(fg.getAlpha(), 0)"));
    }

    @Test
    public void animationCancelledOnRepeatedTouch() {
        // 连续点击不能叠加动画。
        String s = read("ui/settings/OxRows.java");
        int at = s.indexOf("static void hoverHighlight(");
        String body = s.substring(at, Math.min(at + 2000, s.length()));
        int count = 0, i = 0;
        while ((i = body.indexOf("anim[0].cancel()", i)) >= 0) { count++; i++; }
        assertTrue("按下和松开都应先 cancel，实际 " + count + " 处", count >= 2);
    }
}
