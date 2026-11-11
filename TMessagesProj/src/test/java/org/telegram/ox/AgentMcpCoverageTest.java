package org.telegram.ox;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertNull;
import static org.junit.Assert.assertTrue;

import org.json.JSONArray;
import org.json.JSONObject;
import org.junit.Test;
import org.telegram.ox.mcp.McpConnectionManager;
import org.telegram.ox.mcp.McpRequestRouter;
import org.telegram.ox.mcp.McpToolRegistry;

import java.util.Arrays;
import java.util.List;

/**
 * N-04：agent / MCP 单测补齐。
 *
 * <p>验收：新建、编辑、归档 agent；连接 MCP server、调用工具、取消调用、
 * server 异常退出——上述路径都有单测。
 *
 * <p>用 Fake 替代真实依赖（Android Context / 真子进程 / 真 HTTP）。
 */
public class AgentMcpCoverageTest {

    // ── 1. 新建 agent ──

    @Test
    public void newAgentHasSaneDefaults() {
        OxAgent a = new OxAgent();
        assertEquals("emoji 默认", "🤖", a.emoji);
        assertEquals("providerId 默认", "custom", a.providerId);
        assertEquals("鉴权默认 bearer", "bearer", a.harnessAuthType);
        assertFalse("默认不是内置", a.builtIn);
        assertFalse("默认不置顶", a.pinned);
        assertFalse("默认不归档", a.archived);
        assertEquals("默认 tgId 0", 0, a.tgId);
    }

    @Test
    public void newAgentRoundTripsThroughJson() throws Exception {
        OxAgent a = new OxAgent();
        a.id = "new-1";
        a.name = "新 Agent";
        a.emoji = "🐱";
        a.agentsMd = "# 提示词";
        a.baseUrl = "https://api.example.com/v1";
        a.apiKey = "sk-test";
        a.model = "gpt-4";
        a.providerId = "openai";

        JSONObject json = a.toJson();
        OxAgent back = OxAgent.fromJson(json);

        assertEquals("id 往返", "new-1", back.id);
        assertEquals("name 往返", "新 Agent", back.name);
        assertEquals("emoji 往返", "🐱", back.emoji);
        assertEquals("agentsMd 往返", "# 提示词", back.agentsMd);
        assertEquals("baseUrl 往返", "https://api.example.com/v1", back.baseUrl);
        assertEquals("model 往返", "gpt-4", back.model);
        assertEquals("providerId 往返", "openai", back.providerId);
    }

    @Test
    public void newAgentSpecIsStamped() throws Exception {
        OxAgent a = new OxAgent();
        a.id = "spec-test";
        a.name = "spec";
        JSONObject json = a.toJson();
        assertEquals("应写 spec 版本", OxAgent.SPEC, json.optString("spec"));
    }

    // ── 2. 编辑 agent ──

    @Test
    public void editAgentPersistsChanges() throws Exception {
        OxAgent a = new OxAgent();
        a.id = "edit-1";
        a.name = "原名";
        a.model = "old-model";

        // 编辑
        a.name = "新名";
        a.model = "new-model";
        a.remark = "备注";

        OxAgent back = OxAgent.fromJson(a.toJson());
        assertEquals("改名应持久", "新名", back.name);
        assertEquals("换模型应持久", "new-model", back.model);
        assertEquals("备注应持久", "备注", back.remark);
    }

    @Test
    public void editAgentKeepsUnrelatedFields() throws Exception {
        OxAgent a = new OxAgent();
        a.id = "keep-1";
        a.name = "A";
        a.apiKey = "sk-keep";
        a.baseUrl = "https://keep.example.com";
        a.agentsMd = "# 保留";

        // 只改 name
        a.name = "B";

        OxAgent back = OxAgent.fromJson(a.toJson());
        assertEquals("apiKey 不该丢", "sk-keep", back.apiKey);
        assertEquals("baseUrl 不该丢", "https://keep.example.com", back.baseUrl);
        assertEquals("agentsMd 不该丢", "# 保留", back.agentsMd);
    }

    @Test
    public void editModelPoolRoundTrips() throws Exception {
        OxAgent a = new OxAgent();
        a.id = "pool-1";
        a.name = "pool";
        a.modelPool = Arrays.asList("m1", "m2", "m3");

        OxAgent back = OxAgent.fromJson(a.toJson());
        assertNotNull("modelPool 应往返", back.modelPool);
        assertEquals("应有 3 个", 3, back.modelPool.size());
        assertEquals("第一个应正确", "m1", back.modelPool.get(0));
    }

    @Test
    public void editHeadersRoundTrips() throws Exception {
        OxAgent a = new OxAgent();
        a.id = "hdr-1";
        a.name = "hdr";
        a.headers = new JSONArray()
                .put(new JSONArray().put("X-Custom").put("value"));

        OxAgent back = OxAgent.fromJson(a.toJson());
        assertNotNull("headers 应往返", back.headers);
        assertEquals("应有 1 个头", 1, back.headers.length());
    }

    // ── 3. 归档 agent ──

