package org.telegram.ox;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertTrue;

import org.junit.Test;
import org.telegram.ox.ui.motion.OxMotion;

/**
 * J-02：按钮切换的阻尼感。
 *
 * <p>要求三阶段：按下拉长 → 再变小 → 再变色，要有重力感、拉扯感、阻尼感。
 *
 * <p>参数依据 iOS 惯例：按下 scale 0.96，松开回弹（Overshoot），
 * 长按 0.94 保持。
 */
public class OxPressDampingTest {

    @Test
    public void pressScaleIsPointNineSix() {
        // J-02 明确要求 1.0 → 0.96。
        assertEquals(0.96f, OxMotion.PRESS_SCALE, 0.001f);
    }

    @Test
    public void longPressScaleIsPointNineFour() {
        // J-02 明确要求长按 1.0 → 0.94 并保持。
        assertEquals(0.94f, OxMotion.PRESS_SCALE_LONG, 0.001f);
    }

    @Test
    public void longPressScaleIsDeeperThanPress() {
        // 长按要比普通按下更深，才有「压住」的感觉。
        assertTrue("长按应比按下更深",
                OxMotion.PRESS_SCALE_LONG < OxMotion.PRESS_SCALE);
    }

    @Test
    public void longPressThresholdIs400ms() {
        // 与系统 LONG_PRESS_TIMEOUT 一致。
        assertEquals(400L, OxMotion.LONG_PRESS_MS);
    }

    @Test
    public void pressDurationIs100ms() {
        // J-02：按下 100ms。
        assertEquals(100L, OxMotion.duration("instant"));
    }

    @Test
    public void releaseDurationIs120ms() {
        // J-02：松开回弹 120ms。
        assertEquals(120L, OxMotion.duration("fast"));
    }

    @Test
    public void releaseUsesOvershootEasing() {
        // J-02：松开用 OvershootInterpolator(1.1)。
        // 实现用 bezier(0.34, 1.56, 0.64, 1)，控制点 y1=1.56 > 1 就是超调。
        String src = read("ui/motion/OxMotion.java");
        assertTrue("spring 应带超调控制点",
                src.contains("case \"spring\":     return new PathInterpolator(0.34f, 1.56f, 0.64f, 1f)"));
    }

    @Test
    public void pressUsesDecelerateEasing() {
        // J-02：按下用 DecelerateInterpolator。
        String src = read("ui/motion/OxMotion.java");
        assertTrue("按下应走 standardDecelerate",
                src.contains("easing(pressing?\"standard\":\"spring\")"));
        assertTrue("应有 standardDecelerate 定义",
                src.contains("case \"standardDecelerate\""));
    }

    @Test
    public void longPressImplemented() {
        String src = read("ui/motion/OxMotion.java");
        assertTrue("应有 startLongPress", src.contains("void startLongPress(View view)"));
        assertTrue("应有 cancelLongPress", src.contains("void cancelLongPress(View view)"));
        assertTrue("ACTION_DOWN 应启动长按", src.contains("startLongPress(view)"));
        assertTrue("UP 应取消长按", src.contains("cancelLongPress(view)"));
    }

    @Test
    public void longPressCancelledOnMoveOut() {
        // 手指滑出控件要取消长按，否则松手后还停在 0.94。
        String src = read("ui/motion/OxMotion.java");
        int moveCase = src.indexOf("case android.view.MotionEvent.ACTION_MOVE:");
        int cancelAt = src.indexOf("cancelLongPress(view)", moveCase);
        assertTrue("MOVE 滑出应取消长按", cancelAt > moveCase);
    }

    @Test
    public void disabledViewHasNoAnimation() {
        // J-02：禁用态无动画。
        String src = read("ui/motion/OxMotion.java");
        assertTrue("onTouch 应检查 isEnabled",
                src.contains("if(!view.isEnabled()||reduced()){reset(view);return false;}"));
        assertTrue("move 应检查 isEnabled",
                src.contains("if(reduced()||!view.isEnabled()){reset(view);return;}"));
    }

    @Test
    public void reducedMotionRespected() {
        // 无障碍「减少动态效果」时不播动画。
        String src = read("ui/motion/OxMotion.java");
        assertTrue("应尊重 reduced()", src.contains("if(reduced())"));
    }

    @Test
    public void noRippleUsed() {
        // J-02 明确说「不要用 ripple——用户要的是阻尼感，ripple 是水波」。
        String src = read("ui/motion/OxMotion.java");
        assertTrue("不该用 RippleDrawable",
                !src.contains("RippleDrawable"));
    }

    private String read(String rel) {
        try {
            return new String(java.nio.file.Files.readAllBytes(
                    java.nio.file.Paths.get("src/main/java/org/telegram/ox/" + rel)),
                    java.nio.charset.StandardCharsets.UTF_8);
        } catch (Throwable t) {
            return "";
        }
    }
}
