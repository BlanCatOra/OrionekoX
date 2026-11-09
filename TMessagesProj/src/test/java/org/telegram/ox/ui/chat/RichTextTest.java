package org.telegram.ox.ui.chat;

import org.junit.Test;

import java.util.ArrayList;
import java.util.List;

import static org.junit.Assert.*;

public class RichTextTest {

    /** 把所有块的源码区间拼回去，必须逐字等于原文。 */
    private static String rebuild(String source, List<RichText.Block> blocks) {
        StringBuilder out = new StringBuilder();
        int cursor = 0;
        for (RichText.Block block : blocks) {
            assertEquals(cursor, block.start);
            assertTrue(block.end > block.start);
            assertTrue(block.end <= source.length());
            out.append(source, block.start, block.end);
            cursor = block.end;
        }
        assertEquals(source.length(), cursor);
        return out.toString();
    }

    private static RichText.Block first(List<RichText.Block> blocks, RichText.Kind kind) {
        for (RichText.Block block : blocks) if (block.kind == kind) return block;
        fail("缺少块类型 " + kind);
        return null;
    }

    private static boolean has(List<RichText.Span> spans, RichText.Style style) {
        for (RichText.Span span : spans) if (span.style == style) return true;
        return false;
    }

    private static RichText.Span span(List<RichText.Span> spans, RichText.Style style) {
        for (RichText.Span span : spans) if (span.style == style) return span;
        fail("缺少行内样式 " + style);
        return null;
    }

    private static final String MIXED =
            "# 结论\n"
            + "\n"
            + "先看 **重点** 和 `inline`，还有 [链接](https://example.com/a)。\n"
            + "价格 $5，不是公式。\n"
            + "\n"
            + "- 第一项\n"
            + "  - 第二层 🙂\n"
            + "1. 有序项\n"
            + "\n"
            + "> 引用一行\n"
            + "> 引用二行\n"
            + "\n"
            + "```java\n"
            + "int a = 1;\n"
            + "```\n"
            + "\n"
            + "| 列A | 列B |\n"
            + "| --- | --- |\n"
            + "| 中 | 🙂 |\n"
            + "\n"
            + "$$\n"
            + "a^2 + b^2\n"
            + "$$\n"
            + "\n"
            + "---\n"
            + "结尾。\n";

    @Test public void emptySourceHasNoBlocks() {
        assertTrue(RichText.parse("").isEmpty());
        assertTrue(RichText.parse(null).isEmpty());
        assertFalse(RichText.structured(RichText.parse("")));
    }

    @Test public void mixedContentRoundTripsLosslessly() {
        List<RichText.Block> blocks = RichText.parse(MIXED);
        assertEquals(MIXED, rebuild(MIXED, blocks));
        assertTrue(RichText.structured(blocks));
    }

    @Test public void mixedContentKeepsEveryBlockKind() {
        List<RichText.Block> blocks = RichText.parse(MIXED);
        assertEquals("结论", first(blocks, RichText.Kind.HEADING).text);
        assertEquals(1, first(blocks, RichText.Kind.HEADING).level);
        assertEquals("java", first(blocks, RichText.Kind.CODE).marker);
        assertEquals("int a = 1;", first(blocks, RichText.Kind.CODE).text);
        assertTrue(first(blocks, RichText.Kind.CODE).closed);
        assertEquals("引用一行\n引用二行", first(blocks, RichText.Kind.QUOTE).text);
        assertEquals("a^2 + b^2", first(blocks, RichText.Kind.FORMULA).text);
        assertTrue(first(blocks, RichText.Kind.FORMULA).closed);
        assertNotNull(first(blocks, RichText.Kind.RULE));
        RichText.Block table = first(blocks, RichText.Kind.TABLE);
        assertEquals(2, table.rows.size());
        assertEquals("列A", table.rows.get(0).get(0));
        assertEquals("🙂", table.rows.get(1).get(1));
    }

    @Test public void listItemsKeepMarkerAndIndent() {
        List<RichText.Block> blocks = RichText.parse(MIXED);
        RichText.Block bullet = null, nested = null, ordered = null;
        for (RichText.Block block : blocks) {
            if (block.kind != RichText.Kind.LIST_ITEM) continue;
            if (block.text.equals("第一项")) bullet = block;
            else if (block.text.equals("第二层 🙂")) nested = block;
            else if (block.text.equals("有序项")) ordered = block;
        }
        assertNotNull(bullet);
        assertEquals("-", bullet.marker);
        assertEquals(0, bullet.level);
        assertNotNull(nested);
        assertEquals(1, nested.level);
        assertNotNull(ordered);
        assertEquals("1.", ordered.marker);
    }

