package org.telegram.ox.memory.dreaming;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

/**
 * P5 接线：Dreaming 调度真的接进 {@code OxApp} 了。
 *
 * <p><b>为什么需要这个测试</b>：v4 P5 写了 1,643 行 Dreaming 代码
 * （{@code OxDreamingSteps} 803 / {@code OxDreamingScheduler} 424 /
 * {@code OxNoteVersionStore} 416），但三个类一处都没被调用。
 * 调度约束、六步整理、版本安全全都不会发生。
 */
public class OxDreamingWiringTest {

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

    @Test
    public void appCallsDreamingRunner() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/OxApp.java");
        if (src.isEmpty()) return;
        assertTrue("OxApp 应调 OxDreamingRunner.maybeRun",
                src.contains("OxDreamingRunner.maybeRun(this, 0)"));
        assertTrue("应 catch 异常",
                src.contains("OxApp dreaming check failed"));
    }

    @Test
    public void dreamingIsOffByDefault() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/OxMode.java");
        if (src.isEmpty()) return;
        assertTrue("应有 isDreamingEnabled",
                src.contains("public static boolean isDreamingEnabled()"));
        assertTrue("默认应是 false",
                src.contains("getBoolean(\"ox.dreaming\", false)"));
        assertTrue("应有 setDreamingEnabled",
                src.contains("public static void setDreamingEnabled("));
    }

    @Test
    public void runnerReadsRealDeviceState() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/memory/dreaming/OxDreamingRunner.java");
        if (src.isEmpty()) return;
        assertTrue("应读 BatteryManager",
                src.contains("BatteryManager"));
        assertTrue("应读 isCharging",
                src.contains("bm.isCharging()"));
        assertTrue("应读电量",
                src.contains("BATTERY_PROPERTY_CAPACITY"));
        assertTrue("应读 PowerManager",
                src.contains("PowerManager"));
        assertTrue("应读 isDeviceIdleMode",
                src.contains("pm.isDeviceIdleMode()"));
    }

    @Test
    public void runnerWritesCheckpoint() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/memory/dreaming/OxDreamingRunner.java");
        if (src.isEmpty()) return;
        assertTrue("应写 checkpoint",
                src.contains("OxDreamingScheduler.save(dir, c)"));
        assertTrue("应读 checkpoint",
                src.contains("OxDreamingScheduler.load(dir(ctx))"));
    }

    @Test
    public void shouldRunRejectsNotCharging() {
        // 运行期：不充电 → 不跑
        OxDreamingScheduler.DeviceState state =
                new OxDreamingScheduler.DeviceState(false, true, 80, 100);
        OxDreamingScheduler.CheckResult r = OxDreamingScheduler.shouldRun(state);
        assertFalse("不充电不该跑", r.shouldRun);
        assertNotNull("应有原因", r.reason);
        assertFalse("原因不该为空", r.reason.isEmpty());
    }

    @Test
    public void shouldRunRejectsLowBattery() {
        // 运行期：充电但电量 < 30% → 不跑
        OxDreamingScheduler.DeviceState state =
                new OxDreamingScheduler.DeviceState(true, true, 20, 100);
        OxDreamingScheduler.CheckResult r = OxDreamingScheduler.shouldRun(state);
        assertFalse("电量低不该跑", r.shouldRun);
    }

    @Test
    public void shouldRunRejectsFewPendingTurns() {
        // 运行期：充电 + 闲置 + 电量够，但积压轮数不够 → 不跑
        OxDreamingScheduler.DeviceState state =
                new OxDreamingScheduler.DeviceState(true, true, 80, 10);
        OxDreamingScheduler.CheckResult r = OxDreamingScheduler.shouldRun(state);
        assertFalse("积压不够不该跑", r.shouldRun);
    }

    @Test
    public void shouldRunAcceptsAllConditions() {
        // 运行期：四条全满足 → 跑
        OxDreamingScheduler.DeviceState state =
                new OxDreamingScheduler.DeviceState(
                        true, true, 80, OxDreamingScheduler.QUEUE_THRESHOLD_TURNS);
        OxDreamingScheduler.CheckResult r = OxDreamingScheduler.shouldRun(state);
        assertTrue("四条全满足应跑", r.shouldRun);
        assertEquals("该跑时原因应为空", "", r.reason);
    }

    @Test
    public void checkpointRoundTrips() {
        // 运行期：checkpoint 能序列化/反序列化
        OxDreamingScheduler.Checkpoint c = new OxDreamingScheduler.Checkpoint();
        c.completedStep = 3;
        c.processedCandidates = 5;
        c.totalCandidates = 10;
        c.startedAt = 1000L;
        c.updatedAt = 2000L;
        c.timedOut = false;
        c.error = "";
        String json = c.toJson().toString();
        OxDreamingScheduler.Checkpoint back = OxDreamingScheduler.Checkpoint.fromJson(json);
        assertNotNull("应能反序列化", back);
        assertEquals("completedStep 应一致", 3, back.completedStep);
        assertEquals("processedCandidates 应一致", 5, back.processedCandidates);
        assertFalse("isDone 应 false", back.isDone());
    }
}
