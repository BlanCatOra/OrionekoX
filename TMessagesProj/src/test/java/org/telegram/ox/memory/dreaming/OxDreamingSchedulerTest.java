package org.telegram.ox.memory.dreaming;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertNull;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

import java.io.File;

/**
 * P5-1：WorkManager 调度 + P5-3：按机型降级。
 *
 * <p>验收（P5-1）：非充电时不启动（日志证明），超时能中断且不丢数据。
 * <p>验收（P5-3）：三档在模拟器上可切换，行为符合预期。
 */
public class OxDreamingSchedulerTest {

    private static final long NOW = 1794355200000L;

    private OxDreamingScheduler.DeviceState state(boolean charging, boolean idle,
                                                  int battery, int pending) {
        return new OxDreamingScheduler.DeviceState(charging, idle, battery, pending);
    }

    // ══════════ P5-1 约束检查 ══════════

    @Test
    public void runsWhenAllConditionsMet() {
        OxDreamingScheduler.CheckResult r = OxDreamingScheduler.shouldRun(
                state(true, true, 80, 60));
        assertTrue("全部满足应跑", r.shouldRun);
        assertEquals("不该有原因", "", r.reason);
    }

    @Test
    public void skipsWhenNotCharging() {
        // P5-1 核心验收：非充电时不启动。
        OxDreamingScheduler.CheckResult r = OxDreamingScheduler.shouldRun(
                state(false, true, 80, 60));
        assertFalse("未充电不该跑", r.shouldRun);
        assertTrue("原因应提到未充电", r.reason.contains("未充电"));
    }

    @Test
    public void skipsWhenNotIdle() {
        OxDreamingScheduler.CheckResult r = OxDreamingScheduler.shouldRun(
                state(true, false, 80, 60));
        assertFalse("未闲置不该跑", r.shouldRun);
        assertTrue("原因应提到闲置", r.reason.contains("闲置"));
    }

    @Test
    public void skipsWhenBatteryLow() {
        OxDreamingScheduler.CheckResult r = OxDreamingScheduler.shouldRun(
                state(true, true, 20, 60));
        assertFalse("电量低不该跑", r.shouldRun);
        assertTrue("原因应提到电量", r.reason.contains("电量"));
    }

    @Test
    public void batteryBoundaryIs30() {
        // P5-1：电量 > 30%。等于 30 不该跑。
        assertEquals("阈值应是 30", 30, OxDreamingScheduler.MIN_BATTERY_PERCENT);

        assertFalse("30% 不该跑", OxDreamingScheduler.shouldRun(
                state(true, true, 30, 60)).shouldRun);
        assertTrue("31% 应跑", OxDreamingScheduler.shouldRun(
                state(true, true, 31, 60)).shouldRun);
    }

    @Test
    public void skipsWhenTooFewPendingTurns() {
        // P5-1：累计未整理 50 轮时排队。
        assertEquals("阈值应是 50", 50, OxDreamingScheduler.QUEUE_THRESHOLD_TURNS);

        assertFalse("49 轮不该跑", OxDreamingScheduler.shouldRun(
                state(true, true, 80, 49)).shouldRun);
        assertTrue("50 轮应跑", OxDreamingScheduler.shouldRun(
                state(true, true, 80, 50)).shouldRun);
    }

    @Test
    public void checkOrderIsChargingFirst() {
        // 四条按顺序检查，第一条不满足就返回。
        OxDreamingScheduler.CheckResult r = OxDreamingScheduler.shouldRun(
                state(false, false, 10, 10));
        assertTrue("应先报未充电", r.reason.contains("未充电"));
    }

    @Test
    public void checkResultToStringIsReadable() {
        OxDreamingScheduler.CheckResult run = OxDreamingScheduler.shouldRun(
                state(true, true, 80, 60));
        assertEquals("应显示 RUN", "RUN", run.toString());

        OxDreamingScheduler.CheckResult skip = OxDreamingScheduler.shouldRun(
                state(false, true, 80, 60));
        assertTrue("应显示 SKIP", skip.toString().startsWith("SKIP:"));
    }

    @Test
    public void deviceStateClampsValues() {
        OxDreamingScheduler.DeviceState s = new OxDreamingScheduler.DeviceState(
                true, true, 150, -5);
        assertEquals("电量应夹到 100", 100, s.batteryPercent);
        assertEquals("轮数应夹到 0", 0, s.pendingTurns);
    }

