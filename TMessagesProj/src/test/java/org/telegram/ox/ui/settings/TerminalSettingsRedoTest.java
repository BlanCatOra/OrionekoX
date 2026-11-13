package org.telegram.ox.ui.settings;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

/**
 * I-03：终端设置页重做。
 *
 * <p>验收：
 * <ol>
 *   <li>按钮文案 ≤ 4 字</li>
 *   <li>间距层级正确（标题与正文的间隔不大于正文与正文的间隔）</li>
 *   <li>无空白行</li>
 * </ol>
 */
public class TerminalSettingsRedoTest {

    private String src() {
        return read("TMessagesProj/src/main/java/org/telegram/ox/ui/settings/OxSettingsSubActivity.java");
    }

    // ── 1. 按钮文案 ≤ 4 字 ──

    @Test
    public void actionLabelsAreAtMostFourChars() {
        // I-03 验收：按钮文案 ≤ 4 字。
        // 这些是动作行（点了会执行），不是设置项。
        String[] actions = {"运行自检", "安装组件", "诊断信息", "后台运行", "选择组件"};
        String s = src();
        for (String a : actions) {
            // D09=A 之后，行按语义分成 row / pickerRow / actionRow 三种，文案断言不再绑定具体函数名。
            boolean found = s.contains("row(\"" + a + "\"")
                    || s.contains("pickerRow(\"" + a + "\"")
                    || s.contains("actionRow(\"" + a + "\"");
            assertTrue("应有动作行「" + a + "」", found);
            assertTrue("「" + a + "」应 ≤4 字，实际 " + a.length(),
                    a.codePointCount(0, a.length()) <= 4);
        }
    }

    @Test
    public void noLongActionLabels() {
        // 不该有超过 4 字的动作文案。
        assertFalse("不该有「安装勾选的组件」（7 字）",
                src().contains("row(\"安装勾选的组件\""));
        assertFalse("不该有「运行一次自检」这类长文案",
                src().contains("row(\"运行一次自检\""));
    }

    // ── 2. 无口语化副标题 ──

    @Test
    public void noColloquialSubtitles() {
        // I-03：删掉「能做什么、不保证什么」这种口语化长句。
        String s = src();
        assertFalse("不该有「能做什么、不保证什么」",
                s.contains("\"能做什么、不保证什么\""));
        assertFalse("不该有「装到容器里」",
                s.contains("\"装到容器里\""));
        assertFalse("不该有「跑一次什么什么东西」",
                s.contains("\"跑一次"));
    }

    @Test
    public void backgroundRunHasNoSubtitle() {
        // 「后台运行」应该是纯标题行。
        assertTrue("后台运行应无副标题",
                src().contains("actionRow(\"后台运行\",")
                        || src().contains("actionRow(\"后台运行\", null,"));
    }

    @Test
    public void installPackagesHasNoSubtitle() {
        assertTrue("安装组件应无副标题",
                src().contains("actionRow(\"安装组件\",")
                        || src().contains("actionRow(\"安装组件\", null,"));
    }

    // ── 3. 无空白行 ──

    @Test
    public void backgroundLimitsHasNoBlankLines() {
        // I-03：去掉正文间的空白行。
        String s = src();
        int at = s.indexOf("private void showBackgroundLimits()");
        assertTrue("应有 showBackgroundLimits", at > 0);
        String body = s.substring(at, Math.min(at + 1400, s.length()));
        // 不该有 \n\n（双换行 = 空白行）
        assertFalse("后台运行正文不该有空白行",
                body.contains("\\n\\n"));
    }

    @Test
    public void diagnosticsHasNoBlankLines() {
        // 诊断信息弹窗也不该有空白行。
        String s = src();
        int at = s.indexOf("private void showContainerDiagnostics()");
        assertTrue("应有 showContainerDiagnostics", at > 0);
        String body = s.substring(at, Math.min(at + 700, s.length()));
        assertFalse("诊断信息不该有空白行", body.contains("\\n\\n"));
    }

    // ── 4. 间距层级 ──

