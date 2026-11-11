package org.telegram.ox;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

public class OxTextTest {

    @Test
    public void cjkThenLatin() {
        assertEquals("中文后接西文加空格", "共 267 条", OxText.pangu("共267条"));
    }

    @Test
    public void latinThenCjk() {
        assertEquals("西文后接中文加空格", "OrionekoX 采用", OxText.pangu("OrionekoX采用"));
    }

    @Test
    public void bothDirections() {
        assertEquals("双向都加", "OrionekoX 采用 AGPLv3 授权",
                OxText.pangu("OrionekoX采用AGPLv3授权"));
    }

    @Test
    public void pureChineseUnchanged() {
        assertEquals("纯中文不动", "记忆与对话", OxText.pangu("记忆与对话"));
    }

    @Test
    public void pureLatinUnchanged() {
        assertEquals("纯西文不动", "hello world", OxText.pangu("hello world"));
    }

    @Test
    public void idempotent() {
        String once = OxText.pangu("OrionekoX采用AGPLv3");
        String twice = OxText.pangu(once);
        assertEquals("再跑一次不该多空格", once, twice);
    }

    @Test
    public void nullAndEmptySafe() {
        assertEquals("null 返回空串", "", OxText.pangu(null));
        assertEquals("空串返回空串", "", OxText.pangu(""));
    }

    @Test
    public void codeBlockProtected() {
        String in = "看这段`code123`就行";
        String out = OxText.panguSafe(in);
        assertTrue("行内代码原样保留", out.contains("`code123`"));
    }

    @Test
    public void fencedCodeProtected() {
        String in = "示例：\n```\nint a=1;\n```\n结束";
        String out = OxText.panguSafe(in);
        assertTrue("代码块原样保留", out.contains("int a=1;"));
    }

    @Test
    public void urlProtected() {
        String in = "见https://example.com/a1b2页面";
        String out = OxText.panguSafe(in);
        assertTrue("URL 原样保留", out.contains("https://example.com/a1b2"));
    }

    @Test
    public void safeStillDoesPangu() {
        String out = OxText.panguSafe("共267条");
        assertEquals("保护版也做盘古", "共 267 条", out);
    }

    @Test
    public void noticeExplains() {
        String n = OxText.notice();
        assertTrue("应提盘古之白", n.contains("盘古之白"));
        assertTrue("应提代码块跳过", n.contains("代码块"));
    }

    @Test
    public void fullWidthPunctuationCountsAsCjk() {
        // 全角标点（，。）属于 CJK 范围，后面接西文要加空格
        String out = OxText.pangu("你好，world");
        assertTrue("全角逗号后接西文加空格", out.contains("， world"));
    }

    @Test
    public void digitsCountAsLatin() {
        assertEquals("数字算西文", "第 3 章", OxText.pangu("第3章"));
    }
}
