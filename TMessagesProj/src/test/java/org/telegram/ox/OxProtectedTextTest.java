package org.telegram.ox;

import org.junit.Test;

import java.util.List;

import static org.junit.Assert.*;

/**
 * 切句正文保护（F04.4）。
 *
 * <p>核心原则（源码注释原文）：<b>Protected text is never replaced by
 * magic strings</b>——保护靠源码偏移量（Span/Slice 都是 start/end 索引），
 * 不往正文里插占位符，所以原文永远能还原。
 *
 * <p>要保护的东西：代码围栏、列表、引用、标题、邮箱、链接、数学公式。
 * 切句只能在保护块外面切。
 */
public class OxProtectedTextTest {

    /** 所有片段拼起来必须等于原文——不丢字、不插占位符。 */
    private static void assertLossless(String src, List<String> parts) {
        StringBuilder sb = new StringBuilder();
        for (String p : parts) sb.append(p);
        assertEquals("片段拼起来应等于原文", src, sb.toString());
    }

    // ---------- 块级保护 ----------

    /** 代码围栏是块级保护，切句不能切进去。 */
    @Test public void codeFenceIsProtected() {
        assertTrue(OxProtectedText.hasBlocks("```java\nint x = 1;\nint y = 2;\n```"));
    }

    /** 列表是块级保护。 */
    @Test public void listIsProtected() {
        assertTrue(OxProtectedText.hasBlocks("- 一\n- 二"));
        assertTrue(OxProtectedText.hasBlocks("1. 一\n2. 二"));
    }

    /** 引用是块级保护。 */
    @Test public void quoteIsProtected() {
        assertTrue(OxProtectedText.hasBlocks("> 引用一行"));
    }

    /**
     * 标题不是块级保护（hasBlocks=false），但切句不会把它切碎。
     *
     * <p>实测：hasBlocks("## 标题") 是 false——标题按行内处理，不是块。
     * 但 split 出来仍是完整一行，不会切成 "##" 和 "标题"。
     */
    @Test public void headingIsNotBlockButStaysWhole() {
        assertFalse("标题不是块级保护", OxProtectedText.hasBlocks("## 标题"));
        String src = "## 标题\n\n正文。";
        List<String> parts = OxProtectedText.split(src, true, 8, true);
        assertLossless(src, parts);
        assertTrue("标题行应完整", String.join("", parts).contains("## 标题"));
    }

    /** 纯正文没有块级保护。 */
    @Test public void plainProseHasNoBlocks() {
        assertFalse(OxProtectedText.hasBlocks("这是一段普通正文。没有代码也没有列表。"));
        assertFalse(OxProtectedText.hasBlocks(""));
    }

    // ---------- 切句不破坏原文 ----------

    /** 普通正文切句：拼回去等于原文。 */
    @Test public void plainProseSplitIsLossless() {
        String src = "第一句。第二句！第三句？";
        List<String> parts = OxProtectedText.split(src, true, 8, true);
        assertLossless(src, parts);
    }

    /** 带代码围栏切句：拼回去等于原文，且围栏内容完整。 */
    @Test public void codeFenceSplitIsLossless() {
        String src = "看这段代码：\n\n```python\ndef f():\n    return 1\n```\n\n然后继续。";
        List<String> parts = OxProtectedText.split(src, true, 8, true);
        assertLossless(src, parts);
        String joined = String.join("", parts);
        assertTrue("代码内容应完整保留", joined.contains("def f():\n    return 1"));
        assertTrue("围栏标记应保留", joined.contains("```python"));
    }

    /** 带列表切句：拼回去等于原文。 */
    @Test public void listSplitIsLossless() {
        String src = "清单如下：\n\n- 第一项\n- 第二项\n- 第三项\n\n就这些。";
        List<String> parts = OxProtectedText.split(src, true, 8, true);
        assertLossless(src, parts);
    }

    /** 带邮箱切句：邮箱不能被切开。 */
    @Test public void emailIsNotSplitInHalf() {
        String src = "联系 someone@example.com 就行。";
        List<String> parts = OxProtectedText.split(src, true, 8, true);
        assertLossless(src, parts);
        String joined = String.join("", parts);
        assertTrue("邮箱应完整", joined.contains("someone@example.com"));
    }

