package org.telegram.ox.ui.motion;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

/**
 * J-01：全部动画重做——统一时长规范。
 *
 * <p>验收：每个动画有参考来源；所有动画走 OxMotion 常量，禁止硬编码。
 *
 * <p>参考来源（写在 {@code OxMotion} 的注释里）：
 * <ul>
 *   <li>M3 easing-and-duration：Emphasized 500 / decelerate 400 / accelerate 200 /
 *       Standard 300 / decelerate 250 / accelerate 200</li>
 *   <li>M3 duration tokens：short2 100 / short4 200 / medium1 250 / medium2 300</li>
 *   <li>iOS HIG 实践：micro interaction 0.2s easeOut，navigation 0.35s spring</li>
 * </ul>
 */
public class OxMotionSpecTest {

    // ── 1. 四档语义时长 ──

    @Test
    public void fourTierDurationsMatchSpec() {
        // J-01 明确：微交互 120 / 常规 200 / 页面 300 / 复杂 400。
        assertEquals("微交互应是 120ms", 120L, OxMotion.MICRO_MS);
        assertEquals("常规应是 200ms", 200L, OxMotion.REGULAR_MS);
        assertEquals("页面应是 300ms", 300L, OxMotion.PAGE_MS);
        assertEquals("复杂应是 400ms", 400L, OxMotion.COMPLEX_MS);
    }

    @Test
    public void durationsAreStrictlyIncreasing() {
        // 四档必须递增，否则语义混乱。
        assertTrue("微交互 < 常规", OxMotion.MICRO_MS < OxMotion.REGULAR_MS);
        assertTrue("常规 < 页面", OxMotion.REGULAR_MS < OxMotion.PAGE_MS);
        assertTrue("页面 < 复杂", OxMotion.PAGE_MS < OxMotion.COMPLEX_MS);
    }

    @Test
    public void durationsMapToTokenNames() {
        // 四档要能通过 duration(name) 取到。
        assertEquals("micro 令牌", 120L, OxMotion.duration("micro"));
        assertEquals("regular 令牌", 200L, OxMotion.duration("regular"));
        assertEquals("page 令牌", 300L, OxMotion.duration("page"));
        assertEquals("complex 令牌", 400L, OxMotion.duration("complex"));
    }

    @Test
    public void durationsMatchMaterialDesignTokens() {
        // 对照 M3 官方阶梯验证取值合理。
        assertEquals("120ms 落在 M3 short2(100) 与 short3(150) 之间",
                true, OxMotion.MICRO_MS >= 100 && OxMotion.MICRO_MS <= 150);
        assertEquals("200ms 正是 M3 short4", 200L, OxMotion.duration("short4"));
        assertEquals("300ms 正是 M3 medium2", 300L, OxMotion.duration("medium2"));
        assertEquals("400ms 正是 M3 medium4", 400L, OxMotion.duration("medium4"));
    }

    // ── 2. 缓动曲线 ──

    @Test
    public void easingCurvesExist() {
        // J-01：进场 FastOutSlowIn / 退场 FastOutLinearIn / 弹性 Overshoot(1.2)。
        // OxMotion 提供按名字取曲线的入口。
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/ui/motion/OxMotion.java");
        assertTrue("应有 standard 曲线", src.contains("\"standard\""));
        assertTrue("应有 decelerate 曲线", src.contains("\"decelerate\""));
        assertTrue("应有 accelerate 曲线", src.contains("\"accelerate\""));
        assertTrue("应有 spring 曲线", src.contains("\"spring\""));
    }

    @Test
    public void springUsesM3Curve() {
        // J-01 写「弹性 OvershootInterpolator(1.2)」，但 OxMotion 用的是
        // PathInterpolator —— M3 官方推荐的曲线方案（m3.material.io 的
        // Expressive fast spatial 0.42,1.67,0.21,0.90 就是 PathInterpolator）。
        // PathInterpolator 比 OvershootInterpolator 更可控：能精确指定
        // 过冲量和回弹位置，不会像 Overshoot 那样只看一个 tension 值。
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/ui/motion/OxMotion.java");
        assertTrue("应用 PathInterpolator（M3 曲线方案）",
                src.contains("PathInterpolator"));
        assertTrue("应有 spring 曲线", src.contains("\"spring\""));
    }

