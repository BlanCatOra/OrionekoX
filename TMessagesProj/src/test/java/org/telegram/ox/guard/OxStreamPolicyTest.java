package org.telegram.ox.guard;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertNull;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

/**
 * P4-3：流式策略。
 *
 * <p>验收：两种策略都能跑通，配置生效。
 */
public class OxStreamPolicyTest {

    // ── 1. 常量与默认值 ──

    @Test
    public void granularitiesAreDefined() {
        assertEquals("应有 segment", "segment", OxStreamPolicy.GRANULARITY_SEGMENT);
        assertEquals("应有 whole", "whole", OxStreamPolicy.GRANULARITY_WHOLE);
        assertEquals("应有 2 种", 2, OxStreamPolicy.granularities().size());
    }

    @Test
    public void onBlockOptionsAreDefined() {
        assertEquals("应有 rollback", "rollback", OxStreamPolicy.ON_BLOCK_ROLLBACK);
        assertEquals("应有 mark", "mark", OxStreamPolicy.ON_BLOCK_MARK);
        assertEquals("应有 keep_warn", "keep_warn", OxStreamPolicy.ON_BLOCK_KEEP_WARN);
        assertEquals("应有 3 种", 3, OxStreamPolicy.onBlockOptions().size());
    }

    @Test
    public void defaultGranularityIsSegment() {
        // P4-3：默认值与理由写进注释。
        assertEquals("默认应是按片段", OxStreamPolicy.GRANULARITY_SEGMENT,
                OxStreamPolicy.DEFAULT_GRANULARITY);
    }

    @Test
    public void defaultOnBlockIsMark() {
        assertEquals("默认应是标注替换", OxStreamPolicy.ON_BLOCK_MARK,
                OxStreamPolicy.DEFAULT_ON_BLOCK);
    }

    @Test
    public void defaultsHaveRationaleInComments() {
        // P4-3：默认值与理由写进注释。
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/guard/OxStreamPolicy.java");
        assertTrue("应说明为什么默认按片段", src.contains("整段判定要等流结束"));
        assertTrue("应说明为什么默认标注", src.contains("回滚会让用户已经读到的内容突然消失"));
        assertTrue("应说明片段太碎会误判", src.contains("片段太碎会误判"));
    }

    @Test
    public void segmentThresholdsAreSane() {
        assertTrue("最小字数应 > 0", OxStreamPolicy.SEGMENT_MIN_CHARS > 0);
        assertTrue("最小间隔应 ≥ 0", OxStreamPolicy.SEGMENT_MIN_INTERVAL_MS >= 0);
    }

    // ── 2. 配置校验 ──

    @Test
    public void configValidatesGranularity() {
        OxStreamPolicy.Config c = new OxStreamPolicy.Config();
        assertNull("默认应通过", c.validate());

        c.granularity = "bogus";
        String err = c.validate();
        assertNotNull("非法粒度应报错", err);
        assertTrue("错误应提到 granularity", err.contains("granularity"));
    }

    @Test
    public void configValidatesOnBlock() {
        OxStreamPolicy.Config c = new OxStreamPolicy.Config();
        c.onBlock = "bogus";
        String err = c.validate();
        assertNotNull("非法处理方式应报错", err);
        assertTrue("错误应提到 onBlock", err.contains("onBlock"));
    }

    @Test
    public void configValidatesThresholds() {
        OxStreamPolicy.Config c = new OxStreamPolicy.Config();
        c.segmentMinChars = 0;
        assertNotNull("字数 0 应报错", c.validate());

        OxStreamPolicy.Config c2 = new OxStreamPolicy.Config();
        c2.segmentMinIntervalMs = -1;
        assertNotNull("负间隔应报错", c2.validate());
    }

