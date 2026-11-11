package org.telegram.ox.ui.terminal;

import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

/**
 * 终端环境变量注入。
 *
 * <p><b>为什么需要这个测试</b>：2026-11-11 真机跑 {@code ls /etc} 发现输出全白。
 * 根因：Android toybox 的 {@code ls --color} 默认 {@code =always}，但需要
 * {@code LS_COLORS} 环境变量才知道用什么颜色。实测
 * {@code echo "[$LS_COLORS]"} → {@code []}（空），终端代码里也从没设过。
 */
public class TerminalEnvTest {

    private String read(String rel) {
        for (String base : new String[]{"", "../", "../../", "../../../", "../../../../"}) {
            try {
                return new String(java.nio.file.Files.readAllBytes(
                        java.nio.file.Paths.get(base + rel)),
                        java.nio.charset.StandardCharsets.UTF_8);
            } catch (Throwable ignored) {
                // 试下一个
            }
        }
        return "";
    }

    @Test
    public void shellInjectsLsColors() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/ui/terminal/TerminalShell.java");
        if (src.isEmpty()) return;
        assertTrue("应注入 LS_COLORS",
                src.contains("env.put(\"LS_COLORS\", DEFAULT_LS_COLORS)"));
        assertTrue("应注入 TERM",
                src.contains("env.put(\"TERM\", \"xterm-256color\")"));
        assertTrue("应注入 CLICOLOR",
                src.contains("env.put(\"CLICOLOR\", \"1\")"));
        assertTrue("应注入 COLORTERM",
                src.contains("env.put(\"COLORTERM\", \"truecolor\")"));
    }

    @Test
    public void lsColorsHasCoreEntries() {
        String c = TerminalShell.DEFAULT_LS_COLORS;
        assertNotNull("不该为 null", c);
        assertTrue("应有目录 di", c.contains("di=01;34"));
        assertTrue("应有符号链接 ln", c.contains("ln=01;36"));
        assertTrue("应有可执行 ex", c.contains("ex=01;32"));
        assertTrue("应有 socket so", c.contains("so=01;35"));
        assertTrue("应有管道 pi", c.contains("pi=40;33"));
        assertTrue("应有块设备 bd", c.contains("bd=40;33;01"));
        assertTrue("应有字符设备 cd", c.contains("cd=40;33;01"));
        assertTrue("应有重置 rs", c.contains("rs=0"));
    }

    @Test
    public void lsColorsHasFileExtensions() {
        String c = TerminalShell.DEFAULT_LS_COLORS;
        assertTrue("应有 .tar", c.contains("*.tar="));
        assertTrue("应有 .gz", c.contains("*.gz="));
        assertTrue("应有 .zip", c.contains("*.zip="));
        assertTrue("应有 .jpg", c.contains("*.jpg="));
        assertTrue("应有 .png", c.contains("*.png="));
        assertTrue("应有 .java", c.contains("*.java="));
        assertTrue("应有 .kt", c.contains("*.kt="));
        assertTrue("应有 .py", c.contains("*.py="));
        assertTrue("应有 .sh", c.contains("*.sh="));
        assertTrue("应有 .json", c.contains("*.json="));
    }

    @Test
    public void lsColorsIsWellFormed() {
        String c = TerminalShell.DEFAULT_LS_COLORS;
        // 不该有空格（LS_COLORS 用 : 分隔）
        assertFalse("不该含空格", c.contains(" "));
        // 不该有连续冒号（空条目）
        assertFalse("不该有连续冒号", c.contains("::"));
        // 不该以冒号结尾
        assertFalse("不该以冒号结尾", c.endsWith(":"));
        // 每段都该有 =
        for (String part : c.split(":")) {
            assertTrue("每段应有 =：" + part, part.contains("="));
        }
    }

    @Test
    public void ansiParserHandlesInjectedColors() {
        // 端到端：LS_COLORS 里的 di=01;34 解析后应是蓝色 + 粗体
        String line = "\u001B[01;34mDocuments\u001B[0m";
        java.util.List<OxAnsiParser.Segment> segs = OxAnsiParser.parse(line);
        assertTrue("应有段", segs.size() >= 1);
        assertTrue("应粗体", segs.get(0).bold);
        assertTrue("应有颜色", segs.get(0).fg != OxAnsiParser.NO_COLOR);
    }
}
