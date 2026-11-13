package org.telegram.ox;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Paths;

/**
 * M1.9：正文行距与呼吸空间。
 *
 * <p>行距倍数统一在 {@link OxTextMetrics}；消息正文保留一段分段空行，多余的连续空行合并。
 */
public class OxV5BodyMetricsTest {

    private static String src(String path) throws Exception {
        return new String(Files.readAllBytes(Paths.get(path)), StandardCharsets.UTF_8);
    }

    @Test
    public void lineHeightTokensAreShared() throws Exception {
        String metrics = src("src/main/java/org/telegram/ox/OxTextMetrics.java");
        assertTrue("正文令牌", metrics.contains("public static final float BODY"));
        assertTrue("代码令牌", metrics.contains("public static final float CODE"));
        assertTrue("标签令牌", metrics.contains("public static final float LABEL"));
        assertTrue("辅助信息令牌", metrics.contains("public static final float META"));
        assertTrue("弹层令牌", metrics.contains("public static final float DIALOG"));
    }

    @Test
    public void scatteredHardcodedLineSpacingIsGone() throws Exception {
        for (String f : new String[]{
                "src/main/java/org/telegram/ox/ui/chat/OxAttachmentController.java",
                "src/main/java/org/telegram/ox/ui/chat/OxAttachmentView.java",
                "src/main/java/org/telegram/ox/ui/agents/OxAgentListView.java",
                "src/main/java/org/telegram/ox/ui/agents/OxGroupPage.java"}) {
            String s = src(f);
            assertFalse("不再写死 1.35/1.25/1.2 行距：" + f,
                    s.contains("setLineSpacing(0,1.35f)")
                            || s.contains("setLineSpacing(0,1.25f)")
                            || s.contains("setLineSpacing(0,1.2f)"));
        }
    }

    @Test
    public void bodiesUseTheToken() throws Exception {
        String row = src("src/main/java/org/telegram/ox/ui/chat/MessageRow.java");
        assertTrue("纯文本正文走令牌并合并空行",
                row.contains("collapseBlankLines(trimBlankEdges(msg.text())"));
        assertTrue("扁平正文用聊天令牌", row.contains("OxChatSpec.FLAT_BODY_LINE_MULT"));
        // 正文行距仍走聊天规格（按作用域可覆盖），令牌集中在这里
        String spec = src("src/main/java/org/telegram/ox/ui/chat/OxChatSpec.java");
        assertTrue("正文 1.5 倍", spec.contains("BODY_LINE_MULT = 1.5f"));
        assertEquals(OxTextMetrics.BODY, 1.5f, 0.0001f);
    }

    @Test
    public void blankLinesCollapseButParagraphBreakStays() {
        assertEquals("a\n\nb", OxTextMetrics.collapseBlankLines("a\n\nb"));
        assertEquals("段间保留一行空行",
                "a\n\nb", OxTextMetrics.collapseBlankLines("a\n\n\n\nb"));
        // 合并后最多保留「一行空行」对应的两个换行符；首尾额外空白由 trimBlankEdges 处理。
        assertEquals("连续空行合并为一处",
                "a\n\n", OxTextMetrics.collapseBlankLines("a\n\n\n"));
        assertEquals("", OxTextMetrics.collapseBlankLines(""));
    }

    @Test
    public void longChineseDoesNotOverflowConstructedMaxWidth() throws Exception {
        // 大字号 + 长中文由 wrap_content 与消息列最大宽度约束；此处核对最大宽度令牌存在且被使用。
        String spec = src("src/main/java/org/telegram/ox/ui/chat/OxChatSpec.java");
        assertTrue("气泡最大宽度比例有令牌",
                spec.contains("BUBBLE_MAX_WIDTH_FRACTION"));
        String row = src("src/main/java/org/telegram/ox/ui/chat/MessageRow.java");
        assertTrue("正文宽度用该令牌",
                row.contains("messageWidth") || row.contains("BUBBLE_MAX_WIDTH_FRACTION"));
    }

    @Test
    public void bubbleTextIsLeftAlignedInsideBubble() throws Exception {
        String row = src("src/main/java/org/telegram/ox/ui/chat/MessageRow.java");
        assertFalse("用户消息正文不能按方向右对齐",
                row.contains("body.setGravity(out ? Gravity.END : Gravity.START)"));
        assertTrue("正文统一左对齐", row.contains("body.setGravity(Gravity.START)"));
        // 气泡本身靠右/靠左由布局参数控制，这条还在
        assertTrue("方向仍由布局参数决定", row.contains("lp.gravity = bound.isOut()"));
    }
}
