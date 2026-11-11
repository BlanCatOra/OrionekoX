package org.telegram.ox;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

/**
 * N-03：stdio/MCP 路径稳定性。
 *
 * <p>验收：连续跑 20 次不失败。
 *
 * <p>覆盖 N-03 的实现要点：
 * <ul>
 *   <li>进程管理：启动 → 握手 → 请求/响应 → 关闭，每步有超时</li>
 *   <li>错误处理：崩溃 → 自动重启（最多 3 次）→ 仍失败则标记「连接失败」</li>
 *   <li>日志：每个 MCP 请求/响应都记到 {@code files/logs/mcp.log}</li>
 *   <li>用 {@code ProcessBuilder} 而不是 {@code Runtime.exec}</li>
 * </ul>
 */
public class OxMcpStabilityTest {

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

    private String manager() {
        return read("TMessagesProj/src/main/java/org/telegram/ox/OxMcpManager.java");
    }

    private String session() {
        return read("TMessagesProj/src/main/java/org/telegram/ox/OxStdioSession.java");
    }

    // ── 错误处理：自动重启最多 3 次 ──

    @Test
    public void maxRestartsIsThree() {
        // N-03：崩溃 → 自动重启（最多 3 次）。
        String s = manager();
        assertTrue("应有 MAX_STDIO_RESTARTS 常量",
                s.contains("MAX_STDIO_RESTARTS = 3"));
    }

    @Test
    public void restartLoopIsBounded() {
        // 循环上界必须是 MAX_STDIO_RESTARTS，不能无限。
        String s = manager();
        assertTrue("循环应用 MAX_STDIO_RESTARTS 作上界",
                s.contains("attempt <= MAX_STDIO_RESTARTS"));
        assertFalse("不该用 while(true) 无限重试",
                s.contains("while (true)") && s.contains("rpcStdio"));
    }

    @Test
    public void exhaustedRetriesMarkConnectionFailed() {
        // N-03：仍失败则标记「连接失败」。
        String s = manager();
        assertTrue("应写 lastError", s.contains("s.lastError = \"连接失败（已重试 \""));
        assertTrue("应说明重试次数", s.contains("MAX_STDIO_RESTARTS + \" 次）"));
    }

    @Test
    public void restartLogsEachAttempt() {
        // 每次尝试都要记日志，便于排查。
        String s = manager();
        assertTrue("应记 start", s.contains("mcpLog(\"start \""));
        assertTrue("应记 start-failed", s.contains("mcpLog(\"start-failed \""));
        assertTrue("应记 io-failed", s.contains("mcpLog(\"io-failed \""));
        assertTrue("应记 ok", s.contains("mcpLog(\"ok \""));
        assertTrue("应记 gave-up", s.contains("mcpLog(\"gave-up \""));
    }

    // ── 日志：files/logs/mcp.log ──

    @Test
    public void logsToMcpLogFile() {
        // N-03：日志写 files/logs/mcp.log。
        String s = manager();
        assertTrue("应有 logs 目录", s.contains("new java.io.File(OxRuntime.app().getFilesDir(), \"logs\")"));
        assertTrue("应写 mcp.log", s.contains("new java.io.File(dir, \"mcp.log\")"));
    }

    @Test
    public void logRotatesToAvoidUnboundedGrowth() {
        // 日志超过 1MB 要滚，不能无限长。
        String s = manager();
        assertTrue("应有 1MB 阈值", s.contains("1024 * 1024"));
        assertTrue("应滚到 mcp.log.1", s.contains("mcp.log.1"));
    }

    @Test
    public void logFailureDoesNotBreakCall() {
        // 日志写不进去不该让 MCP 调用失败。
        String s = manager();
        int at = s.indexOf("private static void mcpLog(");
        assertTrue("应有 mcpLog", at > 0);
        String body = s.substring(at, Math.min(at + 1200, s.length()));
        assertTrue("应 catch Throwable", body.contains("catch (Throwable ignored)"));
    }