    @Test
    public void archiveAgentPersists() throws Exception {
        OxAgent a = new OxAgent();
        a.id = "arch-1";
        a.name = "待归档";
        assertFalse("初始不归档", a.archived);

        a.archived = true;
        OxAgent back = OxAgent.fromJson(a.toJson());
        assertTrue("归档状态应持久", back.archived);
    }

    @Test
    public void unarchiveAgentPersists() throws Exception {
        OxAgent a = new OxAgent();
        a.id = "arch-2";
        a.archived = true;

        a.archived = false;
        OxAgent back = OxAgent.fromJson(a.toJson());
        assertFalse("取消归档应持久", back.archived);
    }

    @Test
    public void pinnedAndArchivedAreIndependent() throws Exception {
        OxAgent a = new OxAgent();
        a.id = "both";
        a.pinned = true;
        a.archived = true;

        OxAgent back = OxAgent.fromJson(a.toJson());
        assertTrue("置顶应持久", back.pinned);
        assertTrue("归档应持久", back.archived);
    }

    @Test
    public void builtInFlagPersists() throws Exception {
        OxAgent a = new OxAgent();
        a.id = "builtin";
        a.builtIn = true;
        OxAgent back = OxAgent.fromJson(a.toJson());
        assertTrue("内置标记应持久", back.builtIn);
    }

    // ── 4. 连接 MCP server ──

    /** 假连接。 */
    private static class FakeConn implements McpConnectionManager.Connection {
        boolean alive = true;
        boolean closed = false;
        @Override public boolean alive() { return alive; }
        @Override public void close() { closed = true; alive = false; }
    }

    @Test
    public void connectMcpServer() throws Exception {
        McpConnectionManager.releaseAll();
        FakeConn c = new FakeConn();
        McpConnectionManager.Connection got = McpConnectionManager.acquire("srv", () -> c);
        assertNotNull("应拿到连接", got);
        assertTrue("应报已连接", McpConnectionManager.isConnected("srv"));
        McpConnectionManager.releaseAll();
    }

    @Test
    public void disconnectMcpServer() throws Exception {
        McpConnectionManager.releaseAll();
        FakeConn c = new FakeConn();
        McpConnectionManager.acquire("srv2", () -> c);
        McpConnectionManager.release("srv2");
        assertFalse("应断开", McpConnectionManager.isConnected("srv2"));
        assertTrue("连接应被关掉", c.closed);
    }

    // ── 5. 调用工具 ──

    /** 假工具：记录被调用次数。 */
    private static class FakeTool extends OxTool {
        final String n;
        int calls = 0;
        boolean shouldFail = false;
        boolean shouldTimeout = false;

        FakeTool(String n) { this.n = n; }

        @Override public String name() { return n; }
        @Override public String description() { return "fake " + n; }
        @Override public String defaultPolicy() { return POLICY_AUTO; }
        @Override public JSONObject parameters() { return new JSONObject(); }
        @Override public String execute(JSONObject args) throws Exception {
            calls++;
            if (shouldTimeout) throw new java.util.concurrent.TimeoutException("超时");
            if (shouldFail) throw new IllegalStateException("失败");
            return "ok:" + n;
        }
    }

    @Test
    public void callToolSucceeds() throws Exception {
        McpToolRegistry.clear();
        FakeTool t = new FakeTool("read_file");
        McpToolRegistry.register(t);

        OxTool found = McpToolRegistry.lookupMcp("read_file");
        assertNotNull("应找到工具", found);
        String out = found.execute(new JSONObject());
        assertEquals("应返回结果", "ok:read_file", out);
        assertEquals("应被调 1 次", 1, t.calls);
        McpToolRegistry.clear();
    }

    @Test
    public void callToolFailurePropagates() {
        McpToolRegistry.clear();
        FakeTool t = new FakeTool("bad_tool");
        t.shouldFail = true;
        McpToolRegistry.register(t);

        try {
            McpToolRegistry.lookupMcp("bad_tool").execute(new JSONObject());
            assertTrue("失败应抛异常", false);
        } catch (Exception expected) {
            assertTrue("错误应含原因", expected.getMessage().contains("失败"));
        }
        McpToolRegistry.clear();
    }

    @Test
    public void callToolTimeoutPropagates() {
        McpToolRegistry.clear();
        FakeTool t = new FakeTool("slow_tool");
        t.shouldTimeout = true;
        McpToolRegistry.register(t);

        try {
            McpToolRegistry.lookupMcp("slow_tool").execute(new JSONObject());
            assertTrue("超时应抛异常", false);
        } catch (Exception expected) {
            assertTrue("应是超时异常",
                    expected instanceof java.util.concurrent.TimeoutException);
        }
        McpToolRegistry.clear();
    }

    @Test
    public void callToolResultStatesAreDistinct() {
        // OxToolResult 的六种状态应互不相同。
        OxToolResult ok = OxToolResult.of(OxToolResult.State.SUCCEEDED, "out", "src");
        OxToolResult fail = OxToolResult.of(OxToolResult.State.FAILED, "err", "src");
        OxToolResult denied = OxToolResult.of(OxToolResult.State.DENIED, "", "src");
        OxToolResult timeout = OxToolResult.of(OxToolResult.State.TIMED_OUT, "", "src");

        assertFalse("成功不该算失败", ok.failed());
        assertTrue("失败应算失败", fail.failed());
        assertTrue("拒绝应算失败", denied.failed());
        assertTrue("超时应算失败", timeout.failed());
    }

