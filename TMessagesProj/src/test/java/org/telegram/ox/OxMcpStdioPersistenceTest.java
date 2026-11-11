package org.telegram.ox;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertNull;
import static org.junit.Assert.assertTrue;

import org.json.JSONObject;
import org.junit.Test;

/**
 * X-09：MCP stdio 持久化与崩溃恢复。
 *
 * <p>验收：MCP stdio 持久化有单测；崩溃恢复路径被覆盖。
 *
 * <p>覆盖两条路径：
 * <ol>
 *   <li>配置持久化：{@code McpServer.toJson} → {@code fromJson} 往返，
 *       字段不丢、stdio 的 command 保留</li>
 *   <li>崩溃恢复：会话死了之后 {@code alive()} 返回 false，
 *       调用方据此重建；重建后能用</li>
 * </ol>
 *
 * <p>用 {@link FakeProcess} 模拟 stdio 交互——真子进程要先有 proot 和
 * rootfs，容器没装跑不了，但协议层跟 proot 无关。
 */
public class OxMcpStdioPersistenceTest {

    // ── 1. 配置持久化：toJson / fromJson 往返 ──

    @Test
    public void stdioServerRoundTripsThroughJson() throws Exception {
        OxMcpManager.McpServer s = new OxMcpManager.McpServer();
        s.id = "srv-1";
        s.name = "本地工具";
        s.transport = "stdio";
        s.command = "npx -y some-mcp-server";
        s.enabled = true;

        JSONObject json = s.toJson();
        assertEquals("id 应写进 JSON", "srv-1", json.optString("id"));
        assertEquals("name 应写进 JSON", "本地工具", json.optString("name"));
        assertEquals("transport 应是 stdio", "stdio", json.optString("transport"));
        assertEquals("command 应写进 JSON", "npx -y some-mcp-server",
                json.optString("command"));

        OxMcpManager.McpServer back = OxMcpManager.McpServer.fromJson(json);
        assertEquals("id 应往返", "srv-1", back.id);
        assertEquals("name 应往返", "本地工具", back.name);
        assertEquals("transport 应往返", "stdio", back.transport);
        assertEquals("command 应往返（stdio 的核心字段）",
                "npx -y some-mcp-server", back.command);
        assertTrue("enabled 应往返", back.enabled);
    }

    @Test
    public void httpServerRoundTripsThroughJson() throws Exception {
        OxMcpManager.McpServer s = new OxMcpManager.McpServer();
        s.id = "srv-2";
        s.name = "远端";
        s.transport = "http";
        s.url = "https://example.com/mcp";
        s.enabled = false;

        JSONObject json = s.toJson();
        OxMcpManager.McpServer back = OxMcpManager.McpServer.fromJson(json);
        assertEquals("url 应往返", "https://example.com/mcp", back.url);
        assertEquals("transport 应往返", "http", back.transport);
        assertFalse("enabled=false 应往返", back.enabled);
    }

    @Test
    public void stdioCommandIsNotLostWhenUrlIsEmpty() throws Exception {
        // stdio 服务器没有 url，只有 command——持久化不能把 command 丢了。
        OxMcpManager.McpServer s = new OxMcpManager.McpServer();
        s.id = "srv-3";
        s.name = "stdio-only";
        s.transport = "stdio";
        s.command = "python -m mcp_server";
        s.url = "";

        JSONObject json = s.toJson();
        OxMcpManager.McpServer back = OxMcpManager.McpServer.fromJson(json);
        assertEquals("command 不该丢", "python -m mcp_server", back.command);
        assertEquals("url 应是空", "", back.url);
        assertEquals("transport 仍是 stdio", "stdio", back.transport);
    }

    @Test
    public void unknownTransportDefaultsToHttp() throws Exception {
        // 旧版本存的 JSON 没有 transport 字段——按 http 处理。
        JSONObject json = new JSONObject();
        json.put("id", "old");
        json.put("name", "旧服务器");
        json.put("url", "https://old.example.com/mcp");
        OxMcpManager.McpServer back = OxMcpManager.McpServer.fromJson(json);
        assertEquals("缺 transport 应默认 http", "http", back.transport);
    }

    @Test
    public void disabledServerStaysDisabled() throws Exception {
        OxMcpManager.McpServer s = new OxMcpManager.McpServer();
        s.id = "srv-4";
        s.name = "停用的";
        s.transport = "stdio";
        s.command = "echo hi";
        s.enabled = false;

        OxMcpManager.McpServer back = OxMcpManager.McpServer.fromJson(s.toJson());
        assertFalse("停用状态应往返", back.enabled);
    }

    // ── 2. 崩溃恢复：会话死了要能判断出来 ──

    @Test
    public void liveSessionReportsAlive() throws Exception {
        FakeProcess proc = new FakeProcess();
        try (OxStdioSession session = OxStdioSession.attach(proc)) {
            assertTrue("活着的进程应报 alive", session.alive());
        } finally {
            proc.crash(0);
        }
    }

    @Test
    public void crashedProcessReportsNotAlive() throws Exception {
        // X-09：进程崩溃 → alive() 返回 false → 调用方据此重建。
        FakeProcess proc = new FakeProcess();
        OxStdioSession session = OxStdioSession.attach(proc);
        assertTrue("初始应活着", session.alive());

        proc.crash(1);
        // 给 reader 线程一点时间读到 EOF
        Thread.sleep(100);
        assertFalse("崩溃后应报 not alive", session.alive());
        session.close();
    }

