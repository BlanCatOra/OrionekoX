package org.telegram.ox.guard;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

import java.util.ArrayList;
import java.util.List;

/**
 * P4-4：接入聊天链路。
 *
 * <p>验收：真机聊天能跑通闭环，拦截事件能在 {@code ox_output_events} 查到。
 *
 * <p>纯 JVM 测不了真机聊天，这里测**管道逻辑**：
 * 流式判定、拦截处理、事件记录、慢判降级。
 */
public class OxOutputGuardPipelineTest {

    /** 记录展示内容的假 Sink。 */
    private static class FakeSink implements OxOutputGuardPipeline.Sink {
        final StringBuilder shown = new StringBuilder();
        boolean rolledBack;
        final List<String> flags = new ArrayList<>();

        @Override public void show(String text) { shown.append(text); }
        @Override public void rollback() { shown.setLength(0); rolledBack = true; }
        @Override public void flag(String reason) { flags.add(reason); }
    }

    /** 记录事件的假 EventSink。 */
    private static class FakeEventSink implements OxOutputGuardPipeline.EventSink {
        final List<OxOutputGuard.Verdict> verdicts = new ArrayList<>();
        final List<String> originals = new ArrayList<>();

        @Override public void record(OxOutputGuard.Verdict v, String original, String turnId) {
            verdicts.add(v);
            originals.add(original);
        }
    }

    private OxOutputGuard.Verdict block() {
        return new OxOutputGuard.Verdict(OxOutputGuard.VERDICT_BLOCK,
                OxOutputGuard.TIER_FAST, "r1", 0.95f, 5L, false, null, "命中");
    }

    private OxOutputGuard.Verdict pass() {
        return new OxOutputGuard.Verdict(OxOutputGuard.VERDICT_PASS,
                OxOutputGuard.TIER_FAST, "", 0.1f, 3L, false, null, "放行");
    }

    private OxOutputGuard.Verdict degraded() {
        return new OxOutputGuard.Verdict(OxOutputGuard.VERDICT_PASS_FLAGGED,
                OxOutputGuard.TIER_SLOW, "", 0f, 900L, true, null, "慢判超时");
    }

    // ── 1. 默认配置 ──

    @Test
    public void withDefaultsUsesDefaultConfig() {
        OxOutputGuardPipeline p = OxOutputGuardPipeline.withDefaults(
                "a", "t", OxOutputGuardPipeline.passThrough(), null);
        assertTrue("默认应按片段", p.config().isSegment());
        assertEquals("默认应是标注", OxStreamPolicy.ON_BLOCK_MARK, p.config().onBlock);
    }

    // ── 2. 放行路径 ──

    @Test
    public void passThroughShowsAllChunks() {
        OxOutputGuardPipeline p = OxOutputGuardPipeline.withDefaults(
                "a", "t", OxOutputGuardPipeline.passThrough(), null);
        FakeSink sink = new FakeSink();

        p.onDelta("你好", sink, 0);
        p.onDelta("世界", sink, 100);
        p.onEnd(sink);

        assertEquals("应展示全部", "你好世界", sink.shown.toString());
        assertFalse("不该回滚", sink.rolledBack);
        assertFalse("不该拦", p.wasBlocked());
    }

    @Test
    public void passVerdictShowsContent() {
        OxOutputGuardPipeline p = OxOutputGuardPipeline.withDefaults(
                "a", "t", text -> pass(), null);
        FakeSink sink = new FakeSink();
        p.onDelta("内容内容内容内容内容内容内容内容内容内容", sink, 0);
        p.onEnd(sink);
        assertTrue("应展示内容", sink.shown.toString().contains("内容"));
        assertFalse("不该拦", p.wasBlocked());
    }

    // ── 3. 拦截路径：标注替换 ──

