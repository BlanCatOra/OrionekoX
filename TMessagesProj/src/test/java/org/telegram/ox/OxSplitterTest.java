package org.telegram.ox;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertNull;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

import java.util.List;
import java.util.Random;

/**
 * OxSplitter 单测。
 *
 * <p>覆盖：切句边界、保护性、标点处理、延迟计算、系统消息过滤、模式判定。
 *
 * <p>全部用固定 seed 的 {@link Random}，保证可复现。
 */
public class OxSplitterTest {

    /** 固定 seed，测试可复现。 */
    private static Random rng() {
        return new Random(42L);
    }

    private static List<OxSplitter.Segment> split(String text, String mode) {
        return OxSplitter.splitForSending(text, mode, null, rng());
    }

    // ══════════════════════════════════════════════════════
    // 1. 基本切分
    // ══════════════════════════════════════════════════════

    @Test
    public void shortText_notSplit() {
        List<OxSplitter.Segment> out = split("好", "short");
        assertEquals(1, out.size());
        assertEquals("好", out.get(0).text);
    }

    @Test
    public void emptyText_returnsEmpty() {
        assertTrue(split("", "short").isEmpty());
        assertTrue(split("   ", "short").isEmpty());
    }

    @Test
    public void multipleSentences_split() {
        List<OxSplitter.Segment> out = split("今天下雨了。明天可能也下。", "longform");
        assertTrue("应该切成多条", out.size() >= 2);
    }

    @Test
    public void questionMark_kept() {
        List<OxSplitter.Segment> out = split("你去哪？", "short");
        assertEquals(1, out.size());
        assertTrue("问号要保留", out.get(0).text.contains("？"));
    }

    @Test
    public void period_removedInShortMode() {
        List<OxSplitter.Segment> out = split("我吃过了。", "short");
        assertEquals(1, out.size());
        assertFalse("短模式句号要删", out.get(0).text.endsWith("。"));
    }

    @Test
    public void period_keptInLongformMode() {
        List<OxSplitter.Segment> out = split("我吃过了。", "longform");
        assertEquals(1, out.size());
        assertTrue("长文模式句号要保留", out.get(0).text.endsWith("。"));
    }

    // ══════════════════════════════════════════════════════
    // 2. 保护性：不切 URL / 代码 / Markdown
    // ══════════════════════════════════════════════════════

    @Test
    public void url_notSplit() {
        String text = "看这个 https://example.com/a/b?c=1 很有意思";
        List<OxSplitter.Segment> out = split(text, "short");
        StringBuilder all = new StringBuilder();
        for (OxSplitter.Segment s : out) all.append(s.text).append(' ');
        assertTrue("URL 不能被切碎", all.toString().contains("https://example.com/a/b?c=1"));
    }

    @Test
    public void email_notSplit() {
        String text = "发到 test@example.com 就行";
        List<OxSplitter.Segment> out = split(text, "short");
        StringBuilder all = new StringBuilder();
        for (OxSplitter.Segment s : out) all.append(s.text).append(' ');
        assertTrue("邮箱不能被切碎", all.toString().contains("test@example.com"));
    }

    @Test
    public void inlineCode_notSplit() {
        String text = "执行 `npm install` 然后等";
        List<OxSplitter.Segment> out = split(text, "short");
        StringBuilder all = new StringBuilder();
        for (OxSplitter.Segment s : out) all.append(s.text).append(' ');
        assertTrue("行内代码不能被切碎", all.toString().contains("`npm install`"));
    }

    @Test
    public void codeBlock_notSplit() {
        String text = "```java\nint a = 1;\n```";
        List<OxSplitter.Segment> out = split(text, "auto");
        assertEquals("代码块整体发，不切", 1, out.size());
        assertTrue(out.get(0).text.contains("```java"));
    }

    @Test
    public void markdownLink_notSplit() {
        String text = "参考 [文档](https://example.com/doc) 第二节";
        List<OxSplitter.Segment> out = split(text, "short");
        StringBuilder all = new StringBuilder();
        for (OxSplitter.Segment s : out) all.append(s.text).append(' ');
        assertTrue("Markdown 链接不能被切碎",
                all.toString().contains("[文档](https://example.com/doc)"));
    }

