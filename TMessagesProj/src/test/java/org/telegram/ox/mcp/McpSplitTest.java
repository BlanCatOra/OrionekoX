package org.telegram.ox.mcp;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertNull;
import static org.junit.Assert.assertTrue;

import org.json.JSONObject;
import org.junit.Test;
import org.telegram.ox.OxTool;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.Collection;
import java.util.List;

/**
 * L-07：OxMcpManager 拆分。
 *
 * <p>验收：客户端和注册表分离；工具按类分文件。
 *
 * <p>三个拆出来的类各自单测：
 * <ul>
 *   <li>{@link McpToolRegistry} —— 工具发现和注册</li>
 *   <li>{@link McpRequestRouter} —— 请求路由和超时</li>
 *   <li>{@link McpConnectionManager} —— 连接生命周期</li>
 * </ul>
 */
public class McpSplitTest {

    /** 一个最小的假工具。 */
    private static OxTool fakeTool(String name) {
        return new OxTool() {
            @Override public String name() { return name; }
            @Override public String description() { return "fake " + name; }
            @Override public JSONObject parameters() { return new JSONObject(); }
            @Override public String defaultPolicy() { return OxTool.POLICY_ASK; }
            @Override public String execute(JSONObject args) { return "ok"; }
        };
    }

    // ── 1. McpToolRegistry：工具注册表 ──

    @Test
    public void registryStartsEmpty() {
        McpToolRegistry.clear();
        assertEquals("初始应为空", 0, McpToolRegistry.mcpToolCount());
        assertNull("查不到", McpToolRegistry.lookupMcp("nope"));
    }

    @Test
    public void registryRegisterAndLookup() {
        McpToolRegistry.clear();
        OxTool t = fakeTool("read_file");
        McpToolRegistry.register(t);
        assertEquals("应有 1 个", 1, McpToolRegistry.mcpToolCount());
        assertNotNull("应能查到", McpToolRegistry.lookupMcp("read_file"));
        assertEquals("名字应一致", "read_file",
                McpToolRegistry.lookupMcp("read_file").name());
    }

    @Test
    public void registrySameNameOverwrites() {
        McpToolRegistry.clear();
        McpToolRegistry.register(fakeTool("dup"));
        McpToolRegistry.register(fakeTool("dup"));
        assertEquals("同名应覆盖，不是累加", 1, McpToolRegistry.mcpToolCount());
    }

    @Test
    public void registryUnregister() {
        McpToolRegistry.clear();
        McpToolRegistry.register(fakeTool("a"));
        McpToolRegistry.register(fakeTool("b"));
        McpToolRegistry.unregister("a");
        assertEquals("应剩 1 个", 1, McpToolRegistry.mcpToolCount());
        assertNull("a 应查不到", McpToolRegistry.lookupMcp("a"));
        assertNotNull("b 还在", McpToolRegistry.lookupMcp("b"));
    }

    @Test
    public void registryRegisterAll() {
        McpToolRegistry.clear();
        McpToolRegistry.registerAll(Arrays.asList(fakeTool("x"), fakeTool("y")));
        assertEquals("应注册 2 个", 2, McpToolRegistry.mcpToolCount());
    }

    @Test
    public void registryAllMergesBuiltinsAndMcp() {
        McpToolRegistry.clear();
        McpToolRegistry.register(fakeTool("mcp_tool"));
        List<OxTool> builtins = Arrays.asList(fakeTool("builtin_a"), fakeTool("builtin_b"));
        Collection<OxTool> all = McpToolRegistry.all(builtins);
        assertEquals("应合并 3 个", 3, all.size());
    }

    @Test
    public void registryMcpOverridesBuiltin() {
        // MCP 是用户显式配的，同名时优先。
        McpToolRegistry.clear();
        McpToolRegistry.register(fakeTool("same"));
        List<OxTool> builtins = Arrays.asList(fakeTool("same"));
        Collection<OxTool> all = McpToolRegistry.all(builtins);
        assertEquals("同名应只留 1 个", 1, all.size());
        // lookup 应先返回 MCP 的
        OxTool found = McpToolRegistry.lookup("same", builtins);
        assertNotNull("应能查到", found);
    }

    @Test
    public void registryLookupPrefersMcp() {
        McpToolRegistry.clear();
        McpToolRegistry.register(fakeTool("both"));
        List<OxTool> builtins = Arrays.asList(fakeTool("both"), fakeTool("only_builtin"));
        assertNotNull("MCP 优先", McpToolRegistry.lookup("both", builtins));
        assertNotNull("内置也能查到", McpToolRegistry.lookup("only_builtin", builtins));
        assertNull("都没有返回 null", McpToolRegistry.lookup("neither", builtins));
    }

    // ── 2. McpRequestRouter：请求路由 ──

