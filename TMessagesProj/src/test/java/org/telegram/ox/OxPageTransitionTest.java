package org.telegram.ox;

import static org.junit.Assert.assertTrue;

import org.junit.Test;

/**
 * J-06：页面转场统一。
 *
 * <p>前进：新页从右 30% 滑入 + 旧页左移 -30%，300ms。
 * 返回：反向，250ms。同级（tab）：纯 fade，200ms。
 * 关键：转场时两页同时可见，不白屏。
 */
public class OxPageTransitionTest {

    private String readRes(String name) {
        try {
            return new String(java.nio.file.Files.readAllBytes(
                    java.nio.file.Paths.get("src/main/res/anim/" + name)),
                    java.nio.charset.StandardCharsets.UTF_8);
        } catch (Throwable t) {
            return "";
        }
    }

    private String readJava(String rel) {
        try {
            return new String(java.nio.file.Files.readAllBytes(
                    java.nio.file.Paths.get("src/main/java/org/telegram/ox/" + rel)),
                    java.nio.charset.StandardCharsets.UTF_8);
        } catch (Throwable t) {
            return "";
        }
    }

    @Test
    public void forwardEnterSlidesFromRight30Percent() {
        String s = readRes("ox_page_enter.xml");
        assertTrue("应有 fromXDelta=30%p", s.contains("android:fromXDelta=\"30%p\""));
        assertTrue("应滑到 0", s.contains("android:toXDelta=\"0\""));
        assertTrue("时长应 300ms", s.contains("android:duration=\"300\""));
        assertTrue("应有淡入", s.contains("android:fromAlpha=\"0.0\""));
    }

    @Test
    public void forwardExitSlidesLeft30Percent() {
        String s = readRes("ox_page_exit.xml");
        assertTrue("应左移到 -30%p", s.contains("android:toXDelta=\"-30%p\""));
        assertTrue("时长应 300ms", s.contains("android:duration=\"300\""));
        assertTrue("应有淡出", s.contains("android:toAlpha=\"0.0\""));
    }

    @Test
    public void backEnterSlidesFromLeft() {
        String s = readRes("ox_page_enter_back.xml");
        assertTrue("应从左 -30%p 滑入", s.contains("android:fromXDelta=\"-30%p\""));
        assertTrue("时长应 250ms", s.contains("android:duration=\"250\""));
    }

    @Test
    public void backExitSlidesRight() {
        String s = readRes("ox_page_exit_back.xml");
        assertTrue("应右移到 30%p", s.contains("android:toXDelta=\"30%p\""));
        assertTrue("时长应 250ms", s.contains("android:duration=\"250\""));
    }

    @Test
    public void backFasterThanForward() {
        // J-06：返回 250ms < 前进 300ms。
        String fwd = readRes("ox_page_enter.xml");
        String back = readRes("ox_page_enter_back.xml");
        assertTrue("前进应 300ms", fwd.contains("android:duration=\"300\""));
        assertTrue("返回应 250ms", back.contains("android:duration=\"250\""));
    }

    @Test
    public void fadeIs200ms() {
        String in = readRes("ox_page_fade_in.xml");
        String out = readRes("ox_page_fade_out.xml");
        assertTrue("fade in 应 200ms", in.contains("android:duration=\"200\""));
        assertTrue("fade out 应 200ms", out.contains("android:duration=\"200\""));
        assertTrue("fade 不该有位移", !in.contains("translate"));
        assertTrue("fade 不该有位移", !out.contains("translate"));
    }

    @Test
    public void noWhiteScreenBothPagesVisible() {
        // J-06：转场时两页同时可见，不白屏。
        // 前进时旧页淡出到 0 但仍在动（有 translate），说明两页同时在动。
        String exit = readRes("ox_page_exit.xml");
        assertTrue("旧页应有位移（不是瞬间消失）", exit.contains("<translate"));
        assertTrue("旧页应有 alpha 渐变", exit.contains("<alpha"));
    }

    @Test
    public void hasBackTransitionMethod() {
        String s = readJava("ui/motion/OxMotion.java");
        assertTrue("应有 applyPageTransitionBack",
                s.contains("public static void applyPageTransitionBack("));
        assertTrue("应用 ox_page_enter_back", s.contains("\"ox_page_enter_back\""));
        assertTrue("应用 ox_page_exit_back", s.contains("\"ox_page_exit_back\""));
    }

    @Test
    public void hasFadeTransitionMethod() {
        String s = readJava("ui/motion/OxMotion.java");
        assertTrue("应有 applyPageTransitionFade",
                s.contains("public static void applyPageTransitionFade("));
        assertTrue("应用 ox_page_fade_in", s.contains("\"ox_page_fade_in\""));
        assertTrue("应用 ox_page_fade_out", s.contains("\"ox_page_fade_out\""));
    }

    @Test
    public void finishUsesBackTransition() {
        // 所有 OxUI 页面继承 OxMaterialActivity，重写 finish() 后统一走返回转场。
        String s = readJava("ui/shell/OxMaterialActivity.java");
        assertTrue("应重写 finish()", s.contains("@Override public void finish()"));
        assertTrue("应调 applyPageTransitionBack",
                s.contains("OxMotion.applyPageTransitionBack(this)"));
    }

    @Test
    public void taskRootSkipsBackTransition() {
        // 首页返回 = 退出应用，不该播没有目标的转场。
        String s = readJava("ui/shell/OxMaterialActivity.java");
        assertTrue("应用 isTaskRoot 判断", s.contains("if (!isTaskRoot())"));
    }

    @Test
    public void reducedMotionRespected() {
        // 无障碍「减少动态效果」时不播动画。
        String s = readJava("ui/motion/OxMotion.java");
        int at = s.indexOf("public static void applyPageTransitionBack(");
        String body = s.substring(at, Math.min(at + 500, s.length()));
        assertTrue("应尊重 reduced()", body.contains("if (reduced())"));
        assertTrue("reduced 时用 0,0", body.contains("overridePendingTransition(0, 0)"));
    }

    @Test
    public void forwardTransitionStillWorks() {
        // J-06 不能破坏已有的前进转场。
        String s = readJava("ui/motion/OxMotion.java");
        assertTrue("应保留 applyPageTransition",
                s.contains("public static void applyPageTransition("));
        assertTrue("应用 ox_page_enter", s.contains("\"ox_page_enter\""));
    }
}