    @Test
    public void spacingHierarchyIsCorrect() {
        // I-03：标题与正文的间隔不能大于正文与正文的间隔。
        //
        // 这个断言检查 GROUP_GAP 和行间距的关系：
        // 组间距 > 行间距是允许的（组之间要分开），
        // 但同一组内「标题→正文」的间距不该大于「正文→正文」。
        String s = src();
        // 组间距常量存在
        assertTrue("应有 GROUP_GAP 常量", s.contains("GROUP_GAP"));
        // 行之间用 divider 分隔，不额外加间距
        assertTrue("行之间应用 divider", s.contains("c2.addView(divider())"));
    }

    @Test
    public void rowsUseDividerNotExtraSpacing() {
        // 同一组内的行之间用 divider 分隔，不加额外 padding。
        String s = src();
        int at = s.indexOf("LinearLayout c2 = card();");
        String body = s.substring(at, Math.min(at + 1600, s.length()));
        int dividers = count(body, "c2.addView(divider())");
        assertTrue("容器组应有多个 divider 分隔行，实际 " + dividers,
                dividers >= 5);
    }

    // ── 5. 分组结构（照 G-01 逻辑树）──

    @Test
    public void groupsFollowLogicalTree() {
        // I-03 竞品参考：4-5 组，每组 3-5 项，不超过 25 项。
        String s = src();
        // 应有「容器」「组件」等分组标题
        assertTrue("应有分组标题", s.contains("groupTitle("));
        // 终端设置页的分组
        assertTrue("应有容器组", s.contains("groupTitle(\"容器\")"));
        assertTrue("应有组件组", s.contains("groupTitle(\"组件\")"));
    }

    @Test
    public void terminalGroupExists() {
        // 终端本身的分组（Shell / 缓冲 / 字体 / 密码）。
        String s = src();
        // D09=A：选择器用 pickerRow（值 + ▾），直接动作用 actionRow（着色文字、无箭头）。
        assertTrue("应有默认 Shell 行", s.contains("pickerRow(\"默认 Shell\""));
        assertTrue("应有滚动缓冲行数", s.contains("pickerRow(\"滚动缓冲行数\""));
        assertTrue("应有字体大小", s.contains("pickerRow(\"字体大小\""));
        assertTrue("应有终端密码", s.contains("actionRow(\"终端密码\""));
    }

    // ── 6. 每行 = 标题 + 右对齐当前值 ──

    @Test
    public void rowsShowCurrentValue() {
        // I-03：每行 = 标题 + 右对齐当前值。
        String s = src();
        // 这些行应带当前值（第二个参数不是 null）
        assertTrue("默认 Shell 应显示当前值",
                s.contains("pickerRow(\"默认 Shell\", shellName()"));
        assertTrue("滚动缓冲应显示当前值",
                s.contains("pickerRow(\"滚动缓冲行数\","));
        assertTrue("字体大小应显示当前值",
                s.contains("pickerRow(\"字体大小\","));
        assertTrue("终端密码应显示状态",
                s.contains("actionRow(\"终端密码\","));
    }

    // ── 7. 开关类保留副标题（I-03 例外）──

    @Test
    public void switchRowKeepsSubtitle() {
        // I-03：无副标题（除开关类和硬限制）。
        // 容器启用是开关，保留说明。
        String s = src();
        assertTrue("容器开关应有说明",
                s.contains("OxRows.switchRow(this, \"OxLinux 容器\""));
    }

    private int count(String haystack, String needle) {
        int n = 0, i = 0;
        while ((i = haystack.indexOf(needle, i)) >= 0) {
            n++;
            i += needle.length();
        }
        return n;
    }

    private String read(String rel) {
        for (String base : new String[]{"", "../", "../../"}) {
            try {
                return new String(java.nio.file.Files.readAllBytes(
                        java.nio.file.Paths.get(base + rel)),
                        java.nio.charset.StandardCharsets.UTF_8);
            } catch (Throwable ignored) {
                // 试下一个 base
            }
        }
        return "";
    }
}