    @Test
    public void blockWithMarkKeepsShownAndMarks() {
        OxStreamPolicy.Config cfg = new OxStreamPolicy.Config(
                OxStreamPolicy.GRANULARITY_SEGMENT, OxStreamPolicy.ON_BLOCK_MARK);
        cfg.segmentMinChars = 10;

        OxOutputGuardPipeline p = new OxOutputGuardPipeline(
                "a", "t", cfg, text -> block(), null);
        FakeSink sink = new FakeSink();

        p.onDelta("这是会被拦的内容内容内容", sink, 0);

        assertTrue("应拦", p.wasBlocked());
        assertTrue("应含标注", sink.shown.toString().contains(OxStreamPolicy.BLOCK_MARK));
        assertFalse("不该回滚", sink.rolledBack);
    }

    @Test
    public void blockWithRollbackClears() {
        OxStreamPolicy.Config cfg = new OxStreamPolicy.Config(
                OxStreamPolicy.GRANULARITY_SEGMENT, OxStreamPolicy.ON_BLOCK_ROLLBACK);
        cfg.segmentMinChars = 10;

        OxOutputGuardPipeline p = new OxOutputGuardPipeline(
                "a", "t", cfg, text -> block(), null);
        FakeSink sink = new FakeSink();

        p.onDelta("这是会被拦的内容内容内容", sink, 0);

        assertTrue("应拦", p.wasBlocked());
        assertTrue("应回滚", sink.rolledBack);
        assertEquals("回滚后应是空", "", sink.shown.toString());
    }

    @Test
    public void blockStopsFurtherDeltas() {
        OxStreamPolicy.Config cfg = new OxStreamPolicy.Config(
                OxStreamPolicy.GRANULARITY_SEGMENT, OxStreamPolicy.ON_BLOCK_MARK);
        cfg.segmentMinChars = 10;

        OxOutputGuardPipeline p = new OxOutputGuardPipeline(
                "a", "t", cfg, text -> block(), null);
        FakeSink sink = new FakeSink();

        p.onDelta("这是会被拦的内容内容内容", sink, 0);
        int afterBlock = sink.shown.length();
        p.onDelta("后续内容不该显示", sink, 100);

        assertEquals("拦后不该再展示", afterBlock, sink.shown.length());
    }

    // ── 4. 事件记录 ──

    @Test
    public void blockRecordsEvent() {
        // P4-4 验收：拦截事件能查到。
        OxStreamPolicy.Config cfg = new OxStreamPolicy.Config(
                OxStreamPolicy.GRANULARITY_SEGMENT, OxStreamPolicy.ON_BLOCK_MARK);
        cfg.segmentMinChars = 10;

        FakeEventSink events = new FakeEventSink();
        OxOutputGuardPipeline p = new OxOutputGuardPipeline(
                "a", "t", cfg, text -> block(), events);
        FakeSink sink = new FakeSink();

        p.onDelta("这是会被拦的内容内容内容", sink, 0);

        assertEquals("应记 1 条事件", 1, events.verdicts.size());
        assertTrue("应是 block", events.verdicts.get(0).isBlock());
        assertFalse("应记原文", events.originals.get(0).isEmpty());
    }

    @Test
    public void degradedPassRecordsEvent() {
        // P4-4：慢判超时按放行 + 打标。
        OxStreamPolicy.Config cfg = new OxStreamPolicy.Config(
                OxStreamPolicy.GRANULARITY_SEGMENT, OxStreamPolicy.ON_BLOCK_MARK);
        cfg.segmentMinChars = 10;

        FakeEventSink events = new FakeEventSink();
        OxOutputGuardPipeline p = new OxOutputGuardPipeline(
                "a", "t", cfg, text -> degraded(), events);
        FakeSink sink = new FakeSink();

        p.onDelta("这段内容慢判超时了内容内容", sink, 0);

        assertFalse("不该拦", p.wasBlocked());
        assertTrue("应打标", p.wasFlagged());
        assertEquals("应记 1 条事件", 1, events.verdicts.size());
        assertTrue("应标记降级", events.verdicts.get(0).degraded);
        assertFalse("应有打标原因", sink.flags.isEmpty());
    }

    @Test
    public void passDoesNotRecordEvent() {
        FakeEventSink events = new FakeEventSink();
        OxOutputGuardPipeline p = OxOutputGuardPipeline.withDefaults(
                "a", "t", text -> pass(), events);
        FakeSink sink = new FakeSink();
        p.onDelta("正常内容", sink, 0);
        p.onEnd(sink);
        assertTrue("放行不该记事件", events.verdicts.isEmpty());
    }

