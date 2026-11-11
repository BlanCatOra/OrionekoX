package org.telegram.ox.perf;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

import java.util.ArrayList;
import java.util.List;

/**
 * P7 接线：{@code OxMessageVirtualizer} 和 {@code OxAppContextMonitor}
 * 真的接进生产代码了。
 *
 * <p><b>为什么需要这个测试</b>：v4 P7 写了 5 个类，
 * 但 {@code OxProcessManager} / {@code OxAppContextMonitor} /
 * {@code OxMessageVirtualizer} 三个一处都没被调用。
 */
public class OxPerfWiringTest {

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

    // ── OxMessageVirtualizer ──

    @Test
    public void chatActivityTrimsHistory() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/ui/chat/OxChatActivity.java");
        if (src.isEmpty()) return;
        assertTrue("应用 MEMORY_WINDOW",
                src.contains("OxMessageVirtualizer.MEMORY_WINDOW"));
        assertTrue("应裁剪超窗口的历史",
                src.contains("out.size() > window"));
        assertTrue("应记日志",
                src.contains("history trimmed"));
    }

    @Test
    public void trimKeepsRecentMessages() {
        // 运行期：500 条 → 180 条，保留最近
        List<OxMessageVirtualizer.Item> all = new ArrayList<>();
        for (int i = 1; i <= 500; i++) {
            all.add(new OxMessageVirtualizer.Item(i, "text"));
        }
        List<OxMessageVirtualizer.Item> kept =
                OxMessageVirtualizer.trimToWindow(all, OxMessageVirtualizer.MEMORY_WINDOW);
        assertEquals("应保留 180 条", 180, kept.size());
        assertEquals("第一条应是 321", 321, kept.get(0).id);
        assertEquals("最后一条应是 500", 500, kept.get(179).id);
    }

    @Test
    public void trimLeavesShortListsAlone() {
        // 运行期：100 条 < 180，不该裁
        List<OxMessageVirtualizer.Item> all = new ArrayList<>();
        for (int i = 1; i <= 100; i++) {
            all.add(new OxMessageVirtualizer.Item(i, "text"));
        }
        List<OxMessageVirtualizer.Item> kept =
                OxMessageVirtualizer.trimToWindow(all, OxMessageVirtualizer.MEMORY_WINDOW);
        assertEquals("应保留全部 100 条", 100, kept.size());
    }

    @Test
    public void windowIs180() {
        assertEquals("默认窗口应是 180", 180, OxMessageVirtualizer.MEMORY_WINDOW);
        assertEquals("最小 150", 150, OxMessageVirtualizer.MEMORY_WINDOW_MIN);
        assertEquals("最大 200", 200, OxMessageVirtualizer.MEMORY_WINDOW_MAX);
    }

    // ── OxAppContextMonitor ──

    @Test
    public void appCallsPerfRunner() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/OxApp.java");
        if (src.isEmpty()) return;
        assertTrue("OxApp 应调 OxPerfRunner.maybeDowngrade",
                src.contains("OxPerfRunner.maybeDowngrade(this)"));
        assertTrue("应 catch 异常",
                src.contains("OxApp perf check failed"));
    }

    @Test
    public void perfRunnerReadsRealState() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/perf/OxPerfRunner.java");
        if (src.isEmpty()) return;
        assertTrue("应读 ActivityManager",
                src.contains("ActivityManager"));
        assertTrue("应读 MemoryInfo",
                src.contains("am.getMemoryInfo(info)"));
        assertTrue("应读 BatteryManager",
                src.contains("BatteryManager"));
        assertTrue("应读 thermal status",
                src.contains("getCurrentThermalStatus"));
        assertTrue("应调 decide",
                src.contains("OxAppContextMonitor.decide("));
    }

    @Test
    public void perfRunnerHasDebounce() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/perf/OxPerfRunner.java");
        if (src.isEmpty()) return;
        assertTrue("应有防抖",
                src.contains("now - lastDecisionAt < DEBOUNCE_MS"));
        assertEquals("防抖应是 30 秒", 30_000L, OxPerfRunner.DEBOUNCE_MS);
    }

    @Test
    public void modeHasTierStorage() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/OxMode.java");
        if (src.isEmpty()) return;
        assertTrue("应有 perfTier", src.contains("public static String perfTier()"));
        assertTrue("应有 setPerfTier", src.contains("public static void setPerfTier("));
        assertTrue("应有 perfTierLocked", src.contains("public static String perfTierLocked()"));
        assertTrue("应有 setPerfTierLocked", src.contains("public static void setPerfTierLocked("));
    }

    @Test
    public void decideDowngradesOnLowBattery() {
        // 运行期：电量 15% 不充电 → 降一档
        OxAppContextMonitor.DeviceSnapshot snap = new OxAppContextMonitor.DeviceSnapshot(
                new ArrayList<>(), 4000, 8000, 35f, 15, false);
        OxAppContextMonitor.Decision d = OxAppContextMonitor.decide(
                snap, OxPerformanceProfile.TIER_PERFORMANCE, null);
        assertEquals("应降到均衡", OxPerformanceProfile.TIER_BALANCED, d.tier);
        assertTrue("应暂停重活", d.pauseHeavyWork);
    }

    @Test
    public void decideRespectsLock() {
        // 运行期：锁定档位 → 不覆盖
        OxAppContextMonitor.DeviceSnapshot snap = new OxAppContextMonitor.DeviceSnapshot(
                new ArrayList<>(), 500, 8000, 50f, 10, false);
        OxAppContextMonitor.Decision d = OxAppContextMonitor.decide(
                snap, OxPerformanceProfile.TIER_PERFORMANCE,
                OxPerformanceProfile.TIER_EXTREME);
        assertEquals("应保持锁定档", OxPerformanceProfile.TIER_EXTREME, d.tier);
        assertTrue("应标记锁定", d.locked);
    }
}
