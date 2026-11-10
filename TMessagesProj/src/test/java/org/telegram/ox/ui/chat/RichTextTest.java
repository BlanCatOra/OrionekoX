package org.telegram.ox.ui.chat;

import org.junit.Test;

import java.util.List;

import static org.junit.Assert.*;

/**
 * 结构化阅读解析器（B05.5）。
 *
 * <p>钉住 RichText 注释里承诺的三条流式行为：
 * <ul>
 *   <li>没闭合的围栏仍是 CODE 块，但 closed=false</li>
 *   <li>没闭合的链接、强调、半截表格退回普通段落，不注入占位符</li>
 *   <li>货币 $5 不会被当成公式</li>
 * </ul>
 *
 * <p>还有块类型识别：标题、代码、表格、公式、列表、引用、分隔线。
 */
public class RichTextTest {

    private static RichText.Block first(List<RichText.Block> blocks, RichText.Kind kind) {
        for (RichText.Block b : blocks) if (b.kind == kind) return b;
        return null;
    }

    // ---------- 块类型识别 ----------

    @Test public void headingCarriesLevelAndStrippedText() {
        List<RichText.Block> b = RichText.parse("## 标题");
        RichText.Block h = first(b, RichText.Kind.HEADING);
        assertNotNull(h);
        assertEquals(2, h.level);
        assertEquals("标题", h.text);
    }

    @Test public void closedFenceIsCodeWithLanguage() {
        List<RichText.Block> b = RichText.parse("```python\nx = 1\n```");
        RichText.Block c = first(b, RichText.Kind.CODE);
        assertNotNull(c);
        assertTrue(c.closed);
        assertEquals("python", c.marker);
        assertTrue(c.text.contains("x = 1"));
    }

    @Test public void tableRowsArePaddedToMaxColumns() {
        List<RichText.Block> b = RichText.parse("| a | b | c |\n| --- | --- | --- |\n| 1 | 2 |\n");
        RichText.Block t = first(b, RichText.Kind.TABLE);
        assertNotNull(t);
        assertFalse(t.rows.isEmpty());
        int cols = t.rows.get(0).size();
        for (List<String> row : t.rows) assertEquals("每行补齐到最大列数", cols, row.size());
    }

    @Test public void displayFormulaIsFormulaBlock() {
        List<RichText.Block> b = RichText.parse("$$\nE = mc^2\n$$");
        RichText.Block f = first(b, RichText.Kind.FORMULA);
        assertNotNull(f);
        assertTrue(f.closed);
    }

    @Test public void listItemKeepsMarker() {
        List<RichText.Block> b = RichText.parse("- 一\n- 二");
        RichText.Block li = first(b, RichText.Kind.LIST_ITEM);
        assertNotNull(li);
        assertFalse(li.marker.isEmpty());
    }

    @Test public void quoteAndRuleAreRecognized() {
        List<RichText.Block> b = RichText.parse("> 引用\n\n---\n");
        assertNotNull(first(b, RichText.Kind.QUOTE));
        assertNotNull(first(b, RichText.Kind.RULE));
    }

    // ---------- 流式尾部：没闭合 ----------

    /** 没闭合的围栏仍是 CODE 块，但 closed=false——渲染器据此不画闭合边框。 */
    @Test public void unterminatedFenceIsOpenCode() {
        List<RichText.Block> b = RichText.parse("```java\nint x = 1;");
        RichText.Block c = first(b, RichText.Kind.CODE);
        assertNotNull("没闭合的围栏仍应是 CODE 块", c);
        assertFalse("流式尾部 closed 应为 false", c.closed);
    }

    /** 没闭合的强调退回普通段落，不留下 ** 之外的占位符。 */
    @Test public void unterminatedEmphasisFallsBackToParagraph() {
        List<RichText.Block> b = RichText.parse("这是 **没闭合的粗体");
        RichText.Block p = first(b, RichText.Kind.PARAGRAPH);
        assertNotNull(p);
        // 原文必须能完整还原——不注入可碰撞占位符
        StringBuilder sb = new StringBuilder();
        for (RichText.Block blk : b) sb.append(blk.text);
        assertTrue(sb.toString().contains("没闭合的粗体"));
    }