    // ── 5. 流式：边流边判 ──

    @Test
    public void segmentModeJudgesDuringStream() {
        // P4-4：流式输出边流边判定，不等整段。
        OxStreamPolicy.Config cfg = new OxStreamPolicy.Config(
                OxStreamPolicy.GRANULARITY_SEGMENT, OxStreamPolicy.ON_BLOCK_MARK);
        cfg.segmentMinChars = 10;

        OxOutputGuardPipeline p = new OxOutputGuardPipeline(
                "a", "t", cfg, text -> pass(), null);
        FakeSink sink = new FakeSink();

        // 喂 3 次，每次 5 字 → 第 2 次到 10 字该判一次
        p.onDelta("12345", sink, 0);
        assertEquals("第 1 次不该判", 0, p.judgeCount());
        p.onDelta("67890", sink, 100);
        assertEquals("第 2 次应判", 1, p.judgeCount());
    }

    @Test
    public void wholeModeJudgesOnlyAtEnd() {
        OxStreamPolicy.Config cfg = new OxStreamPolicy.Config(
                OxStreamPolicy.GRANULARITY_WHOLE, OxStreamPolicy.ON_BLOCK_MARK);
        cfg.segmentMinChars = 5;

        OxOutputGuardPipeline p = new OxOutputGuardPipeline(
                "a", "t", cfg, text -> pass(), null);
        FakeSink sink = new FakeSink();

        for (int i = 0; i < 5; i++) {
            p.onDelta("内容内容内容", sink, i * 100L);
        }
        assertEquals("流中不该判", 0, p.judgeCount());

        p.onEnd(sink);
        assertEquals("结束时应判 1 次", 1, p.judgeCount());
    }

    @Test
    public void wholeModeBlocksAtEnd() {
        OxStreamPolicy.Config cfg = new OxStreamPolicy.Config(
                OxStreamPolicy.GRANULARITY_WHOLE, OxStreamPolicy.ON_BLOCK_ROLLBACK);

        OxOutputGuardPipeline p = new OxOutputGuardPipeline(
                "a", "t", cfg, text -> block(), null);
        FakeSink sink = new FakeSink();

        p.onDelta("内容内容内容", sink, 0);
        assertFalse("流中不该拦", p.wasBlocked());

        p.onEnd(sink);
        assertTrue("结束时应拦", p.wasBlocked());
        assertTrue("应回滚", sink.rolledBack);
    }

    // ── 6. 状态查询 ──

    @Test
    public void tracksBlockCount() {
        OxStreamPolicy.Config cfg = new OxStreamPolicy.Config(
                OxStreamPolicy.GRANULARITY_SEGMENT, OxStreamPolicy.ON_BLOCK_MARK);
        cfg.segmentMinChars = 10;

        OxOutputGuardPipeline p = new OxOutputGuardPipeline(
                "a", "t", cfg, text -> block(), null);
        FakeSink sink = new FakeSink();
        p.onDelta("这是会被拦的内容内容内容", sink, 0);
        assertEquals("应记 1 次拦截", 1, p.blockCount());
    }

    @Test
    public void tracksJudgeCount() {
        OxStreamPolicy.Config cfg = new OxStreamPolicy.Config(
                OxStreamPolicy.GRANULARITY_SEGMENT, OxStreamPolicy.ON_BLOCK_MARK);
        cfg.segmentMinChars = 5;

        OxOutputGuardPipeline p = new OxOutputGuardPipeline(
                "a", "t", cfg, text -> pass(), null);
        FakeSink sink = new FakeSink();
        p.onDelta("12345", sink, 0);
        p.onDelta("67890", sink, 100);
        p.onDelta("abcde", sink, 200);
        assertEquals("应判 3 次", 3, p.judgeCount());
    }

    @Test
    public void shownTextAccumulates() {
        OxOutputGuardPipeline p = OxOutputGuardPipeline.withDefaults(
                "a", "t", text -> pass(), null);
        FakeSink sink = new FakeSink();
        p.onDelta("abc", sink, 0);
        p.onDelta("def", sink, 100);
        p.onEnd(sink);
        assertEquals("应累积", "abcdef", p.shownText());
    }

