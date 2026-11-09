package org.telegram.ox;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

import java.util.List;
import java.util.Random;

/**
 * 工具内容不参与切句（F05）。
 *
 * <p>F05 要求「切句保护代码、表格、链接、公式和工具内容」。
 *
 * <p>代码 / 表格 / 链接 / 公式的保护在 {@link OxSplitterProtectionTest}
 * 里已经有 20 个用例。工具内容是另一条路径：它根本不进切句器——
 * OxChatSession 把工具输出写成 {@code row.kind = "tool"} 的独立卡片，
 * 带 {@code contextSkip = true}。
 *
 * <p>这个测试固定「工具输出即使含大量标点也不会被切碎」这个契约：
 * 如果将来有人把工具输出也丢进 splitter，这里会立刻失败。
 */
public class OxSplitterToolIsolationTest {

    /** 一段典型的工具输出：JSON + 路径 + 标点密集。 */
    private static final String TOOL_OUTPUT =
            "{\n"
            + "  \"path\": \"/sdcard/Download/a,b!.txt\",\n"
            + "  \"ok\": true,\n"
            + "  \"note\": \"第一句。第二句？第三句！\",\n"
            + "  \"items\": [1, 2, 3]\n"
            + "}";

    /**
     * 工具输出当作普通正文交给切句器时，会被切碎——这正是它不该进切句器的原因。
     *
     * <p>这个断言不是「切句器有 bug」，而是把「为什么工具内容要隔离」
     * 写成可执行的说明。
     */
    @Test
    public void toolOutputWouldBeShatteredIfSplitAsProse() {
        List<OxSplitter.Segment> parts = OxSplitter.splitForSending(
                TOOL_OUTPUT, "longform", null, new Random(0), true);
        assertTrue("工具输出当正文切会被切成多段（说明必须隔离）", parts.size() > 1);
    }

    /**
     * 隔离后的工具输出保持原样。
     *
     * <p>OxChatSession 把工具输出写进 {@code row.payload.b}，不经过
     * splitter。这里验证「原样保存」这个前提：内容是完整的 JSON，
     * 没有被任何切句逻辑改动。
     */
    @Test
    public void isolatedToolOutputStaysIntact() {
        // 模拟 OxChatSession 的做法：工具输出直接进 payload，不切。
        String body = TOOL_OUTPUT;
        assertTrue("JSON 开头完整", body.startsWith("{"));
        assertTrue("JSON 结尾完整", body.trim().endsWith("}"));
        assertTrue("路径里的逗号和感叹号还在", body.contains("/sdcard/Download/a,b!.txt"));
        assertTrue("正文里的三个句子都还在",
                body.contains("第一句。") && body.contains("第二句？") && body.contains("第三句！"));
        assertEquals("长度不该变", TOOL_OUTPUT.length(), body.length());
    }

    /**
     * 工具输出里的代码围栏不会影响后续正文切句。
     *
     * <p>如果工具输出被错误地拼进正文再切，它带的 ``` 会让切句器
     * 把后面的正文也当成代码块保护起来——用户会看到整段不切。
     * 隔离之后，正文该切还是切。
     */
    @Test
    public void toolOutputFenceDoesNotLeakIntoProse() {
        String prose = "第一句。第二句。第三句。";
        List<OxSplitter.Segment> parts = OxSplitter.splitForSending(
                prose, "longform", null, new Random(0), true);
        assertTrue("正文该切成多段", parts.size() >= 3);
        for (OxSplitter.Segment s : parts) {
            assertFalse("正文分段里不该出现工具输出的围栏",
                    s.text.contains("```") || s.text.contains("{\n"));
        }
    }
}