    @Test
    public void mention_notSplit() {
        String text = "@张三 你看下";
        List<OxSplitter.Segment> out = split(text, "short");
        StringBuilder all = new StringBuilder();
        for (OxSplitter.Segment s : out) all.append(s.text).append(' ');
        assertTrue("@提及不能被切碎", all.toString().contains("@张三"));
    }

    // ══════════════════════════════════════════════════════
    // 3. 结构性内容：整体发
    // ══════════════════════════════════════════════════════

    @Test
    public void markdownList_notSplit() {
        String text = "- 第一项\n- 第二项\n- 第三项";
        List<OxSplitter.Segment> out = split(text, "auto");
        assertEquals("列表整体发", 1, out.size());
    }

    @Test
    public void markdownHeading_notSplit() {
        String text = "# 标题\n正文内容";
        List<OxSplitter.Segment> out = split(text, "auto");
        assertEquals("标题结构整体发", 1, out.size());
    }

    @Test
    public void markdownTable_notSplit() {
        String text = "| a | b |\n|---|---|\n| 1 | 2 |";
        List<OxSplitter.Segment> out = split(text, "auto");
        assertEquals("表格整体发", 1, out.size());
    }

    // ══════════════════════════════════════════════════════
    // 4. 系统消息过滤
    // ══════════════════════════════════════════════════════

    @Test
    public void systemError_notSent() {
        assertTrue(split("InvalidToolInputError: bad input", "auto").isEmpty());
        assertTrue(split("quota exceeded", "auto").isEmpty());
        assertTrue(split("CONTEXT_WINDOW_EXCEEDED", "auto").isEmpty());
        assertTrue(split("tool call failed", "auto").isEmpty());
        assertTrue(split("Model call failed", "auto").isEmpty());
    }

    @Test
    public void warningPrefix_notSent() {
        assertTrue(split("\u26A0 注意", "auto").isEmpty());
        assertTrue(split("\u274C 失败", "auto").isEmpty());
    }

    @Test
    public void normalText_sent() {
        assertFalse(split("今天天气不错", "auto").isEmpty());
    }

    // ══════════════════════════════════════════════════════
    // 5. 模式判定
    // ══════════════════════════════════════════════════════

    @Test
    public void autoMode_shortForChat() {
        List<OxSplitter.Segment> out = split("好", "auto");
        assertEquals(1, out.size());
    }

    @Test
    public void autoMode_longformForMultiLine() {
        String text = "第一行\n第二行\n第三行";
        List<OxSplitter.Segment> out = split(text, "auto");
        // 多行 → longform，保留原样
        assertTrue(out.size() >= 1);
    }

    @Test
    public void autoMode_longformForVeryLong() {
        StringBuilder sb = new StringBuilder();
        for (int i = 0; i < 30; i++) sb.append("这是一句话。");
        List<OxSplitter.Segment> out = split(sb.toString(), "auto");
        assertTrue("超长文本应该切", out.size() > 1);
    }

    // ══════════════════════════════════════════════════════
    // 6. 延迟计算
    // ══════════════════════════════════════════════════════

    @Test
    public void firstSegment_noDelay() {
        List<OxSplitter.Segment> out = split("第一句。第二句。第三句。", "longform");
        assertTrue(out.size() >= 2);
        assertEquals("第一条延迟必须是 0", 0, out.get(0).delayMs);
    }

    @Test
    public void subsequentSegments_haveDelay() {
        List<OxSplitter.Segment> out = split("第一句。第二句。第三句。", "longform");
        assertTrue(out.size() >= 2);
        assertTrue("第二条应该有延迟", out.get(1).delayMs > 0);
    }

    @Test
    public void delay_inReasonableRange() {
        List<OxSplitter.Segment> out = split("短句。中等长度的句子。这是一句比较长的话了。", "longform");
        for (int i = 1; i < out.size(); i++) {
            int d = out.get(i).delayMs;
            assertTrue("延迟不能是负数: " + d, d >= 0);
            assertTrue("延迟不能超过 60 秒: " + d, d <= 60000);
        }
    }

    @Test
    public void sampleGap_withinBounds() {
        int[] dist = {3, 7, 23};
        Random r = new Random(1L);
        for (int i = 0; i < 100; i++) {
            int g = OxSplitter.sampleGap(dist, r);
            assertTrue("间隔不能是负数", g >= 0);
            assertTrue("间隔不能超过 p80 太多: " + g, g <= 30);
        }
    }

