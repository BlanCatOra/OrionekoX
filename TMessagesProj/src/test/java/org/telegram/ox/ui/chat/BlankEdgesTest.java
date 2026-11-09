package org.telegram.ox.ui.chat;

import org.junit.Test;

import java.lang.reflect.Method;

import static org.junit.Assert.*;

/**
 * B05：清除无语义的空白段落。
 *
 * <p>trimBlankEdges 是 MessageRow 的私有静态方法，这里用反射验证：
 * 首尾空行去掉、中间空行保留、正文内容一字不改。
 */
public class BlankEdgesTest {

    private static String trim(String s) throws Exception {
        Method m = MessageRow.class.getDeclaredMethod("trimBlankEdges", String.class);
        m.setAccessible(true);
        return (String) m.invoke(null, s);
    }

    @Test public void leadingBlankLinesAreRemoved() throws Exception {
        assertEquals("正文", trim("\n\n正文"));
        assertEquals("正文", trim("\r\n\r\n正文"));
    }

    @Test public void trailingBlankLinesAreRemoved() throws Exception {
        assertEquals("正文", trim("正文\n\n"));
        assertEquals("正文", trim("正文\r\n\r\n"));
    }

    @Test public void bothEndsAreTrimmed() throws Exception {
        // 行内首尾空格属于正文内容，不删；只删整行都是空白的行。
        assertEquals("  正文  ", trim("\n\n  正文  \n\n"));
    }

    @Test public void middleBlankLinesAreKept() throws Exception {
        assertEquals("第一段\n\n第二段", trim("第一段\n\n第二段"));
        assertEquals("第一段\n\n\n第二段", trim("\n第一段\n\n\n第二段\n"));
    }

    @Test public void indentedContentIsPreserved() throws Exception {
        // 代码块缩进不能被当成「空白行」删掉。
        assertEquals("    indented", trim("    indented"));
        assertEquals("a\n    b\nc", trim("a\n    b\nc"));
    }

    @Test public void whitespaceOnlyBecomesEmpty() throws Exception {
        assertEquals("", trim("\n\n\n"));
        assertEquals("", trim("   \n\t\n  "));
        assertEquals("", trim(""));
        assertEquals("", trim(null));
    }

    @Test public void ordinaryTextIsUntouched() throws Exception {
        String text = "普通一句话，没有空行。";
        assertEquals(text, trim(text));
    }

    @Test public void tabsAndSpacesInsideLineSurvive() throws Exception {
        assertEquals("a\tb  c", trim("a\tb  c"));
    }
}
