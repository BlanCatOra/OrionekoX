package org.telegram.ox;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertTrue;

import org.junit.After;
import org.junit.Before;
import org.junit.Test;
import org.telegram.ox.memory.OxDeviceProfiler;
import org.telegram.ox.perf.OxPerfBudget;
import org.telegram.ox.perf.OxPerformanceProfile;
import org.telegram.ox.perf.OxResourceGovernor;

import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.Paths;

/**
 * v5 R13：四档数值按设备能力收敛、与用户显式设置分层、且不触碰 L0 数据。
 *
 * <p>纯计算部分（{@link OxPerfBudget#forTier}）不依赖设备；有设备依赖的入口在 JVM 里
 * 退回中端 + 内存偏好，同样可断言。
 */
public class OxV5R13BudgetTest {

    @Before
    public void setUp() {
        OxMode.setPerfTier(OxPerformanceProfile.TIER_BALANCED);
        OxMode.setPerfTierLocked("");
        OxMode.clearTermBufferOverride();
        OxMode.clearMemoryRecallOverride();
    }

    @After
    public void tearDown() {
        OxMode.setPerfTier(OxPerformanceProfile.TIER_BALANCED);
        OxMode.setPerfTierLocked("");
        OxMode.clearTermBufferOverride();
        OxMode.clearMemoryRecallOverride();
    }

    // ---------- 设备上限 ----------

    @Test
    public void lowEndDeviceCapsExtremeTier() {
        OxPerfBudget.Values v = OxPerfBudget.forTier(
                OxPerformanceProfile.TIER_EXTREME, OxDeviceProfiler.Tier.LOW, 8);
        assertEquals(16384, v.contextTokens);
        assertEquals(5, v.vectorTopK);
        assertEquals(5000, v.terminalRows);
        assertEquals("低端机并发上限 2", 2, v.terminalConcurrency);
        assertEquals(30, v.keepTurns);
        assertTrue(v.contextClamped);
        assertTrue(v.topKClamped);
        assertTrue(v.rowsClamped);
        assertTrue(v.concurrencyClamped);
        assertTrue(v.anyClamped());
    }

    @Test
    public void midDeviceCapsButAllowsMoreThanLow() {
        OxPerfBudget.Values v = OxPerfBudget.forTier(
                OxPerformanceProfile.TIER_EXTREME, OxDeviceProfiler.Tier.MID, 8);
        assertEquals(65536, v.contextTokens);
        assertEquals(10, v.vectorTopK);
        assertEquals(10000, v.terminalRows);
        assertEquals(4, v.terminalConcurrency);
    }

    @Test
    public void highEndDeviceKeepsTierValues() {
        // 16 核 → 核数上限 8，正好不压档位的 8 并发。
        OxPerfBudget.Values v = OxPerfBudget.forTier(
                OxPerformanceProfile.TIER_EXTREME, OxDeviceProfiler.Tier.HIGH, 16);
        assertEquals(200000, v.contextTokens);
        assertEquals(20, v.vectorTopK);
        assertEquals(20000, v.terminalRows);
        assertEquals(8, v.terminalConcurrency);
        assertFalse(v.contextClamped);
        assertFalse(v.topKClamped);
        assertFalse(v.rowsClamped);
    }

    @Test
    public void coreCountAlsoCapsConcurrency() {
        OxPerfBudget.Values twoCores = OxPerfBudget.forTier(
                OxPerformanceProfile.TIER_EXTREME, OxDeviceProfiler.Tier.HIGH, 2);
        assertEquals(1, twoCores.terminalConcurrency);
        assertTrue(twoCores.concurrencyClamped);

        OxPerfBudget.Values sixCores = OxPerfBudget.forTier(
                OxPerformanceProfile.TIER_EXTREME, OxDeviceProfiler.Tier.HIGH, 6);
        assertEquals(3, sixCores.terminalConcurrency);
    }

    @Test
    public void balancedKeepsHistoricalTerminalRows() {
        assertEquals(5000, OxPerfBudget.contextRows(OxPerformanceProfile.TIER_BALANCED));
        assertEquals(2000, OxPerfBudget.contextRows(OxPerformanceProfile.TIER_SAVER));
        assertEquals(20000, OxPerfBudget.contextRows(OxPerformanceProfile.TIER_EXTREME));
    }

    // ---------- 与用户显式设置分层 ----------