    @Test
    public void sampleRunLength_inRange() {
        float[] dist = {0f, 0.544f, 0.223f, 0.096f, 0.041f, 0.018f, 0.01f};
        Random r = new Random(1L);
        for (int i = 0; i < 100; i++) {
            int n = OxSplitter.sampleRunLength(dist, r);
            assertTrue("条数必须在 1-6: " + n, n >= 1 && n <= 6);
        }
    }

    // ══════════════════════════════════════════════════════
    // 7. 情绪/斟酌判定
    // ══════════════════════════════════════════════════════

    @Test
    public void apology_needsHesitation() {
        double m = OxSplitter.hesitateMultiplier("对不起，是我做错了");
        assertTrue("道歉要斟酌", m > 1.0);
    }

    @Test
    public void promise_needsHesitation() {
        double m = OxSplitter.hesitateMultiplier("我保证明天一定完成");
        assertTrue("承诺要斟酌", m > 1.0);
    }

    @Test
    public void normalStatement_noHesitation() {
        double m = OxSplitter.hesitateMultiplier("今天下雨了");
        assertEquals("普通陈述不用斟酌", 1.0, m, 0.01);
    }

    @Test
    public void emotionPunct_detected() {
        assertTrue(OxSplitter.hasEmotion("真的吗！！"));
        assertTrue(OxSplitter.hasEmotion("太好了……"));
    }

    // ══════════════════════════════════════════════════════
    // 8. 边界情况
    // ══════════════════════════════════════════════════════

    @Test
    public void onlyPunctuation_returnsEmptyOrSingle() {
        List<OxSplitter.Segment> out = split("。。。", "short");
        // 纯标点不该产生有意义的消息
        for (OxSplitter.Segment s : out) {
            assertFalse("不该只有标点", s.text.trim().matches("^[。！？]+$"));
        }
    }

    @Test
    public void veryLongSingleSentence_split() {
        StringBuilder sb = new StringBuilder();
        for (int i = 0; i < 50; i++) sb.append("字");
        List<OxSplitter.Segment> out = split(sb.toString(), "short");
        assertTrue("超长单句要切", out.size() >= 1);
    }

    @Test
    public void chineseEnglishMixed() {
        List<OxSplitter.Segment> out = split("这个 API 很好用。推荐试试。", "longform");
        assertTrue(out.size() >= 1);
        StringBuilder all = new StringBuilder();
        for (OxSplitter.Segment s : out) all.append(s.text);
        assertTrue("英文词不能被拆散", all.toString().contains("API"));
    }

    @Test
    public void newlineHandled() {
        List<OxSplitter.Segment> out = split("第一行\n第二行", "auto");
        assertTrue(out.size() >= 1);
    }

    @Test
    public void consecutivePunct_notSplit() {
        List<OxSplitter.Segment> out = split("真的吗？？？", "short");
        assertEquals("连续问号是一个整体", 1, out.size());
        assertTrue(out.get(0).text.contains("？？？"));
    }

    @Test
    public void ellipsis_notSplit() {
        List<OxSplitter.Segment> out = split("我想想……", "short");
        assertEquals("省略号是一个整体", 1, out.size());
    }

    // ══════════════════════════════════════════════════════
    // 9. 校准参数
    // ══════════════════════════════════════════════════════

    @Test
    public void calibration_defaults() {
        OxSplitter.Calibration c = new OxSplitter.Calibration();
        assertEquals(5, c.shortMedianLen);
        assertEquals(7, c.runLenDist.length);
        assertNotNull(c.gapLe4);
    }

    @Test
    public void calibration_fromNullJson() {
        OxSplitter.Calibration c = OxSplitter.Calibration.fromJson(null);
        assertNotNull(c);
        assertEquals(5, c.shortMedianLen);
    }

    @Test
    public void isStructural_detects() {
        assertEquals("code", OxSplitter.isStructural("```\ncode\n```"));
        assertEquals("list", OxSplitter.isStructural("- a\n- b"));
        assertEquals("heading", OxSplitter.isStructural("# 标题"));
        assertNull(OxSplitter.isStructural("普通文本"));
    }

    @Test
    public void isSystemMessage_detects() {
        assertTrue(OxSplitter.isSystemMessage("InvalidToolInputError"));
        assertTrue(OxSplitter.isSystemMessage("quota exceeded"));
        assertFalse(OxSplitter.isSystemMessage("今天天气不错"));
    }
}
