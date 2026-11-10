package org.telegram.ox;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertNull;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

/** B-08：鉴权配置的四种类型与 key 池轮询。 */
public class OxAuthConfigTest {

    @Test
    public void bearerAddsAuthorizationHeader() {
        OxAuthConfig c = OxAuthConfig.bearer("sk-abc");
        java.util.Map<String, String> h = c.headers();
        assertEquals("Bearer sk-abc", h.get("Authorization"));
        assertEquals(1, h.size());
    }

    @Test
    public void bearerWithEmptyTokenAddsNothing() {
        OxAuthConfig c = OxAuthConfig.bearer("");
        assertTrue("空 token 不该加头", c.headers().isEmpty());
    }

    @Test
    public void headerModeUsesCustomHeaderName() {
        OxAuthConfig c = new OxAuthConfig();
        c.type = OxAuthConfig.Type.HEADER;
        c.headerName = "X-API-Key";
        c.token = "abc123";
        java.util.Map<String, String> h = c.headers();
        assertEquals("abc123", h.get("X-API-Key"));
        assertNull("不该有 Authorization", h.get("Authorization"));
    }

    @Test
    public void headerModeDefaultsToXApiKey() {
        OxAuthConfig c = new OxAuthConfig();
        c.type = OxAuthConfig.Type.HEADER;
        c.headerName = "";
        c.token = "abc";
        assertEquals("abc", c.headers().get("X-API-Key"));
    }

    @Test
    public void customModeExpandsHeaders() {
        OxAuthConfig c = new OxAuthConfig();
        c.type = OxAuthConfig.Type.CUSTOM;
        c.customHeaders.put("X-Api-Key", "k1");
        c.customHeaders.put("X-Org", "acme");
        java.util.Map<String, String> h = c.headers();
        assertEquals("k1", h.get("X-Api-Key"));
        assertEquals("acme", h.get("X-Org"));
        assertEquals(2, h.size());
    }

    @Test
    public void noneModeAddsNothing() {
        OxAuthConfig c = OxAuthConfig.none();
        assertTrue(c.headers().isEmpty());
    }

    @Test
    public void keyPoolOverridesSingleToken() {
        OxAuthConfig c = OxAuthConfig.bearer("single");
        c.keyPool.add("k1");
        c.keyPool.add("k2");
        assertEquals("k1", c.effectiveToken());
    }

    @Test
    public void roundRobinRotates() {
        OxAuthConfig c = OxAuthConfig.bearer("");
        c.keyRotation = OxAuthConfig.KeyRotation.ROUND_ROBIN;
        c.keyPool.add("k1");
        c.keyPool.add("k2");
        c.keyPool.add("k3");
        assertEquals("k1", c.effectiveToken());
        assertEquals("k2", c.effectiveToken());
        assertEquals("k3", c.effectiveToken());
        assertEquals("k1", c.effectiveToken());  // 回到开头
    }

    @Test
    public void markKeyFailedAdvancesCursor() {
        OxAuthConfig c = OxAuthConfig.bearer("");
        c.keyRotation = OxAuthConfig.KeyRotation.ROUND_ROBIN;
        c.keyPool.add("k1");
        c.keyPool.add("k2");
        assertEquals("k1", c.effectiveToken());
        assertTrue("还有别的 key 可试", c.markKeyFailed("k1"));
        assertEquals("k2", c.effectiveToken());
    }

    @Test
    public void markKeyFailedReturnsFalseForSingleKey() {
        OxAuthConfig c = OxAuthConfig.bearer("");
        c.keyPool.add("only");
        assertFalse("只有一个 key 时没有备选", c.markKeyFailed("only"));
    }

    @Test
    public void randomRotationPicksFromPool() {
        OxAuthConfig c = OxAuthConfig.bearer("");
        c.keyRotation = OxAuthConfig.KeyRotation.RANDOM;
        c.keyPool.add("k1");
        c.keyPool.add("k2");
        for (int i = 0; i < 20; i++) {
            String picked = c.effectiveToken();
            assertTrue("应来自池里：" + picked, "k1".equals(picked) || "k2".equals(picked));
        }
    }