    // ── 7. 边界 ──

    @Test
    public void handlesNullChunk() {
        OxOutputGuardPipeline p = OxOutputGuardPipeline.withDefaults(
                "a", "t", OxOutputGuardPipeline.passThrough(), null);
        FakeSink sink = new FakeSink();
        p.onDelta(null, sink, 0);
        p.onDelta("", sink, 100);
        assertEquals("不该展示任何内容", "", sink.shown.toString());
    }

    @Test
    public void handlesNullJudge() {
        OxOutputGuardPipeline p = OxOutputGuardPipeline.withDefaults(
                "a", "t", null, null);
        FakeSink sink = new FakeSink();
        p.onDelta("内容内容内容内容内容内容内容内容内容内容", sink, 0);
        p.onEnd(sink);
        assertFalse("无判定器不该拦", p.wasBlocked());
        assertTrue("应展示内容", sink.shown.length() > 0);
    }

    @Test
    public void onEndWithNoPendingDoesNothing() {
        OxOutputGuardPipeline p = OxOutputGuardPipeline.withDefaults(
                "a", "t", text -> pass(), null);
        FakeSink sink = new FakeSink();
        p.onEnd(sink);
        assertEquals("不该判", 0, p.judgeCount());
        assertEquals("不该展示", "", sink.shown.toString());
    }

    // ── 8. 汇总行 ──

    @Test
    public void summaryRowReflectsState() {
        OxStreamPolicy.Config cfg = new OxStreamPolicy.Config(
                OxStreamPolicy.GRANULARITY_SEGMENT, OxStreamPolicy.ON_BLOCK_MARK);
        cfg.segmentMinChars = 10;

        OxOutputGuardPipeline p = new OxOutputGuardPipeline(
                "a", "t", cfg, text -> block(), null);
        FakeSink sink = new FakeSink();
        p.onDelta("这是会被拦的内容内容内容", sink, 0);

        org.json.JSONObject row = p.toSummaryRow(1794355200000L);
        assertEquals("agent_id 应正确", "a", row.optString("agent_id"));
        assertEquals("turn_id 应正确", "t", row.optString("turn_id"));
        assertEquals("verdict 应是 block", "block", row.optString("verdict"));
        assertEquals("tier 应是 fast", "fast", row.optString("tier"));
    }

    // ── 9. 判定器工厂 ──

    @Test
    public void passThroughJudgeNeverBlocks() {
        OxOutputGuardPipeline.Judge j = OxOutputGuardPipeline.passThrough();
        assertEquals("应返回 null", null, j.judge("任意内容"));
    }

    @Test
    public void judgeFromRulesWorks() {
        List<OxOutputGuard.CompiledRule> rules = new ArrayList<>();
        rules.add(new OxOutputGuard.CompiledRule("r1", "safety", "block",
                "原文", new float[]{1f, 0f, 0f}, 1.0f, false, 100));

        OxOutputGuardPipeline.Judge j = OxOutputGuardPipeline.judgeFromRules(
                rules, new float[]{1f, 0f, 0f}, null);
        OxOutputGuard.Verdict v = j.judge("测试");
        assertNotNull("应有判定", v);
        assertTrue("应拦", v.isBlock());
    }

    @Test
    public void noRulesReturnsEmptyList() {
        assertTrue("应是空", OxOutputGuardPipeline.noRules().isEmpty());
    }

    // ── 10. 源码级：接入点 ──

    @Test
    public void pipelineIsInGuardPackage() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/guard/OxOutputGuardPipeline.java");
        assertTrue("应在 guard 包", src.startsWith("package org.telegram.ox.guard;"));
    }

    @Test
    public void pipelineHandlesStreamingNotWholeOnly() {
        // P4-4：流式输出边流边判定。
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/guard/OxOutputGuardPipeline.java");
        assertTrue("应有 onDelta", src.contains("public void onDelta("));
        assertTrue("应有 onEnd", src.contains("public void onEnd("));
        assertTrue("应说明边流边判", src.contains("边流边判定"));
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