    @Test
    public void configHelpersWork() {
        OxStreamPolicy.Config seg = new OxStreamPolicy.Config(
                OxStreamPolicy.GRANULARITY_SEGMENT, OxStreamPolicy.ON_BLOCK_MARK);
        assertTrue("应 isSegment", seg.isSegment());
        assertFalse("不该 isWhole", seg.isWhole());

        OxStreamPolicy.Config whole = new OxStreamPolicy.Config(
                OxStreamPolicy.GRANULARITY_WHOLE, OxStreamPolicy.ON_BLOCK_MARK);
        assertTrue("应 isWhole", whole.isWhole());
        assertFalse("不该 isSegment", whole.isSegment());
    }

    @Test
    public void configRoundTrips() {
        OxStreamPolicy.Config c = new OxStreamPolicy.Config(
                OxStreamPolicy.GRANULARITY_WHOLE, OxStreamPolicy.ON_BLOCK_ROLLBACK);
        c.segmentMinChars = 80;
        c.segmentMinIntervalMs = 500;

        org.json.JSONObject json = c.toJson();
        OxStreamPolicy.Config back = OxStreamPolicy.Config.fromJson(json);
        assertEquals("粒度应一致", OxStreamPolicy.GRANULARITY_WHOLE, back.granularity);
        assertEquals("处理方式应一致", OxStreamPolicy.ON_BLOCK_ROLLBACK, back.onBlock);
        assertEquals("字数应一致", 80, back.segmentMinChars);
        assertEquals("间隔应一致", 500L, back.segmentMinIntervalMs);
    }

    @Test
    public void configFromJsonDefaultsBadValues() throws Exception {
        // JSONObject 的构造和 put 都抛受检异常，方法声明 throws。
        String json = "{\"granularity\":\"bogus\",\"on_block\":\"bogus\"}";
        OxStreamPolicy.Config c = OxStreamPolicy.Config.fromJson(
                new org.json.JSONObject(json));
        assertEquals("非法粒度应回默认", OxStreamPolicy.DEFAULT_GRANULARITY, c.granularity);
        assertEquals("非法处理应回默认", OxStreamPolicy.DEFAULT_ON_BLOCK, c.onBlock);
    }

    // ── 3. 片段聚合：按片段模式 ──

    @Test
    public void aggregatorJudgesWhenCharsReachThreshold() {
        OxStreamPolicy.Config c = new OxStreamPolicy.Config(
                OxStreamPolicy.GRANULARITY_SEGMENT, OxStreamPolicy.ON_BLOCK_MARK);
        c.segmentMinChars = 10;
        OxStreamPolicy.Aggregator agg = new OxStreamPolicy.Aggregator(c);

        assertFalse("5 字不该判", agg.feed("12345", 0));
        assertFalse("8 字不该判", agg.feed("678", 0));
        assertTrue("11 字应判", agg.feed("901", 0));
    }

    @Test
    public void aggregatorJudgesOnSentenceEnd() {
        OxStreamPolicy.Config c = new OxStreamPolicy.Config(
                OxStreamPolicy.GRANULARITY_SEGMENT, OxStreamPolicy.ON_BLOCK_MARK);
        c.segmentMinChars = 10;
        OxStreamPolicy.Aggregator agg = new OxStreamPolicy.Aggregator(c);

        // 5 字 + 句号 → 过半（5 >= 5）且句末 → 判
        assertTrue("句末且过半应判", agg.feed("你好世界。", 0));
    }

    @Test
    public void aggregatorDoesNotJudgeOnSentenceEndBelowHalf() {
        OxStreamPolicy.Config c = new OxStreamPolicy.Config(
                OxStreamPolicy.GRANULARITY_SEGMENT, OxStreamPolicy.ON_BLOCK_MARK);
        c.segmentMinChars = 20;
        OxStreamPolicy.Aggregator agg = new OxStreamPolicy.Aggregator(c);

        // 3 字 + 句号 → 未过半（3 < 10）→ 不判
        assertFalse("未过半不该判", agg.feed("你好。", 0));
    }