    @Test public void inlineStylesAreFound() {
        List<RichText.Block> blocks = RichText.parse(MIXED);
        RichText.Block paragraph = null;
        for (RichText.Block block : blocks) {
            if (block.kind == RichText.Kind.PARAGRAPH && block.text.startsWith("先看")) paragraph = block;
        }
        assertNotNull(paragraph);
        // 段落会合并相邻正文行，所以只断言首行前缀，不假设两行各自成块。
        assertTrue(paragraph.text.startsWith("先看 **重点** 和 `inline`，还有 [链接](https://example.com/a)。"));
        assertTrue(paragraph.text.endsWith("价格 $5，不是公式。"));
        assertFalse(has(paragraph.spans, RichText.Style.MATH));
        assertTrue(has(paragraph.spans, RichText.Style.STRONG));
        assertTrue(has(paragraph.spans, RichText.Style.CODE));
        RichText.Span link = span(paragraph.spans, RichText.Style.LINK);
        assertEquals("链接", paragraph.text.substring(link.start, link.end));
        assertEquals("https://example.com/a", link.target);
    }

    @Test public void currencyIsNotAFormula() {
        List<RichText.Block> blocks = RichText.parse("价格 $5，不是公式。\n");
        RichText.Block paragraph = first(blocks, RichText.Kind.PARAGRAPH);
        assertFalse(has(paragraph.spans, RichText.Style.MATH));
        assertEquals("价格 $5，不是公式。", paragraph.text);
    }

    @Test public void realInlineMathStillWorks() {
        List<RichText.Block> blocks = RichText.parse("面积是 $a^2$ 平方。\n");
        RichText.Block paragraph = first(blocks, RichText.Kind.PARAGRAPH);
        RichText.Span math = span(paragraph.spans, RichText.Style.MATH);
        assertEquals("$a^2$", paragraph.text.substring(math.start, math.end));
    }

    @Test public void streamingHalfOpenFenceStaysACodeBlock() {
        String partial = "说明\n```kotlin\nval a = 1\n";
        List<RichText.Block> blocks = RichText.parse(partial);
        assertEquals(partial, rebuild(partial, blocks));
        RichText.Block code = first(blocks, RichText.Kind.CODE);
        assertFalse(code.closed);
        assertEquals("kotlin", code.marker);
        assertEquals("val a = 1", code.text);
    }

    @Test public void streamingHalfOpenLinkAndEmphasisStayLiteral() {
        String partial = "见 [文档](https://exa 和 **未闭合 以及 `code";
        List<RichText.Block> blocks = RichText.parse(partial);
        assertEquals(partial, rebuild(partial, blocks));
        RichText.Block paragraph = first(blocks, RichText.Kind.PARAGRAPH);
        assertEquals(partial.trim(), paragraph.text);
        assertTrue(paragraph.spans.isEmpty());
    }

    @Test public void tableNeedsADelimiterRowToBecomeATable() {
        String partial = "| 列A | 列B |\n| --- | --- |\n| 中 |";
        List<RichText.Block> blocks = RichText.parse(partial);
        assertEquals(partial, rebuild(partial, blocks));
        assertEquals(RichText.Kind.TABLE, blocks.get(0).kind);
        String headerOnly = "| 列A | 列B |\n";
        List<RichText.Block> header = RichText.parse(headerOnly);
        assertEquals(headerOnly, rebuild(headerOnly, header));
        assertEquals(RichText.Kind.PARAGRAPH, header.get(0).kind);
    }

    @Test public void plainTextKeepsTheSingleTextViewPath() {
        List<RichText.Block> blocks = RichText.parse("就是一句话，没有格式。\n");
        assertFalse(RichText.structured(blocks));
        assertEquals("就是一句话，没有格式。\n", rebuild("就是一句话，没有格式。\n", blocks));
    }

    @Test public void crlfAndTrailingBlankLinesArePreserved() {
        String source = "标题\r\n\r\n正文\r\n\r\n\r\n";
        List<RichText.Block> blocks = RichText.parse(source);
        assertEquals(source, rebuild(source, blocks));
        assertEquals("标题", blocks.get(0).text);
    }

    @Test public void emojiAndChineseOffsetsStayOnCodePoints() {
        String source = "🙂 **中文** 🙂\n";
        List<RichText.Block> blocks = RichText.parse(source);
        assertEquals(source, rebuild(source, blocks));
        RichText.Block paragraph = blocks.get(0);
        RichText.Span strong = span(paragraph.spans, RichText.Style.STRONG);
        assertEquals("**中文**", paragraph.text.substring(strong.start, strong.end));
    }