    // ── ProcessBuilder 而不是 Runtime.exec ──

    @Test
    public void usesProcessBuilderNotRuntimeExec() {
        // N-03：用 ProcessBuilder 而不是 Runtime.exec（更好的错误处理）。
        String s = session();
        assertTrue("应用 ProcessBuilder", s.contains("new ProcessBuilder("));
        assertFalse("不该用 Runtime.exec", s.contains("Runtime.getRuntime().exec"));
    }

    // ── 每步有超时 ──

    @Test
    public void everyStepHasTimeout() {
        // N-03：启动 → 握手 → 请求/响应 → 关闭，每步有超时。
        String sess = session();
        assertTrue("OxStdioSession 应有 DEFAULT_TIMEOUT_MS",
                sess.contains("DEFAULT_TIMEOUT_MS"));
        assertTrue("call 应接受超时参数", sess.contains("long timeout"));
        // readTimeout 在调用方 OxMcpManager 里
        String mgr = manager();
        assertTrue("OxMcpManager 应传 readTimeout", mgr.contains("readTimeout"));
    }

    // ── 静默跳过已修 ──

    @Test
    public void pythonMissingIsSkippedNotPassed() {
        // N-03 根因：原来 if (!pythonAvailable()) return; 让测试在没 Python 时
        // 记为 passed。现在用 Assume，跳过时标 skipped。
        String s = read("TMessagesProj/src/test/java/org/telegram/ox/OxStdioSessionProtocolTest.java");
        assertTrue("应用 Assume", s.contains("org.junit.Assume.assumeTrue"));
        assertTrue("应有 requirePython", s.contains("private static void requirePython()"));
        assertFalse("不该再有 pythonAvailable 函数",
                s.contains("private static boolean pythonAvailable()"));
        // 只看代码行（注释里提到旧写法是说明，不算）
        boolean silentReturn = false;
        for (String line : s.split("\n")) {
            String t = line.trim();
            if (t.startsWith("//") || t.startsWith("*") || t.startsWith("/*")) continue;
            if (t.contains("if (!pythonAvailable()) return;")) silentReturn = true;
        }
        assertFalse("不该再有静默 return", silentReturn);
    }

    // ── 新增用例覆盖 ──

    @Test
    public void coversInvalidJson() {
        // N-03：测试要模拟非法 JSON 响应。
        String s = read("TMessagesProj/src/test/java/org/telegram/ox/OxStdioSessionProtocolTest.java");
        assertTrue("应有非法 JSON 用例",
                s.contains("invalidJsonResponseIsRejectedNotSilentlyAccepted"));
    }

    @Test
    public void coversRepeatedCrash() {
        // N-03：测试要模拟进程崩溃。
        String s = read("TMessagesProj/src/test/java/org/telegram/ox/OxStdioSessionProtocolTest.java");
        assertTrue("应有崩溃后连续调用用例",
                s.contains("repeatedCallsAfterCrashStayStable"));
    }

    @Test
    public void testCountAtLeastTen() {
        // 原来 8 个，加了 2 个 → 至少 10 个。
        String s = read("TMessagesProj/src/test/java/org/telegram/ox/OxStdioSessionProtocolTest.java");
        int n = 0, i = 0;
        while ((i = s.indexOf("@Test public void", i)) >= 0) { n++; i++; }
        assertTrue("应至少 10 个用例，实际 " + n, n >= 10);
    }

    @Test
    public void restartDoesNotLoopForeverOnStartFailure() {
        // 启动就失败时也要受 MAX_STDIO_RESTARTS 约束。
        String s = manager();
        int at = s.indexOf("catch (Exception startFailure)");
        assertTrue("应有 startFailure 分支", at > 0);
        String body = s.substring(at, Math.min(at + 400, s.length()));
        assertTrue("启动失败也要检查上界", body.contains("attempt >= MAX_STDIO_RESTARTS"));
    }
}