    // ══════════ P5-1 超时控制 ══════════

    @Test
    public void deadlineExpiresAfter10Minutes() {
        // P5-1：单次上限 10 分钟。
        assertEquals("上限应是 10 分钟", 10 * 60 * 1000L,
                OxDreamingScheduler.MAX_RUN_MS);

        OxDreamingScheduler.Deadline d = new OxDreamingScheduler.Deadline(NOW);
        assertFalse("刚开不该超时", d.isExpired(NOW));
        assertFalse("9 分钟不该超时", d.isExpired(NOW + 9 * 60 * 1000L));
        assertTrue("10 分钟应超时", d.isExpired(NOW + 10 * 60 * 1000L));
        assertTrue("11 分钟应超时", d.isExpired(NOW + 11 * 60 * 1000L));
    }

    @Test
    public void deadlineRemaining() {
        OxDreamingScheduler.Deadline d = new OxDreamingScheduler.Deadline(NOW);
        assertEquals("刚开应剩 10 分钟", 10 * 60 * 1000L, d.remainingMs(NOW));
        assertEquals("5 分钟后应剩 5 分钟", 5 * 60 * 1000L,
                d.remainingMs(NOW + 5 * 60 * 1000L));
        assertEquals("超时后应剩 0", 0L,
                d.remainingMs(NOW + 20 * 60 * 1000L));
    }

    @Test
    public void deadlineElapsed() {
        OxDreamingScheduler.Deadline d = new OxDreamingScheduler.Deadline(NOW);
        assertEquals("刚开应是 0", 0L, d.elapsedMs(NOW));
        assertEquals("3 分钟后应是 3 分钟", 3 * 60 * 1000L,
                d.elapsedMs(NOW + 3 * 60 * 1000L));
    }

    @Test
    public void deadlineCustomMax() {
        OxDreamingScheduler.Deadline d = new OxDreamingScheduler.Deadline(NOW, 1000L);
        assertFalse("500ms 不该超时", d.isExpired(NOW + 500));
        assertTrue("1000ms 应超时", d.isExpired(NOW + 1000));
        assertEquals("上限应是 1000", 1000L, d.maxMs());
    }

    // ══════════ P5-1 checkpoint ══════════

    @Test
    public void checkpointRoundTrips() throws Exception {
        File dir = tempDir();
        OxDreamingScheduler.Checkpoint c = new OxDreamingScheduler.Checkpoint();
        c.completedStep = 3;
        c.processedCandidates = 20;
        c.totalCandidates = 50;
        c.startedAt = NOW;
        c.updatedAt = NOW + 1000;
        c.timedOut = true;

        assertTrue("应能写", OxDreamingScheduler.save(dir, c));
        OxDreamingScheduler.Checkpoint back = OxDreamingScheduler.load(dir);
        assertNotNull("应能读", back);
        assertEquals("步骤应一致", 3, back.completedStep);
        assertEquals("已处理应一致", 20, back.processedCandidates);
        assertEquals("总数应一致", 50, back.totalCandidates);
        assertTrue("超时标记应一致", back.timedOut);
        cleanup(dir);
    }

    @Test
    public void checkpointSaveIsAtomic() throws Exception {
        File dir = tempDir();
        OxDreamingScheduler.Checkpoint c = new OxDreamingScheduler.Checkpoint();
        c.completedStep = 1;
        OxDreamingScheduler.save(dir, c);
        assertFalse("不该留 .tmp",
                new File(dir, OxDreamingScheduler.CHECKPOINT_FILE + ".tmp").exists());
        cleanup(dir);
    }

    @Test
    public void checkpointPercent() {
        OxDreamingScheduler.Checkpoint c = new OxDreamingScheduler.Checkpoint();
        c.completedStep = 3;
        c.totalCandidates = 0;
        assertEquals("3/6 步应是 50%", 50, c.percent());

        c.completedStep = 6;
        assertEquals("6/6 步应是 100%", 100, c.percent());
    }

    @Test
    public void checkpointIsDone() {
        OxDreamingScheduler.Checkpoint c = new OxDreamingScheduler.Checkpoint();
        c.completedStep = 5;
        assertFalse("5 步没完成", c.isDone());
        c.completedStep = 6;
        assertTrue("6 步应完成", c.isDone());
    }

