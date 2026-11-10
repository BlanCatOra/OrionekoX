package org.telegram.ox;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

/**
 * A-08：局域网连接支持多种鉴权形式 + key 池。
 *
 * <p>验收：局域网连接页能选鉴权方式，至少两种都能连通。
 */
public class OxLanAuthFormsTest {

    private String read(String rel) {
        try {
            return new String(java.nio.file.Files.readAllBytes(
                    java.nio.file.Paths.get("src/main/java/org/telegram/ox/" + rel)),
                    java.nio.charset.StandardCharsets.UTF_8);
        } catch (Throwable t) {
            return "";
        }
    }

    @Test
    public void agentHasKeyPoolField() {
        String s = read("OxAgent.java");
        assertTrue("应有 harnessKeyPool 字段", s.contains("public String harnessKeyPool"));
        assertTrue("应序列化 key_pool", s.contains("\"harness_key_pool\""));
        assertTrue("应反序列化 key_pool", s.contains("optString(\"harness_key_pool\""));
    }

    @Test
    public void transportParsesKeyPool() {
        String s = read("OxHarnessTransport.java");
        assertTrue("authOf 应解析 key 池", s.contains("agent.harnessKeyPool"));
        assertTrue("应按逗号/换行分隔", s.contains("split(\"[,"));
        assertTrue("应加到 keyPool", s.contains("c.keyPool.add(k)"));
    }

    @Test
    public void configPageHasKeyPoolField() {
        String s = read("ui/chat/OxAgentConfig.java");
        assertTrue("应有 lanKeyPool 控件", s.contains("EditText lanKeyPool"));
        assertTrue("应保存 key 池", s.contains("agent.harnessKeyPool = lanKeyPool.getText()"));
        assertTrue("应有「API Key 池」标签", s.contains("API Key 池"));
    }

    @Test
    public void keyPoolHiddenInNoneMode() {
        String s = read("ui/chat/OxAgentConfig.java");
        assertTrue("none 模式应隐藏 key 池",
                s.contains("lanKeyPool.setVisibility(\"none\".equals(authType[0])"));
    }

    @Test
    public void fourAuthTypesSelectable() {
        String s = read("ui/chat/OxAgentConfig.java");
        assertTrue("应有 bearer", s.contains("\"bearer\""));
        assertTrue("应有 header", s.contains("\"header\""));
        assertTrue("应有 custom", s.contains("\"custom\""));
        assertTrue("应有 none", s.contains("\"none\""));
        assertTrue("应有四种标签", s.contains("Bearer Token"));
        assertTrue("应有自定义请求头名标签", s.contains("\\u81ea\\u5b9a\\u4e49\\u8bf7\\u6c42\\u5934\\u540d"));
        assertTrue("应有不鉴权标签", s.contains("\\u4e0d\\u9274\\u6743"));
    }

    @Test
    public void onlyRelevantFieldsShown() {
        // A-08：每种方式只显示对应字段，不要把所有字段堆一起。
        String s = read("ui/chat/OxAgentConfig.java");
        assertTrue("头名只在 header 模式显示",
                s.contains("lanHeaderName.setVisibility(\"header\".equals(authType[0])"));
        assertTrue("自定义头只在 custom 模式显示",
                s.contains("lanCustom.setVisibility(\"custom\".equals(authType[0])"));
    }

    @Test
    public void keyPoolSplitsOnCommaAndNewline() {
        // 直接验证分割逻辑（复刻 transport 里的 split）。
        String raw = "key1, key2\nkey3\r\nkey4";
        java.util.List<String> out = new java.util.ArrayList<>();
        for (String part : raw.split("[,\\n\\r]+")) {
            String k = part.trim();
            if (!k.isEmpty()) out.add(k);
        }
        assertEquals(4, out.size());
        assertEquals("key1", out.get(0));
        assertEquals("key2", out.get(1));
        assertEquals("key3", out.get(2));
        assertEquals("key4", out.get(3));
    }

    @Test
    public void keyPoolOverridesSingleTokenInAuthConfig() {
        // key 池非空时，effectiveToken 用池里的。
        OxAuthConfig c = OxAuthConfig.bearer("single-token");
        c.keyPool.add("pool-key-1");
        c.keyPool.add("pool-key-2");
        assertEquals("pool-key-1", c.effectiveToken());
        assertFalse("不该用单 token", "single-token".equals(c.effectiveToken()));
    }

    @Test
    public void keyPoolRoundRobinWorks() {
        OxAuthConfig c = OxAuthConfig.bearer("");
        c.keyPool.add("a");
        c.keyPool.add("b");
        assertEquals("a", c.effectiveToken());
        assertEquals("b", c.effectiveToken());
        assertEquals("a", c.effectiveToken());
    }

    @Test
    public void headerModeSendsCustomHeaderName() {
        // A-08 验收：至少两种方式能连通。header 方式要发对头名。
        OxAuthConfig c = new OxAuthConfig();
        c.type = OxAuthConfig.Type.HEADER;
        c.headerName = "X-API-Key";
        c.token = "secret";
        java.util.Map<String, String> h = c.headers();
        assertEquals("secret", h.get("X-API-Key"));
        assertFalse("不该发 Authorization", h.containsKey("Authorization"));
    }

    @Test
    public void bearerModeSendsAuthorization() {
        OxAuthConfig c = OxAuthConfig.bearer("secret");
        java.util.Map<String, String> h = c.headers();
        assertEquals("Bearer secret", h.get("Authorization"));
    }

    @Test
    public void customModeSendsArbitraryHeaders() {
        // Kelivo 的 Custom Request 做法。
        OxAuthConfig c = new OxAuthConfig();
        c.type = OxAuthConfig.Type.CUSTOM;
        c.customHeaders.put("X-Anything", "v1");
        c.customHeaders.put("X-Other", "v2");
        java.util.Map<String, String> h = c.headers();
        assertEquals("v1", h.get("X-Anything"));
        assertEquals("v2", h.get("X-Other"));
        assertEquals(2, h.size());
    }

    @Test
    public void noneModeSendsNothing() {
        assertTrue(OxAuthConfig.none().headers().isEmpty());
    }
}