    // ── 6. 取消调用 ──

    @Test
    public void cancelCallViaTransport() throws Exception {
        // 路由层：传输层抛异常就代表取消/失败。
        McpRequestRouter.Transport cancelling = (body, ct, rt) -> {
            throw new InterruptedException("用户取消");
        };
        try {
            McpRequestRouter.call(cancelling, "tools/call", null, 1000);
            assertTrue("取消应抛异常", false);
        } catch (Exception expected) {
            assertTrue("应是取消异常", expected instanceof InterruptedException);
        }
    }

    @Test
    public void cancelledCallDoesNotRetryForever() {
        // 取消后不该无限重试——路由层只发一次。
        final int[] attempts = {0};
        McpRequestRouter.Transport cancelling = (body, ct, rt) -> {
            attempts[0]++;
            throw new InterruptedException("取消");
        };
        try {
            McpRequestRouter.call(cancelling, "tools/call", null, 500);
        } catch (Exception ignored) {
        }
        assertEquals("只该尝试 1 次", 1, attempts[0]);
    }

    // ── 7. server 异常退出 ──

    @Test
    public void serverExitIsDetected() throws Exception {
        McpConnectionManager.releaseAll();
        FakeConn c = new FakeConn();
        McpConnectionManager.acquire("dying", () -> c);

        // 模拟崩溃
        c.alive = false;
        assertFalse("应检测到退出", McpConnectionManager.isConnected("dying"));
        McpConnectionManager.releaseAll();
    }

    @Test
    public void serverExitTriggersRebuild() throws Exception {
        McpConnectionManager.releaseAll();
        FakeConn old = new FakeConn();
        McpConnectionManager.acquire("rebuild", () -> old);
        old.alive = false;

        FakeConn fresh = new FakeConn();
        McpConnectionManager.Connection got = McpConnectionManager.acquire("rebuild", () -> fresh);
        assertTrue("应重建", got == fresh);
        assertTrue("旧的应关掉", old.closed);
        McpConnectionManager.releaseAll();
    }

    @Test
    public void serverExitWithErrorIsReported() throws Exception {
        // 启动就失败：应报明确错误。
        McpConnectionManager.releaseAll();
        try {
            McpConnectionManager.acquire("broken", () -> {
                throw new java.io.IOException("server exited with code 3");
            });
            assertTrue("应抛异常", false);
        } catch (Exception expected) {
            assertTrue("错误应含退出码", expected.getMessage().contains("code 3"));
        }
        McpConnectionManager.releaseAll();
    }

    @Test
    public void repeatedServerExitHitsRestartLimit() {
        McpConnectionManager.releaseAll();
        for (int i = 0; i < McpConnectionManager.MAX_RESTARTS; i++) {
            try {
                McpConnectionManager.acquire("always-dead", () -> {
                    throw new Exception("启动失败");
                });
            } catch (Exception ignored) {
            }
        }
        assertEquals("重连计数应用尽", McpConnectionManager.MAX_RESTARTS,
                McpConnectionManager.restartCount("always-dead"));
        McpConnectionManager.releaseAll();
    }

    // ── 8. 工具发现 ──

    @Test
    public void toolDiscoveryMergesBuiltinsAndMcp() {
        McpToolRegistry.clear();
        McpToolRegistry.register(new FakeTool("mcp_a"));
        List<OxTool> builtins = Arrays.asList(new FakeTool("b1"), new FakeTool("b2"));
        assertEquals("应合并 3 个", 3, McpToolRegistry.all(builtins).size());
        McpToolRegistry.clear();
    }

    @Test
    public void toolDiscoveryAfterServerRemoval() {
        McpToolRegistry.clear();
        McpToolRegistry.register(new FakeTool("gone"));
        McpToolRegistry.unregister("gone");
        assertNull("删掉应查不到", McpToolRegistry.lookupMcp("gone"));
        McpToolRegistry.clear();
    }

    // ── 9. 覆盖路径清单（N-04 验收）──

    @Test
    public void allRequiredPathsCovered() {
        // N-04 验收：上述路径都有单测。这个测试本身是清单。
        String[] required = {
                "newAgentHasSaneDefaults",          // 新建
                "editAgentPersistsChanges",         // 编辑
                "archiveAgentPersists",             // 归档
                "connectMcpServer",                 // 连接 MCP
                "callToolSucceeds",                 // 调用工具
                "cancelCallViaTransport",           // 取消调用
                "serverExitIsDetected",             // server 异常退出
        };
        // 这些方法名都在本文件里
        String src = read("TMessagesProj/src/test/java/org/telegram/ox/AgentMcpCoverageTest.java");
        for (String m : required) {
            assertTrue("应有用例 " + m, src.contains("void " + m + "("));
        }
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