    @Test
    public void pendingReturnsUnfinished() throws Exception {
        File dir = tempDir();
        OxDreamingScheduler.Checkpoint c = new OxDreamingScheduler.Checkpoint();
        c.completedStep = 2;
        OxDreamingScheduler.save(dir, c);
        assertNotNull("应找到未完成", OxDreamingScheduler.pending(dir));
        cleanup(dir);
    }

    @Test
    public void pendingIgnoresDone() throws Exception {
        File dir = tempDir();
        OxDreamingScheduler.Checkpoint c = new OxDreamingScheduler.Checkpoint();
        c.completedStep = 6;
        OxDreamingScheduler.save(dir, c);
        assertNull("完成的不该返回", OxDreamingScheduler.pending(dir));
        cleanup(dir);
    }

    @Test
    public void pendingReturnsNullWhenNoFile() throws Exception {
        File dir = tempDir();
        assertNull("没文件应返回 null", OxDreamingScheduler.pending(dir));
        cleanup(dir);
    }

    @Test
    public void checkpointClear() throws Exception {
        File dir = tempDir();
        OxDreamingScheduler.Checkpoint c = new OxDreamingScheduler.Checkpoint();
        c.completedStep = 1;
        OxDreamingScheduler.save(dir, c);
        assertNotNull("应先存在", OxDreamingScheduler.load(dir));
        assertTrue("应能删", OxDreamingScheduler.clear(dir));
        assertNull("删后应为 null", OxDreamingScheduler.load(dir));
        cleanup(dir);
    }

    @Test
    public void checkpointSurvivesTimeout() throws Exception {
        // P5-1 验收：超时能中断且不丢数据。
        File dir = tempDir();
        OxDreamingScheduler.Checkpoint c = new OxDreamingScheduler.Checkpoint();
        c.completedStep = 3;
        c.processedCandidates = 30;
        c.totalCandidates = 50;
        c.timedOut = true;
        c.updatedAt = NOW;
        OxDreamingScheduler.save(dir, c);

        // 模拟重启：读回来
        OxDreamingScheduler.Checkpoint back = OxDreamingScheduler.pending(dir);
        assertNotNull("重启后应能找到断点", back);
        assertEquals("步骤不该丢", 3, back.completedStep);
        assertEquals("已处理不该丢", 30, back.processedCandidates);
        assertTrue("超时标记不该丢", back.timedOut);
        cleanup(dir);
    }

    // ══════════ P5-3 按机型降级 ══════════

    @Test
    public void lowTierRunsOnlyThreeSteps() {
        // P5-3：低端只做步骤 1、3、5，不调 LLM。
        OxDreamingScheduler.Plan p = OxDreamingScheduler.planFor(
                OxDreamingScheduler.TIER_LOW);
        assertEquals("应是低端", OxDreamingScheduler.TIER_LOW, p.tier);
        assertTrue("应跑步骤 1", p.runs(1));
        assertFalse("不该跑步骤 2", p.runs(2));
        assertTrue("应跑步骤 3", p.runs(3));
        assertFalse("不该跑步骤 4", p.runs(4));
        assertTrue("应跑步骤 5", p.runs(5));
        assertFalse("不该跑步骤 6", p.runs(6));
        assertEquals("应只跑 3 步", 3, p.stepCount());
        assertFalse("低端不该调 LLM", p.usesLlm);
    }

    @Test
    public void midTierRunsAllSteps() {
        OxDreamingScheduler.Plan p = OxDreamingScheduler.planFor(
                OxDreamingScheduler.TIER_MID);
        assertEquals("应是中端", OxDreamingScheduler.TIER_MID, p.tier);
        for (int i = 1; i <= 6; i++) {
            assertTrue("应跑步骤 " + i, p.runs(i));
        }
        assertEquals("应跑 6 步", 6, p.stepCount());
        assertTrue("中端应调 LLM", p.usesLlm);
    }

    @Test
    public void highTierRunsAllSteps() {
        OxDreamingScheduler.Plan p = OxDreamingScheduler.planFor(
                OxDreamingScheduler.TIER_HIGH);
        assertEquals("应是高端", OxDreamingScheduler.TIER_HIGH, p.tier);
        for (int i = 1; i <= 6; i++) {
            assertTrue("应跑步骤 " + i, p.runs(i));
        }
        assertTrue("高端应调 LLM", p.usesLlm);
    }