    @Test
    public void aggregatorJudgesOnInterval() {
        OxStreamPolicy.Config c = new OxStreamPolicy.Config(
                OxStreamPolicy.GRANULARITY_SEGMENT, OxStreamPolicy.ON_BLOCK_MARK);
        c.segmentMinChars = 20;
        c.segmentMinIntervalMs = 100;
        OxStreamPolicy.Aggregator agg = new OxStreamPolicy.Aggregator(c);

        // 12 字（过半 10）但没到 20，间隔也没到 → 不判
        assertFalse("间隔没到不该判", agg.feed("123456789012", 0));
        // 间隔到了 → 判
        assertTrue("间隔到了应判", agg.feed("", 200));
    }

    @Test
    public void aggregatorTakeClearsPending() {
        OxStreamPolicy.Config c = new OxStreamPolicy.Config(
                OxStreamPolicy.GRANULARITY_SEGMENT, OxStreamPolicy.ON_BLOCK_MARK);
        c.segmentMinChars = 5;
        OxStreamPolicy.Aggregator agg = new OxStreamPolicy.Aggregator(c);

        agg.feed("12345", 0);
        assertTrue("应有待判", agg.hasPending());
        assertEquals("待判应是 5 字", 5, agg.pendingLength());

        String taken = agg.take();
        assertEquals("取出的应是 12345", "12345", taken);
        assertFalse("取后应清空", agg.hasPending());
    }

    @Test
    public void aggregatorPeekDoesNotClear() {
        OxStreamPolicy.Config c = new OxStreamPolicy.Config(
                OxStreamPolicy.GRANULARITY_SEGMENT, OxStreamPolicy.ON_BLOCK_MARK);
        OxStreamPolicy.Aggregator agg = new OxStreamPolicy.Aggregator(c);
        agg.feed("abc", 0);
        assertEquals("peek 应返回内容", "abc", agg.peek());
        assertTrue("peek 不该清空", agg.hasPending());
    }

    @Test
    public void aggregatorResetClears() {
        OxStreamPolicy.Config c = new OxStreamPolicy.Config(
                OxStreamPolicy.GRANULARITY_SEGMENT, OxStreamPolicy.ON_BLOCK_MARK);
        OxStreamPolicy.Aggregator agg = new OxStreamPolicy.Aggregator(c);
        agg.feed("abc", 0);
        agg.reset();
        assertFalse("reset 后应清空", agg.hasPending());
        assertEquals("reset 后 peek 应是空", "", agg.peek());
    }

    @Test
    public void aggregatorHandlesNullChunk() {
        OxStreamPolicy.Config c = new OxStreamPolicy.Config();
        OxStreamPolicy.Aggregator agg = new OxStreamPolicy.Aggregator(c);
        assertFalse("null 不该判", agg.feed(null, 0));
        assertFalse("空串不该判", agg.feed("", 0));
    }

    // ── 4. 片段聚合：整段模式 ──

    @Test
    public void wholeModeNeverJudgesDuringStream() {
        // P4-3：整段判定——等流结束再判。
        OxStreamPolicy.Config c = new OxStreamPolicy.Config(
                OxStreamPolicy.GRANULARITY_WHOLE, OxStreamPolicy.ON_BLOCK_MARK);
        c.segmentMinChars = 5;
        OxStreamPolicy.Aggregator agg = new OxStreamPolicy.Aggregator(c);

        // 喂很多片段，都不该判
        for (int i = 0; i < 10; i++) {
            assertFalse("整段模式第 " + i + " 次不该判",
                    agg.feed("这是一段很长的文本内容。", i * 1000L));
        }
        assertTrue("但应累积", agg.hasPending());
    }

    @Test
    public void wholeModeStillAccumulates() {
        OxStreamPolicy.Config c = new OxStreamPolicy.Config(
                OxStreamPolicy.GRANULARITY_WHOLE, OxStreamPolicy.ON_BLOCK_MARK);
        OxStreamPolicy.Aggregator agg = new OxStreamPolicy.Aggregator(c);
        agg.feed("abc", 0);
        agg.feed("def", 0);
        assertEquals("应累积 6 字", 6, agg.pendingLength());
        assertEquals("take 应返回全部", "abcdef", agg.take());
    }

    // ── 5. 句末标点判定 ──