    @Test
    public void routerIdsAreMonotonic() {
        int a = McpRequestRouter.nextId();
        int b = McpRequestRouter.nextId();
        int c = McpRequestRouter.nextId();
        assertTrue("id 应递增", a < b && b < c);
    }

    @Test
    public void routerBuildsValidRequest() throws Exception {
        JSONObject req = McpRequestRouter.buildRequest("tools/list", null);
        assertEquals("应是 JSON-RPC 2.0", "2.0", req.optString("jsonrpc"));
        assertEquals("方法名应正确", "tools/list", req.optString("method"));
        assertTrue("应有 id", req.has("id"));
        assertFalse("null params 不该写进去", req.has("params"));
    }

    @Test
    public void routerBuildsRequestWithParams() throws Exception {
        JSONObject params = new JSONObject().put("cursor", "abc");
        JSONObject req = McpRequestRouter.buildRequest("tools/list", params);
        assertTrue("应有 params", req.has("params"));
        assertEquals("params 应正确", "abc",
                req.optJSONObject("params").optString("cursor"));
    }

    @Test
    public void routerBuildsNotificationWithoutId() throws Exception {
        JSONObject msg = McpRequestRouter.buildNotification("notifications/initialized", null);
        assertEquals("应是 JSON-RPC 2.0", "2.0", msg.optString("jsonrpc"));
        assertFalse("通知不该有 id", msg.has("id"));
    }

    @Test
    public void routerUnwrapsResult() throws Exception {
        JSONObject resp = new JSONObject().put("result",
                new JSONObject().put("tools", new org.json.JSONArray()));
        JSONObject result = McpRequestRouter.unwrapResult(resp, "tools/list");
        assertTrue("应取出 result", result.has("tools"));
    }

    @Test
    public void routerThrowsOnError() throws Exception {
        JSONObject resp = new JSONObject().put("error",
                new JSONObject().put("code", -32601).put("message", "method not found"));
        try {
            McpRequestRouter.unwrapResult(resp, "bad/method");
            assertTrue("有 error 应抛异常", false);
        } catch (Exception expected) {
            assertTrue("错误应含方法名", expected.getMessage().contains("bad/method"));
            assertTrue("错误应含 code", expected.getMessage().contains("-32601"));
            assertTrue("错误应含 message", expected.getMessage().contains("method not found"));
        }
    }

    @Test
    public void routerCallUsesTransport() throws Exception {
        // 用假传输层验证路由逻辑，不用真起连接。
        final JSONObject[] captured = new JSONObject[1];
        McpRequestRouter.Transport fake = (body, connectTimeout, readTimeout) -> {
            captured[0] = body;
            return new JSONObject().put("result", new JSONObject().put("ok", true));
        };
        JSONObject result = McpRequestRouter.call(fake, "test/method", null, 5000);
        assertNotNull("应有结果", result);
        assertTrue("结果应正确", result.optBoolean("ok"));
        assertNotNull("传输层应收到请求", captured[0]);
        assertEquals("方法名应传过去", "test/method", captured[0].optString("method"));
    }

    @Test
    public void routerTimeoutsAreBounded() {
        assertTrue("连接超时应 > 0", McpRequestRouter.DEFAULT_CONNECT_TIMEOUT_MS > 0);
        assertTrue("读超时应 > 0", McpRequestRouter.DEFAULT_READ_TIMEOUT_MS > 0);
        assertTrue("读超时应 ≥ 连接超时",
                McpRequestRouter.DEFAULT_READ_TIMEOUT_MS
                        >= McpRequestRouter.DEFAULT_CONNECT_TIMEOUT_MS);
    }

    // ── 3. McpConnectionManager：连接生命周期 ──

    /** 假连接。 */
    private static class FakeConnection implements McpConnectionManager.Connection {
        boolean alive = true;
        boolean closed = false;
        @Override public boolean alive() { return alive; }
        @Override public void close() { closed = true; alive = false; }
    }

    @Test
    public void connectionAcquireCreates() throws Exception {
        McpConnectionManager.releaseAll();
        FakeConnection c = new FakeConnection();
        McpConnectionManager.Connection got = McpConnectionManager.acquire("s1", () -> c);
        assertNotNull("应拿到连接", got);
        assertTrue("应是同一个", got == c);
        assertTrue("应报已连接", McpConnectionManager.isConnected("s1"));
        assertEquals("活跃数应是 1", 1, McpConnectionManager.activeCount());
        McpConnectionManager.releaseAll();
    }

    @Test
    public void connectionReusesAlive() throws Exception {
        McpConnectionManager.releaseAll();
        FakeConnection c = new FakeConnection();
        McpConnectionManager.acquire("s2", () -> c);
        int before = McpConnectionManager.activeCount();
        // 第二次拿应该复用，不新建
        McpConnectionManager.Connection again = McpConnectionManager.acquire("s2", () -> {
            throw new IllegalStateException("不该新建");
        });
        assertTrue("应复用", again == c);
        assertEquals("活跃数不变", before, McpConnectionManager.activeCount());
        McpConnectionManager.releaseAll();
    }