    @Test
    public void planDefaultsToMid() {
        // 档位未知 → 中端（保守但不废）
        OxDreamingScheduler.Plan p = OxDreamingScheduler.planFor(null);
        assertEquals("null 应是中端", OxDreamingScheduler.TIER_MID, p.tier);

        OxDreamingScheduler.Plan p2 = OxDreamingScheduler.planFor("bogus");
        assertEquals("未知应是中端", OxDreamingScheduler.TIER_MID, p2.tier);
    }

    @Test
    public void planIsCaseInsensitive() {
        assertEquals("大写应能解析", OxDreamingScheduler.TIER_LOW,
                OxDreamingScheduler.planFor("LOW").tier);
        assertEquals("带空格应能解析", OxDreamingScheduler.TIER_HIGH,
                OxDreamingScheduler.planFor("  high  ").tier);
    }

    @Test
    public void threeTiersAreDefined() {
        // P5-3 验收：三档可切换。
        assertEquals("应有 3 档", 3, OxDreamingScheduler.tiers().size());
        assertTrue("应含 low", OxDreamingScheduler.tiers().contains("low"));
        assertTrue("应含 mid", OxDreamingScheduler.tiers().contains("mid"));
        assertTrue("应含 high", OxDreamingScheduler.tiers().contains("high"));
    }

    @Test
    public void isValidTierWorks() {
        assertTrue("low 合法", OxDreamingScheduler.isValidTier("low"));
        assertTrue("mid 合法", OxDreamingScheduler.isValidTier("mid"));
        assertTrue("high 合法", OxDreamingScheduler.isValidTier("high"));
        assertFalse("未知非法", OxDreamingScheduler.isValidTier("bogus"));
        assertFalse("null 非法", OxDreamingScheduler.isValidTier(null));
    }

    @Test
    public void planRunsHandlesOutOfRange() {
        OxDreamingScheduler.Plan p = OxDreamingScheduler.planFor(
                OxDreamingScheduler.TIER_MID);
        assertFalse("步骤 0 不该跑", p.runs(0));
        assertFalse("步骤 7 不该跑", p.runs(7));
        assertFalse("负步骤不该跑", p.runs(-1));
    }

    @Test
    public void planToStringIsReadable() {
        OxDreamingScheduler.Plan p = OxDreamingScheduler.planFor(
                OxDreamingScheduler.TIER_LOW);
        String s = p.toString();
        assertTrue("应含档位", s.contains("low"));
        assertTrue("应含步骤", s.contains("步骤"));
        assertTrue("应说明不调 LLM", s.contains("不调 LLM"));
    }

    @Test
    public void planSerializesToJson() {
        OxDreamingScheduler.Plan p = OxDreamingScheduler.planFor(
                OxDreamingScheduler.TIER_LOW);
        org.json.JSONObject o = p.toJson();
        assertEquals("tier 应正确", "low", o.optString("tier"));
        assertFalse("uses_llm 应 false", o.optBoolean("uses_llm"));
        assertEquals("应有 3 步", 3, o.optJSONArray("steps").length());
    }

    @Test
    public void lowTierIsCheapest() {
        // 三档的步骤数应递增。
        int low = OxDreamingScheduler.planFor(OxDreamingScheduler.TIER_LOW).stepCount();
        int mid = OxDreamingScheduler.planFor(OxDreamingScheduler.TIER_MID).stepCount();
        int high = OxDreamingScheduler.planFor(OxDreamingScheduler.TIER_HIGH).stepCount();
        assertTrue("低端 ≤ 中端", low <= mid);
        assertTrue("中端 ≤ 高端", mid <= high);
    }

    // ══════════ 源码级 ══════════

    @Test
    public void schedulerDoesNotJudgeTierItself() {
        // P5-3：档位由 DeviceProfiler 决定，Dreaming 不自己判断。
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/memory/dreaming/OxDreamingScheduler.java");
        assertFalse("不该读 RAM", src.contains("totalMem"));
        assertFalse("不该读 SoC", src.contains("SOC_MODEL"));
        assertTrue("应接受 tier 参数", src.contains("planFor(@Nullable String tier)"));
    }

    // ── 辅助 ──

    private File tempDir() throws Exception {
        File d = File.createTempFile("oxdreaming", "");
        d.delete();
        d.mkdirs();
        return d;
    }

    private void cleanup(File dir) {
        File[] fs = dir.listFiles();
        if (fs != null) for (File f : fs) f.delete();
        dir.delete();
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