    @Test
    public void endsWithSentenceEndDetectsChinese() {
        assertTrue("句号", OxStreamPolicy.endsWithSentenceEnd("你好。"));
        assertTrue("感叹号", OxStreamPolicy.endsWithSentenceEnd("你好！"));
        assertTrue("问号", OxStreamPolicy.endsWithSentenceEnd("你好？"));
        assertTrue("换行", OxStreamPolicy.endsWithSentenceEnd("你好\n"));
    }

    @Test
    public void endsWithSentenceEndDetectsEnglish() {
        assertTrue("句点", OxStreamPolicy.endsWithSentenceEnd("hello."));
        assertTrue("感叹号", OxStreamPolicy.endsWithSentenceEnd("hello!"));
        assertTrue("问号", OxStreamPolicy.endsWithSentenceEnd("hello?"));
    }

    @Test
    public void endsWithSentenceEndRejectsOthers() {
        assertFalse("普通字", OxStreamPolicy.endsWithSentenceEnd("你好"));
        assertFalse("逗号", OxStreamPolicy.endsWithSentenceEnd("你好，"));
        assertFalse("null", OxStreamPolicy.endsWithSentenceEnd(null));
        assertFalse("空串", OxStreamPolicy.endsWithSentenceEnd(""));
    }

    // ── 6. 拦截后处理：三种策略 ──

    @Test
    public void rollbackClearsEverything() {
        // P4-3：回滚。
        OxStreamPolicy.Config c = new OxStreamPolicy.Config(
                OxStreamPolicy.GRANULARITY_SEGMENT, OxStreamPolicy.ON_BLOCK_ROLLBACK);
        OxStreamPolicy.HandleResult r = OxStreamPolicy.handleBlocked(
                "已显示的内容", "被拦的片段", c);

        assertEquals("应清空", "", r.display);
        assertTrue("应标记回滚", r.rolledBack);
        assertFalse("不该标注", r.marked);
        assertTrue("说明应含字数", r.note.contains("回滚"));
    }

    @Test
    public void markKeepsShownAndReplacesBlocked() {
        // P4-3：标注替换。
        OxStreamPolicy.Config c = new OxStreamPolicy.Config(
                OxStreamPolicy.GRANULARITY_SEGMENT, OxStreamPolicy.ON_BLOCK_MARK);
        OxStreamPolicy.HandleResult r = OxStreamPolicy.handleBlocked(
                "已显示的内容", "被拦的片段", c);

        assertTrue("应保留已显示", r.display.contains("已显示的内容"));
        assertTrue("应含标注", r.display.contains(OxStreamPolicy.BLOCK_MARK));
        assertFalse("不该含被拦原文", r.display.contains("被拦的片段"));
        assertFalse("不该回滚", r.rolledBack);
        assertTrue("应标注", r.marked);
    }

    @Test
    public void keepWarnPreservesOriginal() {
        OxStreamPolicy.Config c = new OxStreamPolicy.Config(
                OxStreamPolicy.GRANULARITY_SEGMENT, OxStreamPolicy.ON_BLOCK_KEEP_WARN);
        OxStreamPolicy.HandleResult r = OxStreamPolicy.handleBlocked(
                "已显示的内容", "被拦的片段", c);

        assertTrue("应保留已显示", r.display.contains("已显示的内容"));
        assertTrue("应保留被拦原文", r.display.contains("被拦的片段"));
        assertTrue("应加警告", r.display.contains("被输出控制标记"));
        assertFalse("不该回滚", r.rolledBack);
        assertTrue("应标注", r.marked);
    }

    @Test
    public void handleBlockedHandlesNulls() {
        OxStreamPolicy.Config c = new OxStreamPolicy.Config();
        OxStreamPolicy.HandleResult r = OxStreamPolicy.handleBlocked(null, null, c);
        assertNotNull("不该返回 null", r);
        assertNotNull("display 不该为 null", r.display);
    }

