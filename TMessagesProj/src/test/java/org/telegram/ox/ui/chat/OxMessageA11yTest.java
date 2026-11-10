package org.telegram.ox.ui.chat;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

/** F-11：消息气泡的 TalkBack 语义格式。 */
public class OxMessageA11yTest {

    @Test
    public void userMessageReadsAsISaid() {
        String s = OxMessageA11y.describe(true, "我", OxMessageA11y.Kind.TEXT,
                "帮我看下这份合同", null, "14:23");
        assertTrue("用户消息应以「我说：」开头：" + s, s.startsWith("我说："));
        assertTrue("应含内容：" + s, s.contains("帮我看下这份合同"));
        assertTrue("应含时间：" + s, s.contains("14:23"));
    }

    @Test
    public void assistantMessageReadsAsNameReplied() {
        String s = OxMessageA11y.describe(false, "Summarizer", OxMessageA11y.Kind.TEXT,
                "合同没问题", null, "14:24");
        assertTrue("助手消息应以名字开头：" + s, s.startsWith("Summarizer 回复："));
        assertTrue("应含内容：" + s, s.contains("合同没问题"));
    }

    @Test
    public void toolCardReadsToolAndStatus() {
        String s = OxMessageA11y.describe(false, "Agent", OxMessageA11y.Kind.TOOL,
                "read_file 完成", null, "14:25");
        assertTrue("工具卡片应提「调用了工具」：" + s, s.contains("调用了工具"));
        assertTrue("应含结果摘要：" + s, s.contains("read_file 完成"));
    }

    @Test
    public void imageReadsAsSentImage() {
        String s = OxMessageA11y.describe(true, "我", OxMessageA11y.Kind.IMAGE,
                "", null, "14:26");
        assertTrue("图片应读「发了一张图片」：" + s, s.contains("发了一张图片"));
    }

    @Test
    public void fileReadsWithFileName() {
        String s = OxMessageA11y.describe(true, "我", OxMessageA11y.Kind.FILE,
                "", "report.pdf", "14:27");
        assertTrue("文件应提文件名：" + s, s.contains("report.pdf"));
        assertTrue("文件应读「发了一个文件」：" + s, s.contains("发了一个文件"));
    }

    @Test
    public void systemMessageReadsAsSystem() {
        String s = OxMessageA11y.describe(false, "Agent", OxMessageA11y.Kind.SYSTEM,
                "对话已清空", null, null);
        assertTrue("系统消息应以「系统消息」开头：" + s, s.startsWith("系统消息"));
    }

    @Test
    public void workingReadsAsProcessing() {
        String s = OxMessageA11y.describe(false, "Agent", OxMessageA11y.Kind.WORKING,
                "正在读文件", null, null);
        assertTrue("工作中应读「正在处理」：" + s, s.contains("正在处理"));
    }

    @Test
    public void emptySenderFallsBackToAgent() {
        String s = OxMessageA11y.describe(false, "", OxMessageA11y.Kind.TEXT,
                "hi", null, null);
        assertTrue("空发送者应回退到 Agent：" + s, s.startsWith("Agent 回复："));
    }

    @Test
    public void nullSenderFallsBackToAgent() {
        String s = OxMessageA11y.describe(false, null, OxMessageA11y.Kind.TEXT,
                "hi", null, null);
        assertTrue("null 发送者应回退到 Agent：" + s, s.startsWith("Agent 回复："));
    }

    @Test
    public void summarizeFlattensNewlines() {
        assertEquals("第一行 第二行",
                OxMessageA11y.summarize("第一行\n第二行"));
    }

    @Test
    public void summarizeCollapsesSpaces() {
        assertEquals("a b", OxMessageA11y.summarize("a    b"));
    }

    @Test
    public void summarizeTruncatesLongText() {
        StringBuilder sb = new StringBuilder();
        for (int i = 0; i < 100; i++) sb.append('x');
        String s = OxMessageA11y.summarize(sb.toString());
        assertEquals(OxMessageA11y.SUMMARY_MAX + 1, s.length());
        assertTrue("应带省略号：" + s, s.endsWith("…"));
    }

    @Test
    public void summarizeHandlesNull() {
        assertEquals("", OxMessageA11y.summarize(null));
    }

    @Test
    public void fromChatKindMapsEveryKind() {
        assertEquals(OxMessageA11y.Kind.TEXT, OxMessageA11y.fromChatKind("TEXT"));
        assertEquals(OxMessageA11y.Kind.IMAGE, OxMessageA11y.fromChatKind("IMAGE"));
        assertEquals(OxMessageA11y.Kind.FILE, OxMessageA11y.fromChatKind("FILE"));
        assertEquals(OxMessageA11y.Kind.TOOL, OxMessageA11y.fromChatKind("TOOL"));
        assertEquals(OxMessageA11y.Kind.WORKING, OxMessageA11y.fromChatKind("WORKING"));
        assertEquals(OxMessageA11y.Kind.SYSTEM, OxMessageA11y.fromChatKind("SYSTEM"));
    }

    @Test
    public void fromChatKindDefaultsToText() {
        assertEquals(OxMessageA11y.Kind.TEXT, OxMessageA11y.fromChatKind(null));
        assertEquals(OxMessageA11y.Kind.TEXT, OxMessageA11y.fromChatKind("UNKNOWN"));
    }

    @Test
    public void noTimeLabelOmitsComma() {
        String s = OxMessageA11y.describe(true, "我", OxMessageA11y.Kind.TEXT,
                "hi", null, null);
        assertFalse("没有时间时不该有尾部逗号：" + s, s.endsWith("，"));
    }
}