    @Test public void oversizedSourceFallsBackToPlain() {
        char[] values = new char[RichText.MAX_SOURCE + 1];
        java.util.Arrays.fill(values, 'x');
        String source = new String(values);
        List<RichText.Block> blocks = RichText.parse(source);
        assertEquals(1, blocks.size());
        assertEquals(RichText.Kind.PARAGRAPH, blocks.get(0).kind);
        assertFalse(RichText.structured(blocks));
        assertEquals(source, rebuild(source, blocks));
    }

    @Test public void manyBlocksStayWithinBudgetAndStayLossless() {
        StringBuilder source = new StringBuilder();
        for (int i = 0; i < RichText.MAX_BLOCKS + 50; i++) source.append("- 项").append(i).append('\n');
        String text = source.toString();
        List<RichText.Block> blocks = RichText.parse(text);
        assertTrue(blocks.size() <= RichText.MAX_BLOCKS + 1);
        assertEquals(text, rebuild(text, blocks));
    }

    @Test public void displayStripsEmphasisMarkersAndKeepsOffsets() {
        List<RichText.Block> blocks = RichText.parse("先看 **重点** 和 `inline` 结尾。\n");
        RichText.Block paragraph = blocks.get(0);
        RichText.Display shown = RichText.display(paragraph);
        assertEquals("先看 重点 和 inline 结尾。", shown.text);
        RichText.Span strong = span(shown.spans, RichText.Style.STRONG);
        assertEquals("重点", shown.text.substring(strong.start, strong.end));
        RichText.Span code = span(shown.spans, RichText.Style.CODE);
        assertEquals("inline", shown.text.substring(code.start, code.end));
    }

    @Test public void displayStripsLinkTargetButKeepsLabel() {
        List<RichText.Block> blocks = RichText.parse("见 [文档](https://example.com/a) 结束\n");
        RichText.Display shown = RichText.display(blocks.get(0));
        assertEquals("见 文档 结束", shown.text);
        RichText.Span link = span(shown.spans, RichText.Style.LINK);
        assertEquals("文档", shown.text.substring(link.start, link.end));
        assertEquals("https://example.com/a", link.target);
    }

    @Test public void displayStripsMathAndStrikeMarkers() {
        List<RichText.Block> blocks = RichText.parse("面积 $a^2$ 与 ~~旧~~ 值\n");
        RichText.Display shown = RichText.display(blocks.get(0));
        assertEquals("面积 a^2 与 旧 值", shown.text);
        RichText.Span math = span(shown.spans, RichText.Style.MATH);
        assertEquals("a^2", shown.text.substring(math.start, math.end));
        RichText.Span strike = span(shown.spans, RichText.Style.STRIKE);
        assertEquals("旧", shown.text.substring(strike.start, strike.end));
    }

    @Test public void displayKeepsNestedEmphasisOffsetsAligned() {
        List<RichText.Block> blocks = RichText.parse("**粗 *斜* 体**\n");
        RichText.Display shown = RichText.display(blocks.get(0));
        assertEquals("粗 斜 体", shown.text);
        RichText.Span strong = span(shown.spans, RichText.Style.STRONG);
        assertEquals("粗 斜 体", shown.text.substring(strong.start, strong.end));
        RichText.Span em = span(shown.spans, RichText.Style.EMPHASIS);
        assertEquals("斜", shown.text.substring(em.start, em.end));
    }

    @Test public void displayLeavesPlainTextUntouched() {
        List<RichText.Block> blocks = RichText.parse("就是一句话，没有格式。\n");
        RichText.Display shown = RichText.display(blocks.get(0));
        // 段落块的 text 是行内容，行尾换行只属于源码区间，不进显示文本。
        assertEquals("就是一句话，没有格式。", shown.text);
        assertTrue(shown.spans.isEmpty());
    }

    @Test public void displayOfCellHandlesInlineCode() {
        RichText.Display shown = RichText.displayOf("值 `a|b` 结束");
        assertEquals("值 a|b 结束", shown.text);
        RichText.Span code = span(shown.spans, RichText.Style.CODE);
        assertEquals("a|b", shown.text.substring(code.start, code.end));
    }