    @Test
    public void defaultConfigUsesMark() {
        // 默认配置跑一遍，应是标注替换。
        OxStreamPolicy.Config c = OxStreamPolicy.Config.defaults();
        OxStreamPolicy.HandleResult r = OxStreamPolicy.handleBlocked("前面", "后面", c);
        assertTrue("应保留前面", r.display.contains("前面"));
        assertTrue("应含标注", r.display.contains(OxStreamPolicy.BLOCK_MARK));
    }

    // ── 7. 配置生效（P4-3 验收）──

    @Test
    public void bothGranularitiesWork() {
        // P4-3 验收：两种策略都能跑通。
        // 按片段
        OxStreamPolicy.Config segCfg = new OxStreamPolicy.Config(
                OxStreamPolicy.GRANULARITY_SEGMENT, OxStreamPolicy.ON_BLOCK_MARK);
        segCfg.segmentMinChars = 5;
        OxStreamPolicy.Aggregator segAgg = new OxStreamPolicy.Aggregator(segCfg);
        assertTrue("按片段：5 字应判", segAgg.feed("12345", 0));

        // 整段
        OxStreamPolicy.Config wholeCfg = new OxStreamPolicy.Config(
                OxStreamPolicy.GRANULARITY_WHOLE, OxStreamPolicy.ON_BLOCK_MARK);
        wholeCfg.segmentMinChars = 5;
        OxStreamPolicy.Aggregator wholeAgg = new OxStreamPolicy.Aggregator(wholeCfg);
        assertFalse("整段：5 字不该判", wholeAgg.feed("12345", 0));
    }

    @Test
    public void configChangeTakesEffect() {
        // P4-3 验收：配置生效。
        OxStreamPolicy.Config c = new OxStreamPolicy.Config();
        c.segmentMinChars = 5;
        OxStreamPolicy.Aggregator agg = new OxStreamPolicy.Aggregator(c);
        assertTrue("阈值 5 时 5 字应判", agg.feed("12345", 0));

        // 改配置
        c.segmentMinChars = 100;
        OxStreamPolicy.Aggregator agg2 = new OxStreamPolicy.Aggregator(c);
        assertFalse("阈值 100 时 5 字不该判", agg2.feed("12345", 0));
    }

    @Test
    public void onBlockChangeTakesEffect() {
        OxStreamPolicy.Config c = new OxStreamPolicy.Config();
        c.onBlock = OxStreamPolicy.ON_BLOCK_ROLLBACK;
        OxStreamPolicy.HandleResult r1 = OxStreamPolicy.handleBlocked("a", "b", c);
        assertEquals("回滚应清空", "", r1.display);

        c.onBlock = OxStreamPolicy.ON_BLOCK_MARK;
        OxStreamPolicy.HandleResult r2 = OxStreamPolicy.handleBlocked("a", "b", c);
        assertTrue("标注应保留 a", r2.display.contains("a"));
    }

    // ── 8. 校验函数 ──

    @Test
    public void isValidGranularityWorks() {
        assertTrue("segment 合法",
                OxStreamPolicy.isValidGranularity(OxStreamPolicy.GRANULARITY_SEGMENT));
        assertTrue("whole 合法",
                OxStreamPolicy.isValidGranularity(OxStreamPolicy.GRANULARITY_WHOLE));
        assertFalse("未知非法", OxStreamPolicy.isValidGranularity("bogus"));
        assertFalse("null 非法", OxStreamPolicy.isValidGranularity(null));
    }

    @Test
    public void isValidOnBlockWorks() {
        assertTrue("rollback 合法",
                OxStreamPolicy.isValidOnBlock(OxStreamPolicy.ON_BLOCK_ROLLBACK));
        assertTrue("mark 合法",
                OxStreamPolicy.isValidOnBlock(OxStreamPolicy.ON_BLOCK_MARK));
        assertTrue("keep_warn 合法",
                OxStreamPolicy.isValidOnBlock(OxStreamPolicy.ON_BLOCK_KEEP_WARN));
        assertFalse("未知非法", OxStreamPolicy.isValidOnBlock("bogus"));
        assertFalse("null 非法", OxStreamPolicy.isValidOnBlock(null));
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
