package org.telegram.ox;

import org.json.JSONObject;
import org.junit.Test;

import java.io.IOException;

import static org.junit.Assert.*;

/**
 * NX05：容器内 stdio MCP。
 *
 * <p>真正的进程启动需要容器与 proot，JVM 里跑不了。这里固定住能在纯
 * JVM 验证的部分：参数构造的边界、传输字段默认值、会话关闭后的行为。
 */
public class OxStdioSessionTest {

    @Test public void emptyCommandIsRejectedBeforeTouchingContainer() {
        try {
            OxContainerManager.stdioArguments("");
            fail("空命令必须拒绝");
        } catch (IOException expected) {
            assertTrue(expected.getMessage().contains("命令为空"));
        }
    }

    @Test public void nullCommandIsRejected() {
        try {
            OxContainerManager.stdioArguments(null);
            fail("null 命令必须拒绝");
        } catch (IOException expected) {
            assertTrue(expected.getMessage().contains("命令为空"));
        }
    }

    @Test public void defaultTransportIsHttp() {
        OxMcpManager.McpServer server = new OxMcpManager.McpServer("x", "https://example.com/mcp");
        assertEquals("http", server.transport);
        assertEquals("", server.command);
    }

    @Test public void stdioServerKeepsItsCommand() {
        OxMcpManager.McpServer server = new OxMcpManager.McpServer("x", "");
        server.transport = "stdio";
        server.command = "npx -y some-mcp-server";
        assertEquals("stdio", server.transport);
        assertEquals("npx -y some-mcp-server", server.command);
    }

    @Test public void stdioWithoutCommandFailsClearly() {
        OxMcpManager.McpServer server = new OxMcpManager.McpServer("x", "");
        server.transport = "stdio";
        server.command = "";
        // 通过公开入口触发：callToolResult 会把异常收成 FAILED。
        OxToolResult result = OxMcpManager.callToolResult(server, "any", new JSONObject());
        assertEquals(OxToolResult.State.FAILED, result.state);
        assertTrue(result.output.contains("没有配置命令"));
    }

    @Test public void closingSessionsIsIdempotent() {
        OxMcpManager.closeStdioSessions();
        OxMcpManager.closeStdioSessions();
    }

    @Test public void sessionConstantsAreBounded() {
        assertTrue(OxStdioSession.DEFAULT_TIMEOUT_MS > 0);
        assertTrue("超时不能无限", OxStdioSession.DEFAULT_TIMEOUT_MS <= 300_000);
    }
}