    @Test public void tableRightAfterProseIsNotSwallowedByTheParagraph() {
        String source = "表格如下。\nName | Value\n:--- | ---:\na,b! | `x|y`\nsecond | 2\n";
        List<RichText.Block> blocks = RichText.parse(source);
        assertEquals(source, rebuild(source, blocks));
        RichText.Block table = first(blocks, RichText.Kind.TABLE);
        assertEquals(3, table.rows.size());
        assertEquals("Name", table.rows.get(0).get(0));
        assertEquals("Value", table.rows.get(0).get(1));
        assertEquals("second", table.rows.get(2).get(0));
        assertEquals("2", table.rows.get(2).get(1));
        // 说明文字必须留在段落里，不能并进表格。
        RichText.Block paragraph = first(blocks, RichText.Kind.PARAGRAPH);
        assertEquals("表格如下。", paragraph.text);
    }

    @Test public void pipeInsideInlineCodeStaysInOneCell() {
        String source = "| 列A | 列B |\n| --- | --- |\n| 值 | `x|y` |\n";
        List<RichText.Block> blocks = RichText.parse(source);
        assertEquals(source, rebuild(source, blocks));
        RichText.Block table = first(blocks, RichText.Kind.TABLE);
        assertEquals(2, table.rows.get(1).size());
        assertEquals("`x|y`", table.rows.get(1).get(1));
        RichText.Display shown = RichText.displayOf(table.rows.get(1).get(1));
        assertEquals("x|y", shown.text);
    }

    @Test public void escapedPipeStaysInOneCell() {
        String source = "| 列A | 列B |\n| --- | --- |\n| f\\|oo | 2 |\n";
        List<RichText.Block> blocks = RichText.parse(source);
        assertEquals(source, rebuild(source, blocks));
        RichText.Block table = first(blocks, RichText.Kind.TABLE);
        assertEquals(2, table.rows.get(1).size());
        assertEquals("f|oo", table.rows.get(1).get(0));
    }

    @Test public void linkWithNestedBracketsAndParensStaysOneLink() {
        String source = "参考 [带[嵌套]的说明，注意！](https://example.org/a_(b)?q=x,y \"a title!\")。\n";
        List<RichText.Block> blocks = RichText.parse(source);
        assertEquals(source, rebuild(source, blocks));
        RichText.Block paragraph = first(blocks, RichText.Kind.PARAGRAPH);
        RichText.Span link = span(paragraph.spans, RichText.Style.LINK);
        assertEquals("带[嵌套]的说明，注意！", paragraph.text.substring(link.start, link.end));
        // URL 里的 (b) 不能被当成链接结尾，标题也不能混进目标。
        assertEquals("https://example.org/a_(b)?q=x,y", link.target);
        RichText.Display shown = RichText.display(paragraph);
        assertEquals("参考 带[嵌套]的说明，注意！。", shown.text);
    }

    /**
     * 逐字符流式追加，每一步都必须等于直接解析当前前缀。
     *
     * <p>模拟 {@code RichTextView.append()} 的真实路径：保留上一次的
     * 前缀块，从最后一块起点重解析尾部，再平移偏移。如果这条路径和
     * 一次性解析有任何分歧，流式过程中就会看到块跳变。
     */
    @Test public void incrementalAppendMatchesWholeParseOnEveryCharacter() {
        String full = MIXED;
        List<RichText.Block> carried = new ArrayList<>();
        for (int cut = 1; cut <= full.length(); cut++) {
            String prefix = full.substring(0, cut);
            List<RichText.Block> expected = RichText.parse(prefix);
            carried = incremental(carried, prefix);
            assertEquals("长度 " + cut + " 块数", expected.size(), carried.size());
            for (int i = 0; i < expected.size(); i++) {
                assertEquals("长度 " + cut + " 第 " + i + " 块类型",
                        expected.get(i).kind, carried.get(i).kind);
                assertEquals("长度 " + cut + " 第 " + i + " 块起点",
                        expected.get(i).start, carried.get(i).start);
                assertEquals("长度 " + cut + " 第 " + i + " 块终点",
                        expected.get(i).end, carried.get(i).end);
                assertEquals("长度 " + cut + " 第 " + i + " 块文本",
                        expected.get(i).text, carried.get(i).text);
            }
            assertEquals(prefix, rebuild(prefix, carried));
        }
    }

    /** 复刻 RichTextView 的增量算法，供纯 JVM 测试。 */
    private static List<RichText.Block> incremental(List<RichText.Block> carried, String text) {
        if (carried.isEmpty()) return RichText.parse(text);
        int from = carried.get(carried.size() - 1).start;
        List<RichText.Block> tail = RichText.parse(text.substring(from));
        if (tail.isEmpty()) return RichText.parse(text);
        int keep = carried.size() - 1;
        List<RichText.Block> merged = new ArrayList<>(carried.subList(0, keep));
        for (RichText.Block block : tail) {
            merged.add(new RichText.Block(block.kind, block.start + from, block.end + from,
                    block.level, block.marker, block.closed, block.text, block.spans, block.rows));
        }
        return merged;
    }