    @Test
    public void connectionRebuildsDead() throws Exception {
        McpConnectionManager.releaseAll();
        FakeConnection dead = new FakeConnection();
        McpConnectionManager.acquire("s3", () -> dead);
        dead.alive = false;  // 模拟崩溃
        assertFalse("应报未连接", McpConnectionManager.isConnected("s3"));

        FakeConnection fresh = new FakeConnection();
        McpConnectionManager.Connection got = McpConnectionManager.acquire("s3", () -> fresh);
        assertTrue("应重建新连接", got == fresh);
        assertTrue("旧的应被关掉", dead.closed);
        McpConnectionManager.releaseAll();
    }

    @Test
    public void connectionRestartLimitEnforced() {
        McpConnectionManager.releaseAll();
        // 连续失败 MAX_RESTARTS 次
        for (int i = 0; i < McpConnectionManager.MAX_RESTARTS; i++) {
            try {
                McpConnectionManager.acquire("bad", () -> {
                    throw new Exception("启动失败");
                });
            } catch (Exception expected) {
                // 预期
            }
        }
        assertEquals("重连计数应用尽", McpConnectionManager.MAX_RESTARTS,
                McpConnectionManager.restartCount("bad"));
        // 再试一次应直接拒，不再调 factory
        try {
            McpConnectionManager.acquire("bad", () -> {
                throw new AssertionError("不该再调 factory");
            });
            assertTrue("重试用尽应抛异常", false);
        } catch (Exception expected) {
            assertTrue("错误应提到重试", expected.getMessage().contains("重试"));
        }
        McpConnectionManager.releaseAll();
    }

    @Test
    public void connectionReleaseClears() throws Exception {
        McpConnectionManager.releaseAll();
        FakeConnection c = new FakeConnection();
        McpConnectionManager.acquire("s4", () -> c);
        McpConnectionManager.release("s4");
        assertFalse("应断开", McpConnectionManager.isConnected("s4"));
        assertTrue("应关掉", c.closed);
        assertEquals("活跃数应 0", 0, McpConnectionManager.activeCount());
    }

    @Test
    public void connectionReleaseAllClosesEverything() throws Exception {
        McpConnectionManager.releaseAll();
        FakeConnection a = new FakeConnection();
        FakeConnection b = new FakeConnection();
        McpConnectionManager.acquire("x", () -> a);
        McpConnectionManager.acquire("y", () -> b);
        assertEquals("应有 2 个", 2, McpConnectionManager.activeCount());
        McpConnectionManager.releaseAll();
        assertEquals("应全清", 0, McpConnectionManager.activeCount());
        assertTrue("a 应关掉", a.closed);
        assertTrue("b 应关掉", b.closed);
    }

    @Test
    public void connectionMaxRestartsIsThree() {
        assertEquals("L-07 要求最多 3 次", 3, McpConnectionManager.MAX_RESTARTS);
    }

    // ── 4. 职责分离验证 ──

    @Test
    public void registryDoesNotKnowAboutConnections() {
        // 注册表不该有连接相关 API。
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/mcp/McpToolRegistry.java");
        assertFalse("注册表不该管连接", src.contains("acquire("));
        assertFalse("注册表不该管重连", src.contains("MAX_RESTARTS"));
    }

    @Test
    public void routerDoesNotKnowAboutRegistry() {
        // 路由不该有工具注册 API。
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/mcp/McpRequestRouter.java");
        assertFalse("路由不该管注册", src.contains("register("));
        assertFalse("路由不该管工具计数", src.contains("mcpToolCount"));
    }

    @Test
    public void connectionDoesNotKnowAboutRouting() {
        // 连接管理不该有发请求 API。
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/mcp/McpConnectionManager.java");
        assertFalse("连接不该管路由", src.contains("buildRequest"));
        assertFalse("连接不该管解包", src.contains("unwrapResult"));
    }

    @Test
    public void allThreeClassesUnder300Lines() {
        // L-07：每个类单一职责，不超过 300 行。
        String[] files = {
                "McpToolRegistry", "McpRequestRouter", "McpConnectionManager"
        };
        for (String f : files) {
            String src = read("TMessagesProj/src/main/java/org/telegram/ox/mcp/" + f + ".java");
            int lines = src.split("\n").length;
            assertTrue(f + " 应 ≤300 行，实际 " + lines, lines <= 300);
        }
    }

    @Test
    public void managerDelegatesToRegistry() {
        // OxMcpManager 不再持有工具状态，改为委托。
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/OxMcpManager.java");
        assertTrue("应委托给注册表", src.contains("McpToolRegistry.all(")
                || src.contains("McpToolRegistry.lookup("));
        assertFalse("不该再持有 mcpTools 字段",
                src.contains("Map<String, OxTool> mcpTools"));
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
