package org.telegram.ox.ui.terminal;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

import java.util.List;

/**
 * ANSI 转义码解析。
 *
 * <p><b>为什么需要这个测试</b>：2026-11-11 查 G1-4「终端配色预设 ≥ 6 套」时发现，
 * 整个 terminal 包里 {@code grep "ansi|ANSI|\033|\u001b"} 零命中——
 * 终端完全不解析 ANSI。跑 {@code ls --color} 会看到原始转义码。
 */
public class OxAnsiParserTest {

    private static final char E = '\u001B';

    @Test
    public void plainTextIsSingleSegment() {
        List<OxAnsiParser.Segment> segs = OxAnsiParser.parse("hello world");
        assertEquals("应是 1 段", 1, segs.size());
        assertEquals("文本应原样", "hello world", segs.get(0).text);
        assertFalse("不该有样式", segs.get(0).styled());
    }

    @Test
    public void basicForegroundColor() {
        // ESC[31m 红色
        List<OxAnsiParser.Segment> segs = OxAnsiParser.parse(E + "[31mred");
        assertEquals("应是 1 段", 1, segs.size());
        assertEquals("文本应是 red", "red", segs.get(0).text);
        assertEquals("应是红色", OxAnsiParser.basicColor(1, false), segs.get(0).fg);
    }

    @Test
    public void resetClearsColor() {
        // ESC[31mred ESC[0mplain
        List<OxAnsiParser.Segment> segs = OxAnsiParser.parse(E + "[31mred" + E + "[0mplain");
        assertEquals("应是 2 段", 2, segs.size());
        assertEquals("第一段 red", "red", segs.get(0).text);
        assertEquals("第一段有颜色", OxAnsiParser.basicColor(1, false), segs.get(0).fg);
        assertEquals("第二段 plain", "plain", segs.get(1).text);
        assertEquals("第二段无颜色", OxAnsiParser.NO_COLOR, segs.get(1).fg);
    }

    @Test
    public void boldAndUnderline() {
        List<OxAnsiParser.Segment> segs = OxAnsiParser.parse(E + "[1;4mboth" + E + "[0m");
        assertEquals("应是 1 段", 1, segs.size());
        assertTrue("应粗体", segs.get(0).bold);
        assertTrue("应下划线", segs.get(0).underline);
    }

    @Test
    public void brightColors() {
        // ESC[91m 亮红
        List<OxAnsiParser.Segment> segs = OxAnsiParser.parse(E + "[91mbright");
        assertEquals("应是亮红", OxAnsiParser.basicColor(1, true), segs.get(0).fg);
    }

    @Test
    public void backgroundColor() {
        // ESC[41m 红底
        List<OxAnsiParser.Segment> segs = OxAnsiParser.parse(E + "[41mbg");
        assertEquals("应是红底", OxAnsiParser.basicColor(1, false), segs.get(0).bg);
    }

    @Test
    public void color256() {
        // ESC[38;5;196m 纯红
        List<OxAnsiParser.Segment> segs = OxAnsiParser.parse(E + "[38;5;196mr");
        assertEquals("应是 1 段", 1, segs.size());
        assertEquals("应是 256 色里的 196", OxAnsiParser.color256(196), segs.get(0).fg);
        assertEquals("196 应是纯红", 0xFFFF0000, segs.get(0).fg);
    }

    @Test
    public void trueColor() {
        // ESC[38;2;18;52;86m 真彩
        List<OxAnsiParser.Segment> segs = OxAnsiParser.parse(E + "[38;2;18;52;86mtc");
        assertEquals("应是真彩", 0xFF123456, segs.get(0).fg);
    }

    @Test
    public void reverseVideo() {
        List<OxAnsiParser.Segment> segs = OxAnsiParser.parse(E + "[7mrev");
        assertTrue("应反显", segs.get(0).reverse);
    }

    @Test
    public void lsColorOutputParses() {
        // 真实 ls --color 输出：ESC[01;34m 目录
        String ls = E + "[01;34mDocuments" + E + "[0m  " + E + "[01;32mscript.sh" + E + "[0m";
        List<OxAnsiParser.Segment> segs = OxAnsiParser.parse(ls);
        // 3 段：Documents（蓝粗）/ 两个空格（默认）/ script.sh（绿粗）
        // 末尾的 ESC[0m 之后没有文本，不产生段
        assertEquals("应拆成 3 段，实际 " + segs.size(), 3, segs.size());
        // 第一段是目录名，蓝色 + 粗体
        assertEquals("第一段是 Documents", "Documents", segs.get(0).text);
        assertEquals("应是蓝色", OxAnsiParser.basicColor(4, false), segs.get(0).fg);
        assertTrue("应粗体", segs.get(0).bold);
    }

    @Test
    public void cursorMovesAreStripped() {
        // ESC[2J 清屏 + ESC[H 归位 + 文本
        List<OxAnsiParser.Segment> segs = OxAnsiParser.parse(E + "[2J" + E + "[Htext");
        assertEquals("应只剩 text", "text", OxAnsiParser.strip(E + "[2J" + E + "[Htext"));
    }

    @Test
    public void stripRemovesAllEscapes() {
        String raw = E + "[31mred" + E + "[0m " + E + "[1;32mgreen" + E + "[0m";
        assertEquals("应只剩纯文本", "red green", OxAnsiParser.strip(raw));
    }

    @Test
    public void hasAnsiDetects() {
        assertTrue("应检测到", OxAnsiParser.hasAnsi(E + "[31mx"));
        assertFalse("纯文本不该检测到", OxAnsiParser.hasAnsi("plain"));
        assertFalse("null 不该检测到", OxAnsiParser.hasAnsi(null));
    }

    @Test
    public void emptyInputIsSafe() {
        assertNotNull("null 应返回空列表", OxAnsiParser.parse(null));
        assertTrue("null 应是空", OxAnsiParser.parse(null).isEmpty());
        assertTrue("空串应是空", OxAnsiParser.parse("").isEmpty());
    }

    @Test
    public void unclosedEscapeIsSafe() {
        // 未闭合的转义码不该崩
        List<OxAnsiParser.Segment> segs = OxAnsiParser.parse("before" + E + "[31");
        assertNotNull("不该返回 null", segs);
        // 未闭合时丢掉剩余，只留 before
        assertEquals("应只留 before", "before", OxAnsiParser.strip("before" + E + "[31"));
    }

    @Test
    public void color256Grayscale() {
        // 232-255 是灰阶
        int c232 = OxAnsiParser.color256(232);
        int c255 = OxAnsiParser.color256(255);
        assertEquals("232 应是 #080808", 0xFF080808, c232);
        assertEquals("255 应是 #EEEEEE", 0xFFEEEEEE, c255);
    }

    @Test
    public void color256Cube() {
        // 16-231 是 6x6x6 立方
        assertEquals("16 应是黑", 0xFF000000, OxAnsiParser.color256(16));
        assertEquals("231 应是白", 0xFFFFFFFF, OxAnsiParser.color256(231));
    }

    @Test
    public void noticeExplainsScope() {
        String n = OxAnsiParser.noticeText();
        assertTrue("应提到 SGR", n.contains("SGR"));
        assertTrue("应提到 256 色", n.contains("256"));
        assertTrue("应提到真彩", n.contains("真彩"));
        assertTrue("应说明 CSI 被剥离", n.contains("剥离"));
    }
}