    /**
     * 尾部重解析 + 偏移平移必须等于整条解析。
     *
     * <p>这是 RichTextView.append() 用的算法：保留前面的块，从最后一块
     * 起点重解析尾部，再把偏移加回去。
     */
    @Test public void tailReparseWithOffsetMatchesWholeParse() {
        String full = MIXED;
        for (int cut = 1; cut < full.length(); cut++) {
            String prefix = full.substring(0, cut);
            List<RichText.Block> before = RichText.parse(prefix);
            if (before.isEmpty()) continue;
            int from = before.get(before.size() - 1).start;
            List<RichText.Block> tail = RichText.parse(prefix.substring(from));
            int keep = before.size() - 1;
            List<RichText.Block> merged = new ArrayList<>(before.subList(0, keep));
            for (RichText.Block block : tail) {
                merged.add(new RichText.Block(block.kind, block.start + from, block.end + from,
                        block.level, block.marker, block.closed, block.text, block.spans, block.rows));
            }
            assertEquals("长度 " + cut + " 合并后块数", before.size(), merged.size());
            for (int i = 0; i < before.size(); i++) {
                assertEquals("长度 " + cut + " 第 " + i + " 块类型",
                        before.get(i).kind, merged.get(i).kind);
                assertEquals("长度 " + cut + " 第 " + i + " 块起点",
                        before.get(i).start, merged.get(i).start);
                assertEquals("长度 " + cut + " 第 " + i + " 块终点",
                        before.get(i).end, merged.get(i).end);
            }
        }
    }

    /**
     * 取消后残留的半截正文必须还能无损渲染。
     *
     * <p>流式被取消时，磁盘上留下的是当时那一截原文，可能停在围栏中间、
     * 表格中间或链接中间。这些都必须按字面渲染，不能丢字、不能补全、
     * 不能把半截结构当成完整结构。
     */
    @Test public void cancelledPartialRepliesStayLossless() {
        String full = MIXED;
        for (int cut = 1; cut <= full.length(); cut += 3) {
            String partial = full.substring(0, cut);
            List<RichText.Block> blocks = RichText.parse(partial);
            assertEquals("截断在 " + cut + " 时不能丢字", partial, rebuild(partial, blocks));
            // 每个块的显示文本必须能从块文本推出来，不抛异常。
            for (RichText.Block block : blocks) {
                RichText.Display shown = RichText.display(block);
                assertNotNull(shown.text);
                for (RichText.Span span : shown.spans) {
                    assertTrue(span.start >= 0);
                    assertTrue(span.end <= shown.text.length());
                    assertTrue(span.end > span.start);
                }
            }
        }
    }

    /**
     * 重试：同一条原文重新解析两次，块结构必须完全一致。
     *
     * <p>重试会重建整条消息；如果解析有隐藏状态，第二次就会不一样。
     */
    @Test public void reparsingTheSameSourceIsStable() {
        List<RichText.Block> a = RichText.parse(MIXED);
        List<RichText.Block> b = RichText.parse(MIXED);
        assertEquals(a.size(), b.size());
        for (int i = 0; i < a.size(); i++) {
            assertEquals(a.get(i).kind, b.get(i).kind);
            assertEquals(a.get(i).start, b.get(i).start);
            assertEquals(a.get(i).end, b.get(i).end);
            assertEquals(a.get(i).text, b.get(i).text);
            assertEquals(a.get(i).closed, b.get(i).closed);
            assertEquals(a.get(i).spans.size(), b.get(i).spans.size());
        }
    }

    @Test public void randomMarkdownishInputRoundTrips() {
        java.util.Random random = new java.util.Random(4711);
        String[] parts = {"# ", "- ", "> ", "```", "| ", "|", "$$", "$5", "**", "_", "`", "[", "](",
                ")", "\n", "\r\n", "中", "🙂", "a", " ", "~~"};
        for (int round = 0; round < 200; round++) {
            StringBuilder source = new StringBuilder();
            int count = random.nextInt(40);
            for (int i = 0; i < count; i++) source.append(parts[random.nextInt(parts.length)]);
            String text = source.toString();
            List<RichText.Block> blocks = RichText.parse(text);
            if (text.isEmpty()) {
                assertTrue(blocks.isEmpty());
                continue;
            }
            assertEquals(text, rebuild(text, blocks));
            for (RichText.Block block : blocks) {
                for (RichText.Span span : block.spans) {
                    assertTrue(span.start >= 0);
                    assertTrue(span.end > span.start);
                    assertTrue(span.end <= block.text.length());
                }
            }
        }
    }
}