    @Test
    public void hasCredentialsForEveryMode() {
        assertTrue("bearer 有 token", OxAuthConfig.bearer("x").hasCredentials());
        assertFalse("bearer 空 token", OxAuthConfig.bearer("").hasCredentials());
        assertTrue("none 总是可用", OxAuthConfig.none().hasCredentials());

        OxAuthConfig custom = new OxAuthConfig();
        custom.type = OxAuthConfig.Type.CUSTOM;
        assertFalse("custom 空头不可用", custom.hasCredentials());
        custom.customHeaders.put("X", "y");
        assertTrue("custom 有头可用", custom.hasCredentials());

        OxAuthConfig pool = OxAuthConfig.bearer("");
        pool.keyPool.add("k");
        assertTrue("有 key 池可用", pool.hasCredentials());
    }

    @Test
    public void validateCatchesMissingFields() {
        assertNull("bearer 有 token 应通过", OxAuthConfig.bearer("x").validate());
        assertNotNull("bearer 空 token 应报错", OxAuthConfig.bearer("").validate());
        assertNull("none 应通过", OxAuthConfig.none().validate());

        OxAuthConfig header = new OxAuthConfig();
        header.type = OxAuthConfig.Type.HEADER;
        header.headerName = "";
        assertNotNull("header 缺头名应报错", header.validate());
        header.headerName = "X-API-Key";
        header.token = "t";
        assertNull("header 完整应通过", header.validate());

        OxAuthConfig custom = new OxAuthConfig();
        custom.type = OxAuthConfig.Type.CUSTOM;
        assertNotNull("custom 空头应报错", custom.validate());
        custom.customHeaders.put("X", "y");
        assertNull("custom 有头应通过", custom.validate());
    }

    @Test
    public void describeHasNoTokenPlaintext() {
        // 日志里不能出现 token 明文。
        OxAuthConfig c = OxAuthConfig.bearer("sk-secret-12345");
        String d = c.describe();
        assertFalse("describe 不该含 token 明文：" + d, d.contains("sk-secret-12345"));
        assertTrue("应含类型：" + d, d.contains("BEARER"));
    }

    @Test
    public void describeShowsKeyPoolSize() {
        OxAuthConfig c = OxAuthConfig.bearer("");
        c.keyPool.add("k1");
        c.keyPool.add("k2");
        String d = c.describe();
        assertTrue("应含 key 数量：" + d, d.contains("2 keys"));
    }

    @Test
    public void transportUsesAuthConfig() {
        // 请求层要按 AuthConfig 组装头，不再硬编码 Bearer。
        String src = read("OxHarnessTransport.java");
        assertTrue("应有 authOf 方法", src.contains("static OxAuthConfig authOf("));
        assertTrue("应遍历 headers()", src.contains("authOf(agent).headers().entrySet()"));
        assertFalse("不该再有硬编码 Bearer",
                src.contains("conn.setRequestProperty(\"Authorization\", \"Bearer \" + token)"));
    }

    @Test
    public void agentPersistsAuthFields() {
        // 三个新字段要能存能读。
        String src = read("OxAgent.java");
        assertTrue("应有 harnessAuthType", src.contains("public String harnessAuthType"));
        assertTrue("应有 harnessHeaderName", src.contains("public String harnessHeaderName"));
        assertTrue("应有 harnessCustomHeaders", src.contains("public String harnessCustomHeaders"));
        assertTrue("应序列化 auth_type", src.contains("\"harness_auth_type\""));
        assertTrue("应反序列化 auth_type", src.contains("optString(\"harness_auth_type\""));
    }

    private String read(String rel) {
        try {
            return new String(java.nio.file.Files.readAllBytes(
                    java.nio.file.Paths.get("src/main/java/org/telegram/ox/" + rel)),
                    java.nio.charset.StandardCharsets.UTF_8);
        } catch (Throwable t) {
            return "";
        }
    }
}