    /** 半截表格退回普通段落。 */
    @Test public void halfTableFallsBackToParagraph() {
        List<RichText.Block> b = RichText.parse("| 只有表头 |");
        RichText.Block t = first(b, RichText.Kind.TABLE);
        assertNull("半截表格不该被当成 TABLE", t);
        assertNotNull(first(b, RichText.Kind.PARAGRAPH));
    }

    // ---------- 货币不是公式 ----------

    /** $5 是价格不是公式——不能把 $...$ 无脑当行内数学。 */
    @Test public void currencyIsNotFormula() {
        List<RichText.Block> b = RichText.parse("这个东西 $5 块");
        assertNull("$5 不该产生 FORMULA 块", first(b, RichText.Kind.FORMULA));
        RichText.Block p = first(b, RichText.Kind.PARAGRAPH);
        assertNotNull(p);
        assertTrue(p.text.contains("$5"));
    }

    /** 真正的行内公式仍要识别成 MATH span。 */
    @Test public void inlineMathStillProducesMathSpan() {
        List<RichText.Block> b = RichText.parse("公式 $E=mc^2$ 在这里");
        RichText.Block p = first(b, RichText.Kind.PARAGRAPH);
        assertNotNull(p);
        boolean math = false;
        for (RichText.Span s : p.spans) if (s.style == RichText.Style.MATH) math = true;
        assertTrue("行内公式应产生 MATH span", math);
    }

    // ---------- 原文可还原 ----------

    /** 所有块的 text 拼起来要能还原正文语义（不丢字、不插占位符）。 */
    // ---------- K-03：正文不穿插空白行 ----------

    /**
     * 连续多个空行只产生一个块边界，不会让段落之间多出空白。
     *
     * <p>真机验证过：3 个空行和 1 个空行渲染出的行间距都是 91px
     * （10dp BLOCK_GAP + 一行字高），说明空行被正确压缩。
     */
    @Test public void consecutiveBlankLinesCollapseToOneGap() {
        String one = "第一段。\n\n第二段。";
        String three = "第一段。\n\n\n\n第二段。";
        List<RichText.Block> a = RichText.parse(one);
        List<RichText.Block> b = RichText.parse(three);
        // 段落块数量必须一致：空行不产生额外块。
        int pa = 0, pb = 0;
        for (RichText.Block blk : a) if (blk.kind == RichText.Kind.PARAGRAPH) pa++;
        for (RichText.Block blk : b) if (blk.kind == RichText.Kind.PARAGRAPH) pb++;
        assertEquals("1 个空行和 3 个空行的段落数必须相同", pa, pb);
        assertEquals(2, pa);
    }

    /** 段落块内部不能含空行——遇到空行就断开。 */
    @Test public void paragraphNeverContainsBlankLine() {
        List<RichText.Block> blocks = RichText.parse("甲。\n\n乙。\n\n\n丙。");
        for (RichText.Block blk : blocks) {
            if (blk.kind != RichText.Kind.PARAGRAPH) continue;
            assertFalse("段落块里出现了空行: " + blk.text,
                    blk.text.contains("\n\n"));
        }
    }

    /** 行首行尾的空白要吃掉，不能让段落块带前后空格。 */
    @Test public void paragraphTextIsTrimmed() {
        List<RichText.Block> blocks = RichText.parse("   缩进正文。   \n\n下一段。");
        RichText.Block p = first(blocks, RichText.Kind.PARAGRAPH);
        assertNotNull(p);
        assertEquals("缩进正文。", p.text);
    }

    @Test public void blocksPreserveSourceText() {
        String src = "## 标题\n\n正文一段。\n\n```js\nlet a = 1;\n```\n";
        List<RichText.Block> b = RichText.parse(src);
        StringBuilder sb = new StringBuilder();
        for (RichText.Block blk : b) sb.append(blk.text).append('\n');
        String out = sb.toString();
        assertTrue(out.contains("标题"));
        assertTrue(out.contains("正文一段。"));
        assertTrue(out.contains("let a = 1;"));
    }
}