    @Test
    public void deadProcessAtStartIsDetected() throws Exception {
        // 启动即崩：exitCode 非 0，alive() 立刻 false。
        FakeProcess proc = new FakeProcess(127);
        OxStdioSession session = OxStdioSession.attach(proc);
        Thread.sleep(100);
        assertFalse("启动即崩应报 not alive", session.alive());
        session.close();
    }

    @Test
    public void callOnCrashedSessionFailsClearly() throws Exception {
        // 崩溃后调用应报明确错误，不是静默成功。
        FakeProcess proc = new FakeProcess();
        OxStdioSession session = OxStdioSession.attach(proc);
        proc.crash(1);
        Thread.sleep(100);
        try {
            session.call("tools/list", new JSONObject(), 500);
            // 如果没抛异常，那是 bug
            assertTrue("崩溃后调用应抛异常", false);
        } catch (Exception expected) {
            assertNotNull("应有错误信息", expected.getMessage());
        } finally {
            session.close();
        }
    }

    @Test
    public void closedSessionRefusesCalls() throws Exception {
        FakeProcess proc = new FakeProcess();
        OxStdioSession session = OxStdioSession.attach(proc);
        session.close();
        try {
            session.call("tools/list", new JSONObject(), 500);
            assertTrue("关闭后调用应抛异常", false);
        } catch (Exception expected) {
            assertTrue("错误应提到 closed",
                    expected.getMessage() != null
                            && expected.getMessage().toLowerCase().contains("closed"));
        }
    }

    // ── 3. 握手 + 持久化 + 重启恢复（X-09 完整路径）──

    @Test
    public void handshakeThenPersistThenRestore() throws Exception {
        // 模拟：进程启动 → 握手 → 持久化 → 重启后恢复。
        FakeProcess proc = new FakeProcess();
        OxStdioSession session = OxStdioSession.attach(proc);

        // 子进程回应握手
        proc.emit("{\"jsonrpc\":\"2.0\",\"id\":1,\"result\":"
                + "{\"protocolVersion\":\"2025-03-26\","
                + "\"serverInfo\":{\"name\":\"fake\",\"version\":\"1.0\"}}}");

        JSONObject init = session.call("initialize", new JSONObject(), 2000);
        assertNotNull("应拿到握手结果", init);
        JSONObject serverInfo = init.optJSONObject("serverInfo");
        assertNotNull("应有 serverInfo", serverInfo);
        assertEquals("服务器名应正确", "fake", serverInfo.optString("name"));

        // 持久化：把服务器配置写成 JSON 再读回
        OxMcpManager.McpServer s = new OxMcpManager.McpServer();
        s.id = "fake";
        s.name = "fake";
        s.transport = "stdio";
        s.command = "fake-server";
        s.enabled = true;
        JSONObject persisted = s.toJson();

        // 重启后恢复
        OxMcpManager.McpServer restored = OxMcpManager.McpServer.fromJson(persisted);
        assertEquals("重启后 id 应恢复", "fake", restored.id);
        assertEquals("重启后 command 应恢复", "fake-server", restored.command);
        assertEquals("重启后 transport 应恢复", "stdio", restored.transport);

        session.close();
        proc.crash(0);
    }

    @Test
    public void crashThenRestartRecoversState() throws Exception {
        // 模拟：进程崩溃 → 自动重启 → 状态恢复。
        FakeProcess first = new FakeProcess();
        OxStdioSession s1 = OxStdioSession.attach(first);
        assertTrue("第一个会话应活着", s1.alive());

        // 崩溃
        first.crash(1);
        Thread.sleep(100);
        assertFalse("崩溃后应报 not alive", s1.alive());
        s1.close();

        // 自动重启：新建一个会话（调用方看到 !alive() 就会重建）
        FakeProcess second = new FakeProcess();
        OxStdioSession s2 = OxStdioSession.attach(second);
        assertTrue("重启后应活着", s2.alive());

        // 状态恢复：配置还在，能重新握手
        second.emit("{\"jsonrpc\":\"2.0\",\"id\":1,\"result\":"
                + "{\"protocolVersion\":\"2025-03-26\","
                + "\"serverInfo\":{\"name\":\"restarted\",\"version\":\"1.0\"}}}");
        JSONObject init = s2.call("initialize", new JSONObject(), 2000);
        assertNotNull("重启后应能握手", init);
        assertEquals("重启后应是新进程", "restarted",
                init.optJSONObject("serverInfo").optString("name"));

        s2.close();
        second.crash(0);
    }

    @Test
    public void sessionReuseChecksAliveBeforeReuse() {
        // X-09：OxMcpManager 复用会话前要检查 alive()——
        // 死了就 remove + 重建。这条是源码级断言，防止有人删掉 alive() 检查。
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/OxMcpManager.java");
        assertTrue("复用前应检查 alive()", src.contains("session.alive()"));
        assertTrue("死了应 remove", src.contains("stdioSessions.remove(s.id)"));
        assertTrue("应重建并 put", src.contains("stdioSessions.put(s.id, session)"));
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