    @Test
    public void agentRecallWinsThenGlobalThenTier() {
        assertEquals("Agent 显式值优先", 7, OxPerfBudget.forAgentRecall(7));

        OxMode.setMemoryRecall(9);
        assertEquals("没有 Agent 覆盖时用全局显式设置", 9, OxPerfBudget.forAgentRecall(0));

        OxMode.clearMemoryRecallOverride();
        OxMode.setPerfTier(OxPerformanceProfile.TIER_SAVER);
        int tierTopK = OxPerfBudget.current().vectorTopK;
        assertEquals("都没设置时跟随档位", tierTopK, OxPerfBudget.forAgentRecall(0));
    }

    @Test
    public void terminalRowsRespectExplicitSetting() {
        OxMode.setTermBuffer(3000);
        assertTrue(OxMode.hasTermBufferOverride());
        assertEquals(3000, OxPerfBudget.forTerminalRows(OxMode.getTermBuffer()));
        assertEquals(3000, OxMode.resolveTermBuffer());

        OxMode.clearTermBufferOverride();
        assertFalse(OxMode.hasTermBufferOverride());
        assertEquals(OxPerfBudget.current().terminalRows, OxMode.resolveTermBuffer());
    }

    @Test
    public void governorConcurrencyFollowsDeviceBudget() {
        OxMode.setPerfTier(OxPerformanceProfile.TIER_EXTREME);
        OxPerformanceProfile p = OxPerformanceProfile.forTier(OxPerformanceProfile.TIER_EXTREME);
        OxResourceGovernor.Limits limits = OxResourceGovernor.limitsFor(p);
        OxPerfBudget.Values v = OxPerfBudget.current();
        assertEquals("并发必须按设备预算收敛", v.terminalConcurrency, limits.concurrency);
        assertTrue("并发不可能超过档位原始值", limits.concurrency <= p.terminalConcurrency);
    }

    // ---------- 接线与「不动 L0」 ----------

    private String read(String rel) {
        for (String base : new String[]{"", "../", "../../", "../../../"}) {
            try {
                return new String(java.nio.file.Files.readAllBytes(
                        Paths.get(base + rel)), StandardCharsets.UTF_8);
            } catch (Throwable ignored) {
                // 试下一个
            }
        }
        return "";
    }

    @Test
    public void contextAndRecallUseBudget() {
        String ctx = read("TMessagesProj/src/main/java/org/telegram/ox/OxMemoryContext.java");
        if (ctx.isEmpty()) return;
        assertTrue("召回走统一预算入口", ctx.contains("OxPerfBudget.forAgentRecall("));
        assertTrue("上下文窗口回退到档位预算", ctx.contains("OxPerfBudget.current()"));
        assertTrue("新增预算参与 token 压力计算", ctx.contains("perf.contextTokens"));
    }

    @Test
    public void terminalUsesResolvedBuffer() {
        String engine = read("TMessagesProj/src/main/java/org/telegram/ox/ui/terminal/TerminalEngine.java");
        String runtime = read("TMessagesProj/src/main/java/org/telegram/ox/ui/terminal/TerminalRuntime.java");
        if (engine.isEmpty() || runtime.isEmpty()) return;
        assertTrue(engine.contains("OxMode.resolveTermBuffer()"));
        assertFalse("终端不该再直接读原始设置",
                engine.contains("OxMode.getTermBuffer()"));
        assertTrue(runtime.contains("OxMode.resolveTermBuffer()"));
        assertFalse(runtime.contains("OxMode.getTermBuffer()"));
    }

    @Test
    public void budgetNeverDeletesConversationData() {
        String budget = read("TMessagesProj/src/main/java/org/telegram/ox/perf/OxPerfBudget.java");
        assertNotNull(budget);
        for (String forbidden : new String[]{
                "OxMemoryStore.clear", "OxMemoryStoreImpl.clear", "OxMemoryLayers.delete",
                "deleteAll", "ox_turns"}) {
            assertFalse("预算层不得删除/触碰 L0：" + forbidden, budget.contains(forbidden));
        }
        String ctx = read("TMessagesProj/src/main/java/org/telegram/ox/OxMemoryContext.java");
        if (!ctx.isEmpty()) {
            assertFalse("构建提示词时不得清除记忆",
                    ctx.contains("OxMemoryStoreImpl.get().clear("));
        }
    }
}