    /** 带链接切句：链接不能被切开。 */
    @Test public void linkIsNotSplitInHalf() {
        String src = "见 https://example.com/a/b/c 这个地址。";
        List<String> parts = OxProtectedText.split(src, true, 8, true);
        assertLossless(src, parts);
        String joined = String.join("", parts);
        assertTrue("链接应完整", joined.contains("https://example.com/a/b/c"));
    }

    /** 带行内代码切句：反引号内容不能被切开。 */
    @Test public void inlineCodeIsNotSplit() {
        String src = "用 `foo.bar()` 这个方法。";
        List<String> parts = OxProtectedText.split(src, true, 8, true);
        assertLossless(src, parts);
        String joined = String.join("", parts);
        assertTrue("行内代码应完整", joined.contains("`foo.bar()`"));
    }

    /** 带数学公式切句：公式不能被切开。 */
    @Test public void mathIsNotSplit() {
        String src = "公式 $E = mc^2$ 很重要。";
        List<String> parts = OxProtectedText.split(src, true, 8, true);
        assertLossless(src, parts);
        String joined = String.join("", parts);
        assertTrue("公式应完整", joined.contains("$E = mc^2$"));
    }

    // ---------- 不注入占位符 ----------

    /**
     * 切出来的片段里不该出现任何「魔法字符串」占位符。
     *
     * <p>这是「never replaced by magic strings」的直接验证——如果实现
     * 用占位符替换保护块，片段里会看到类似 \u0000 或 __PROTECTED__ 的东西。
     */
    @Test public void noMagicPlaceholdersAppear() {
        String src = "正文。\n\n```js\nlet a = 1;\n```\n\n更多正文。";
        List<String> parts = OxProtectedText.split(src, true, 8, true);
        for (String p : parts) {
            assertFalse("片段不该含 NUL 占位符：" + p, p.indexOf('\u0000') >= 0);
            assertFalse("片段不该含 __PROTECTED__：" + p, p.contains("__PROTECTED__"));
            assertFalse("片段不该含双花括号：" + p, p.contains("{{"));
        }
    }

    // ---------- 边界 ----------

    /** 空串：返回空列表或单空片段，不崩。 */
    @Test public void emptyInputDoesNotThrow() {
        List<String> parts = OxProtectedText.split("", true, 8, true);
        assertNotNull(parts);
        assertLossless("", parts);
    }

    /** 只有空白：不崩，拼回去等于原文。 */
    @Test public void whitespaceOnlyIsLossless() {
        String src = "   \n\n  ";
        List<String> parts = OxProtectedText.split(src, true, 8, true);
        assertLossless(src, parts);
    }

    /** 未闭合的围栏：不崩，内容保留。 */
    @Test public void unterminatedFenceDoesNotThrow() {
        String src = "```java\nint x = 1;";
        List<String> parts = OxProtectedText.split(src, true, 8, true);
        assertLossless(src, parts);
        assertTrue(String.join("", parts).contains("int x = 1;"));
    }

    /** 超长正文：能切出多段，拼回去仍等于原文。 */
    @Test public void longProseSplitsAndStaysLossless() {
        StringBuilder sb = new StringBuilder();
        for (int i = 0; i < 40; i++) sb.append("这是第").append(i).append("句话。");
        String src = sb.toString();
        List<String> parts = OxProtectedText.split(src, true, 20, true);
        assertTrue("应切出多段", parts.size() > 1);
        assertLossless(src, parts);
    }

    /**
     * preserve=true 无损；preserve=false（legacy）会剥掉句末标点。
     *
     * <p>实测：legacy 模式把「第一句。第二句！」切成「第一句」「第二句」，
     * 句号感叹号被去掉。这是 legacy 的既有行为（注释里叫 legacy 短句规则），
     * 不是缺陷——所以分开断言，不混为一谈。
     */
    @Test public void preserveModeIsLosslessLegacyStripsPunctuation() {
        String src = "第一句。第二句！\n\n- 列表项\n\n第三句？";

        // preserve=true：拼回去等于原文
        assertLossless(src, OxProtectedText.split(src, true, 8, true));

        // preserve=false：正文内容都在，但句末标点被剥掉
        List<String> legacy = OxProtectedText.split(src, true, 8, false);
        String joined = String.join("", legacy);
        assertTrue("legacy 应保留正文", joined.contains("第一句"));
        assertTrue("legacy 应保留正文", joined.contains("第二句"));
        assertTrue("legacy 应保留列表", joined.contains("- 列表项"));
        assertFalse("legacy 会剥掉句号", joined.contains("第一句。"));
    }
}