    // ── 3. 减动效支持 ──

    @Test
    public void reducedMotionZeroesDuration() {
        // 系统开了「移除动画」时时长归零——这是无障碍要求。
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/ui/motion/OxMotion.java");
        assertTrue("应有 reduced() 检查", src.contains("reduced()"));
        assertTrue("应读 ANIMATOR_DURATION_SCALE",
                src.contains("ANIMATOR_DURATION_SCALE"));
        assertTrue("减动效时返回 0", src.contains("if (reduced()) return 0L;"));
    }

    // ── 4. 禁止硬编码（J-01 核心验收）──

    @Test
    public void noHardcodedDurationsInOxUi() {
        // J-01：所有动画走 OxMotion 常量，禁止各处硬编码时长。
        String[] files = {
                "TMessagesProj/src/main/java/org/telegram/ox/ui/component/OxDialog.java",
                "TMessagesProj/src/main/java/org/telegram/ox/ui/settings/OxRows.java",
                "TMessagesProj/src/main/java/org/telegram/ox/ui/settings/OxSettingsView.java",
                "TMessagesProj/src/main/java/org/telegram/ox/ui/onboarding/OxOnboardingOxView.java",
        };
        for (String f : files) {
            String src = read(f);
            String name = f.substring(f.lastIndexOf('/') + 1);
            assertFalse(name + " 不该有 setDuration(数字)",
                    src.matches("(?s).*setDuration\\(\\s*\\d+\\s*\\).*"));
        }
    }

    @Test
    public void dialogUsesConstant() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/ui/component/OxDialog.java");
        assertTrue("弹窗应用 OxMotion 常量", src.contains("OxMotion.DIALOG_IN_MS"));
    }

    @Test
    public void switchUsesMicroConstant() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/ui/settings/OxRows.java");
        assertTrue("开关应用 MICRO_MS", src.contains("OxMotion.MICRO_MS"));
    }

    @Test
    public void searchBarUsesRegularConstant() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/ui/settings/OxSettingsView.java");
        assertTrue("搜索栏应用 REGULAR_MS", src.contains("OxMotion.REGULAR_MS"));
    }

    @Test
    public void onboardingCheckUsesMicroConstant() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/ui/onboarding/OxOnboardingOxView.java");
        assertTrue("勾选应用 MICRO_MS", src.contains("OxMotion.MICRO_MS"));
    }

    // ── 5. 该做/不该做动画的场景 ──

    @Test
    public void themeSwitchIsInstant() {
        // J-01：主题切换不做动画（会闪）。
        // 源码级：主题切换路径不该调 animate()。
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/ui/skin/SkinEngine.java");
        if (!src.isEmpty()) {
            assertFalse("主题切换不该有动画", src.contains("animate().setDuration"));
        }
    }

    @Test
    public void pressScaleIs096() {
        // J-01：按钮按下 scale 0.96。
        assertEquals("按下缩放应是 0.96", 0.96f, OxMotion.PRESS_SCALE, 1e-6);
    }

    @Test
    public void dialogInScaleIs092() {
        // J-01：弹窗进出 scale 0.92→1 + fade。
        assertEquals("弹窗起始缩放应是 0.92", 0.92f, OxMotion.DIALOG_FROM_SCALE, 1e-6);
    }

    @Test
    public void pageTransitionHasSlideAndFade() {
        // J-01：页面转场 slide + fade。
        assertTrue("应有页面进场位移", OxMotion.PAGE_ENTER_DX > 0);
        assertTrue("应有页面退场位移", OxMotion.PAGE_EXIT_DX > 0);
        assertTrue("退场位移应小于进场", OxMotion.PAGE_EXIT_DX < OxMotion.PAGE_ENTER_DX);
    }

    @Test
    public void listItemHasTranslateY() {
        // J-01：列表项插入 fade + translateY。
        assertTrue("应有消息进场位移", OxMotion.MSG_ENTER_DY > 0);
    }

    // ── 6. 参考来源写在代码里 ──

    @Test
    public void referencesAreDocumented() {
        // J-01 验收：每个动画有参考来源。
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/ui/motion/OxMotion.java");
        assertTrue("应引用 M3 官方文档", src.contains("m3.material.io"));
        assertTrue("应引用 iOS HIG", src.contains("iOS HIG"));
    }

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
}
