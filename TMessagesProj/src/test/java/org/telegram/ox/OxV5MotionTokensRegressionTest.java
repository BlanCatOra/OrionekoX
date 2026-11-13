package org.telegram.ox;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import org.junit.Test;
import org.telegram.ox.ui.motion.OxMotion;

import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.Paths;
import java.util.ArrayList;
import java.util.List;
import java.util.stream.Stream;

/**
 * M1.7：共用动效与反馈。
 *
 * <p>验收要点：
 * <ul>
 *   <li>按压、展开、返回、保存、取消走同一套时长与曲线，不再各自写死毫秒数；</li>
 *   <li>系统「减少动态」开启时立即到位；触感关闭时不震；</li>
 *   <li>快速反复点击不会残留缩放或卡在半动画。</li>
 * </ul>
 */
public class OxV5MotionTokensRegressionTest {

    private static final Path UI_ROOT =
            Paths.get("src/main/java/org/telegram/ox/ui");

    @Test
    public void noHardcodedDurationsInUiCode() throws Exception {
        List<String> offenders = new ArrayList<>();
        try (Stream<Path> files = Files.walk(UI_ROOT)) {
            files.filter(p -> p.toString().endsWith(".java")).forEach(p -> {
                try {
                    String text = new String(Files.readAllBytes(p), StandardCharsets.UTF_8);
                    String[] lines = text.split("\n", -1);
                    for (int i = 0; i < lines.length; i++) {
                        String line = lines[i];
                        if (line.trim().startsWith("*") || line.trim().startsWith("//")) continue;
                        // setDuration(数字) 或 setDuration(160L) 这类字面量
                        if (line.matches(".*setDuration\\([0-9].*")) {
                            offenders.add(p.getFileName() + ":" + (i + 1)
                                    + " " + line.trim());
                        }
                    }
                } catch (Exception ignored) {
                }
            });
        }
        assertTrue("UI 代码里仍有硬编码动画时长: " + offenders, offenders.isEmpty());
    }

    @Test
    public void durationTokensExistAndAreOrdered() {
        assertTrue("应有即时档", OxMotion.MICRO_MS > 0);
        assertTrue(OxMotion.MICRO_MS < OxMotion.REGULAR_MS);
        assertTrue(OxMotion.REGULAR_MS < OxMotion.PAGE_MS);
        assertTrue(OxMotion.PAGE_MS <= OxMotion.COMPLEX_MS);
        assertTrue("按压缩放应在可见范围内", OxMotion.PRESS_SCALE < 1f && OxMotion.PRESS_SCALE > 0.9f);
    }

    @Test
    public void sheetSnapHonorsReducedMotion() throws Exception {
        String s = new String(Files.readAllBytes(Paths.get(
                "src/main/java/org/telegram/ox/ui/agents/OxAgentCreateSheet.java")),
                StandardCharsets.UTF_8);
        assertTrue("吸附动画要检查减少动态", s.contains("OxMotion.reduced()"));
        assertTrue("吸附时长走共用令牌", s.contains("OxMotion.REGULAR_MS"));
    }

    @Test
    public void predictiveBackResetHonorsReducedMotion() throws Exception {
        String s = new String(Files.readAllBytes(Paths.get(
                "src/main/java/org/telegram/ox/ui/shell/OxPredictiveBack.java")),
                StandardCharsets.UTF_8);
        assertTrue("复位动画要检查减少动态", s.contains("OxMotion.reduced()"));
        assertTrue("复位时长走共用令牌", s.contains("OxMotion.MICRO_MS"));
    }

    @Test
    public void pressFeedbackCancelsAndResetsOnEdgeCases() throws Exception {
        String s = new String(Files.readAllBytes(Paths.get(
                "src/main/java/org/telegram/ox/ui/motion/OxMotion.java")),
                StandardCharsets.UTF_8);
        // 快速反复点击：新按压会取消上一个动画并复位
        assertTrue("重复按住要取消上一个反馈", s.contains("presses.remove(v)"));
        assertTrue("复位要同时清缩放与计时", s.contains("view.setScaleX(1);view.setScaleY(1);"));
        assertTrue("ACTION_CANCEL 要复位", s.contains("ACTION_CANCEL"));
        assertTrue("离窗要复位", s.contains("onViewDetachedFromWindow"));
        assertTrue("减少动态时按压反馈要短路", s.contains("if(!view.isEnabled()||reduced())"));
    }

    @Test
    public void hapticsRespectDisabledSetting() throws Exception {
        String s = new String(Files.readAllBytes(Paths.get(
                "src/main/java/org/telegram/ox/ui/motion/OxHaptic.java")),
                StandardCharsets.UTF_8);
        assertTrue("关闭触感时不应震动", s.contains("if (!enabled(ctx)) return;"));
        assertTrue("分级步进要去抖", s.contains("STEP_MIN_INTERVAL_MS"));
    }

    @Test
    public void reducedMotionAlsoHonorsSystemAnimatorScale() throws Exception {
        String s = new String(Files.readAllBytes(Paths.get(
                "src/main/java/org/telegram/ox/ui/motion/OxMotion.java")),
                StandardCharsets.UTF_8);
        assertTrue("系统动画时长缩放为 0 时也要当减少动态",
                s.contains("ANIMATOR_DURATION_SCALE"));
        assertFalse("不能只判断 App 内开关", !s.contains("isReducedMotion()"));
    }
}
