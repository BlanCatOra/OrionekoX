package org.telegram.ox.ui.chat;

import org.telegram.ox.OxAttachmentFiles;

import org.junit.Test;

import java.nio.charset.StandardCharsets;

import static org.junit.Assert.*;

/**
 * 附件名处理（D04.5）。
 *
 * <p>两条硬要求：
 * <ul>
 *   <li>磁盘名保留扩展名，且按 <b>UTF-8 字节</b>截断——中文 3 字节、
 *       emoji 4 字节，按字符数截会超出文件系统限制</li>
 *   <li>截断落在整码点上，不能把 emoji 劈成半个（劈了就是乱码）</li>
 * </ul>
 *
 * <p>显示名原样保留在消息里，只有磁盘名被缩短。
 */
public class OxAttachmentFilesTest {

    private static int utf8(String s) {
        return s.getBytes(StandardCharsets.UTF_8).length;
    }

    // ---------- 安全化 ----------

    @Test public void controlAndPathCharsBecomeUnderscore() {
        assertEquals("a_b_c", OxAttachmentFiles.displayName("a/b\\c"));
        assertEquals("a_b", OxAttachmentFiles.displayName("a:b"));
        assertEquals("a_b", OxAttachmentFiles.displayName("a*b"));
        assertEquals("a_b", OxAttachmentFiles.displayName("a?b"));
        assertEquals("a_b", OxAttachmentFiles.displayName("a\"b"));
        assertEquals("a_b", OxAttachmentFiles.displayName("a<b"));
        assertEquals("a_b", OxAttachmentFiles.displayName("a>b"));
        assertEquals("a_b", OxAttachmentFiles.displayName("a|b"));
    }

    @Test public void emptyOrDotNamesFallBack() {
        assertEquals("附件", OxAttachmentFiles.displayName(null));
        assertEquals("附件", OxAttachmentFiles.displayName(""));
        assertEquals("附件", OxAttachmentFiles.displayName("   "));
        assertEquals("附件", OxAttachmentFiles.displayName("."));
        assertEquals("附件", OxAttachmentFiles.displayName(".."));
    }

    @Test public void normalNamesPassThrough() {
        assertEquals("report.pdf", OxAttachmentFiles.displayName("report.pdf"));
        assertEquals("季度报告.docx", OxAttachmentFiles.displayName("季度报告.docx"));
        assertEquals("🎉庆祝.png", OxAttachmentFiles.displayName("🎉庆祝.png"));
    }

    // ---------- 长名截断 ----------

    @Test public void shortNamesAreUnchanged() {
        String name = "short.txt";
        assertEquals(name, OxAttachmentFiles.safeName(name));
    }

    /** 长中文名：截断后 UTF-8 字节数 ≤180，且扩展名还在。 */
    @Test public void longChineseNameKeepsExtensionWithinByteBudget() {
        StringBuilder sb = new StringBuilder();
        for (int i = 0; i < 200; i++) sb.append('报');   // 200 × 3 = 600 字节
        String name = sb + ".pdf";
        String safe = OxAttachmentFiles.safeName(name);
        assertTrue("截断后字节数应 ≤180，实际 " + utf8(safe), utf8(safe) <= 180);
        assertTrue("扩展名应保留", safe.endsWith(".pdf"));
        assertTrue("应保留部分中文", safe.startsWith("报"));
    }

    /** 长 emoji 名：不能劈成半个码点。 */
    @Test public void longEmojiNameNeverSplitsCodePoint() {
        StringBuilder sb = new StringBuilder();
        for (int i = 0; i < 100; i++) sb.append("🎉");   // 100 × 4 = 400 字节
        String name = sb + ".png";
        String safe = OxAttachmentFiles.safeName(name);
        assertTrue("字节数应 ≤180，实际 " + utf8(safe), utf8(safe) <= 180);
        assertTrue("扩展名应保留", safe.endsWith(".png"));
        // 逐码点检查：每个都是完整 emoji，不是半个代理对
        String stem = safe.substring(0, safe.length() - ".png".length());
        int count = stem.codePointCount(0, stem.length());
        assertEquals("不该出现半个代理对", count * 2, stem.length());
        for (int i = 0; i < stem.length(); ) {
            int cp = stem.codePointAt(i);
            assertEquals("码点应为 🎉", 0x1F389, cp);
            i += Character.charCount(cp);
        }
    }

    /** 混合：中文 + emoji + 长扩展名。 */
    @Test public void mixedLongNameKeepsShortExtension() {
        StringBuilder sb = new StringBuilder();
        for (int i = 0; i < 80; i++) sb.append("文🎉");
        String name = sb + ".jpeg";
        String safe = OxAttachmentFiles.safeName(name);
        assertTrue("字节数应 ≤180", utf8(safe) <= 180);
        assertTrue("扩展名应保留", safe.endsWith(".jpeg"));
    }

    /**
     * 扩展名过长（>32 字节）时不当作扩展名，整串按字节截断。
     *
     * <p>构造：180 字节主干 + 60 字节「扩展名」，总 241 字节，必须截断。
     * 因为后缀超 32 字节，suffix 取空，截断落在主干里——结果不该以那串
     * 60 个 x 结尾。
     */
    @Test public void overlyLongExtensionIsNotPreserved() {
        StringBuilder sb = new StringBuilder();
        for (int i = 0; i < 200; i++) sb.append('a');  // 200 字节主干
        sb.append('.');
        for (int i = 0; i < 60; i++) sb.append('x');   // 60 字节「扩展名」
        String name = sb.toString();
        assertTrue("构造的名字应超过 180 字节，实际 " + utf8(name), utf8(name) > 180);

        String safe = OxAttachmentFiles.safeName(name);
        assertTrue("字节数应 ≤180，实际 " + utf8(safe), utf8(safe) <= 180);
        assertFalse("超长扩展名不该被特殊保留", safe.endsWith("." + "x".repeat(60)));
    }

    /** 没有扩展名的长名：直接按字节截断。 */
    @Test public void longNameWithoutExtensionIsTruncated() {
        StringBuilder sb = new StringBuilder();
        for (int i = 0; i < 200; i++) sb.append('字');
        String safe = OxAttachmentFiles.safeName(sb.toString());
        assertTrue("字节数应 ≤180", utf8(safe) <= 180);
        assertFalse("不该凭空加扩展名", safe.contains("."));
    }

    /** 恰好 180 字节：不截断。 */
    @Test public void exactlyAtBudgetIsUnchanged() {
        StringBuilder sb = new StringBuilder();
        for (int i = 0; i < 60; i++) sb.append('字');   // 180 字节
        String name = sb.toString();
        assertEquals(180, utf8(name));
        assertEquals(name, OxAttachmentFiles.safeName(name));
    }

    /** 181 字节：截断到 ≤180。 */
    @Test public void oneByteOverBudgetIsTruncated() {
        StringBuilder sb = new StringBuilder();
        for (int i = 0; i < 60; i++) sb.append('字');
        sb.append('a');   // 181 字节
        String safe = OxAttachmentFiles.safeName(sb.toString());
        assertTrue("字节数应 ≤180，实际 " + utf8(safe), utf8(safe) <= 180);
    }

    /** 安全化后的名字再截断：路径分隔符不会漏进磁盘名。 */
    @Test public void sanitizeHappensBeforeTruncation() {
        StringBuilder sb = new StringBuilder();
        for (int i = 0; i < 100; i++) sb.append("a/b");
        String safe = OxAttachmentFiles.safeName(sb.toString());
        assertFalse("不该含路径分隔符", safe.contains("/"));
        assertTrue("字节数应 ≤180", utf8(safe) <= 180);
    }
}
