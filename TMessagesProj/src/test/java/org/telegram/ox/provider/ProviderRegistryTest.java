package org.telegram.ox.provider;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertNull;
import static org.junit.Assert.assertTrue;

import org.json.JSONArray;
import org.json.JSONObject;
import org.junit.Test;

import java.util.List;
import java.util.Map;

/**
 * L-06：provider 抽象。
 *
 * <p>验收：至少两个 provider 实现能通过同一接口接入。
 *
 * <p>这个测试用<b>同一套断言</b>跑四个 provider——如果某个 provider 的
 * 行为偏离接口契约，对应断言就会失败。
 */
public class ProviderRegistryTest {

    /** 四个实现的 id。 */
    private static final String[] ALL = {"openai", "openai-responses", "claude", "gemini"};

    private JSONArray messages() throws Exception {
        JSONArray a = new JSONArray();
        a.put(new JSONObject().put("role", "system").put("content", "你是助手"));
        a.put(new JSONObject().put("role", "user").put("content", "你好"));
        return a;
    }

    private JSONArray tools() throws Exception {
        JSONArray a = new JSONArray();
        JSONObject fn = new JSONObject();
        fn.put("name", "read_file");
        fn.put("description", "读文件");
        fn.put("parameters", new JSONObject().put("type", "object"));
        a.put(new JSONObject().put("type", "function").put("function", fn));
        return a;
    }

    // ── 注册表 ──

    @Test
    public void registryHasFourProviders() {
        // L-06 要求：OpenAIProvider / AnthropicProvider / GeminiProvider / CustomProvider
        assertEquals("应注册 5 个（含 custom）", 5, ProviderRegistry.REGISTRY.size());
        assertNotNull("应有 openai", ProviderRegistry.REGISTRY.get("openai"));
        assertNotNull("应有 openai-responses", ProviderRegistry.REGISTRY.get("openai-responses"));
        assertNotNull("应有 claude", ProviderRegistry.REGISTRY.get("claude"));
        assertNotNull("应有 gemini", ProviderRegistry.REGISTRY.get("gemini"));
        assertNotNull("应有 custom", ProviderRegistry.REGISTRY.get("custom"));
    }

    @Test
    public void createReturnsRightImpl() {
        assertTrue("openai 应是 OpenAIProvider",
                ProviderRegistry.create("openai") instanceof OpenAIProvider);
        assertTrue("openai-responses 应是 OpenAIResponsesProvider",
                ProviderRegistry.create("openai-responses") instanceof OpenAIResponsesProvider);
        assertTrue("claude 应是 AnthropicProvider",
                ProviderRegistry.create("claude") instanceof AnthropicProvider);
        assertTrue("gemini 应是 GeminiProvider",
                ProviderRegistry.create("gemini") instanceof GeminiProvider);
    }

    @Test
    public void unknownStyleFallsBackToDefault() {
        // 旧配置可能带未知值，不该崩。
        Provider p = ProviderRegistry.create("not-a-real-style");
        assertNotNull("应回退", p);
        assertEquals("应回退到 openai", "openai", p.id());
        assertEquals("null 也回退", "openai", ProviderRegistry.create(null).id());
        assertEquals("空串也回退", "openai", ProviderRegistry.create("").id());
    }

    @Test
    public void providerIdMapsToApiStyle() {
        // OxProviderPreset 的 id 是厂商名，要映射到协议名。
        assertTrue("anthropic → AnthropicProvider",
                ProviderRegistry.forProviderId("anthropic") instanceof AnthropicProvider);
        assertEquals("gemini → gemini", "gemini",
                ProviderRegistry.forProviderId("gemini").id());
        assertEquals("openrouter → openai", "openai",
                ProviderRegistry.forProviderId("openrouter").id());
        assertEquals("deepseek → openai", "openai",
                ProviderRegistry.forProviderId("deepseek").id());
        assertEquals("null → openai", "openai",
                ProviderRegistry.forProviderId(null).id());
    }

    // ── 同一接口：四个实现都满足契约 ──

    @Test
    public void allProvidersHaveStableId() {
        for (String style : ALL) {
            Provider p = ProviderRegistry.create(style);
            assertNotNull(style + " 应有 id", p.id());
            assertFalse(style + " 的 id 不该为空", p.id().isEmpty());
            assertNotNull(style + " 应有 displayName", p.displayName());
            assertFalse(style + " 的 displayName 不该为空", p.displayName().isEmpty());
        }
    }

    @Test
    public void allProvidersBuildChatUrl() {
        // 同一接口：chatUrl(baseUrl) 都要返回非空 URL。
        for (String style : ALL) {
            Provider p = ProviderRegistry.create(style);
            String url = p.chatUrl("https://api.example.com/v1");
            assertNotNull(style + " 的 url 不该为 null", url);
            assertTrue(style + " 的 url 应以 https 开头", url.startsWith("https://"));
            assertFalse(style + " 的 url 不该带双斜杠",
                    url.contains("//chat") || url.contains("//messages")
                            || url.contains("//responses") || url.contains("//models"));
        }
    }

    @Test
    public void urlsDifferByProtocol() {
        // 四个协议的 URL 路径必须不同——这是抽接口的价值。
        String openai = ProviderRegistry.create("openai").chatUrl("https://x/v1");
        String responses = ProviderRegistry.create("openai-responses").chatUrl("https://x/v1");
        String claude = ProviderRegistry.create("claude").chatUrl("https://x/v1");
        String gemini = ProviderRegistry.create("gemini").chatUrl("https://x/v1");

        assertTrue("openai 应是 /chat/completions", openai.endsWith("/chat/completions"));
        assertTrue("responses 应是 /responses", responses.endsWith("/responses"));
        assertTrue("claude 应是 /messages", claude.endsWith("/messages"));
        assertTrue("gemini 应含 streamGenerateContent", gemini.contains("streamGenerateContent"));
    }

    @Test
    public void allProvidersBuildChatBody() throws Exception {
        // 同一接口：buildChatBody 都要返回含 model 的 JSON。
        for (String style : ALL) {
            Provider p = ProviderRegistry.create(style);
            JSONObject body = p.buildChatBody(messages(), "test-model", true, tools(), null);
            assertNotNull(style + " 的 body 不该为 null", body);
            assertEquals(style + " 的 body 应含 model", "test-model",
                    body.optString("model"));
            // Gemini 的 stream 在 URL query (?alt=sse) 里，body 里没有——
            // 这是协议差异，不是缺陷。
            if (!"gemini".equals(style)) {
                assertTrue(style + " 的 body 应含 stream", body.optBoolean("stream"));
            }
        }
    }

    @Test
    public void allProvidersParseChatResponse() throws Exception {
        // 同一接口：parseChatResponse 都要能从各自格式里取出正文。
        // 每个 provider 喂自己格式的响应。
        assertEquals("openai 应取出正文", "hi",
                ProviderRegistry.create("openai").parseChatResponse(
                        openaiResponse("hi")).content);
        assertEquals("responses 应取出正文", "hi",
                ProviderRegistry.create("openai-responses").parseChatResponse(
                        responsesResponse("hi")).content);
        assertEquals("claude 应取出正文", "hi",
                ProviderRegistry.create("claude").parseChatResponse(
                        claudeResponse("hi")).content);
        assertEquals("gemini 应取出正文", "hi",
                ProviderRegistry.create("gemini").parseChatResponse(
                        geminiResponse("hi")).content);
    }

    @Test
    public void allProvidersParseToolCalls() throws Exception {
        // 同一接口：都要能取出工具调用。
        Provider.ChatResult openai = ProviderRegistry.create("openai")
                .parseChatResponse(openaiToolResponse());
        assertEquals("openai 应取到 1 个工具调用", 1, openai.toolCalls.size());
        assertEquals("工具名应正确", "read_file", openai.toolCalls.get(0).name);

        Provider.ChatResult claude = ProviderRegistry.create("claude")
                .parseChatResponse(claudeToolResponse());
        assertEquals("claude 应取到 1 个工具调用", 1, claude.toolCalls.size());
        assertEquals("工具名应正确", "read_file", claude.toolCalls.get(0).name);

        Provider.ChatResult gemini = ProviderRegistry.create("gemini")
                .parseChatResponse(geminiToolResponse());
        assertEquals("gemini 应取到 1 个工具调用", 1, gemini.toolCalls.size());
        assertEquals("工具名应正确", "read_file", gemini.toolCalls.get(0).name);

        Provider.ChatResult resp = ProviderRegistry.create("openai-responses")
                .parseChatResponse(responsesToolResponse());
        assertEquals("responses 应取到 1 个工具调用", 1, resp.toolCalls.size());
        assertEquals("工具名应正确", "read_file", resp.toolCalls.get(0).name);
    }

    @Test
    public void allProvidersParseStreamLine() throws Exception {
        // 同一接口：流式增量解析。
        assertEquals("openai 流式", "hi",
                ProviderRegistry.create("openai").parseStreamLine(
                        "{\"choices\":[{\"delta\":{\"content\":\"hi\"}}]}"));
        assertEquals("responses 流式", "hi",
                ProviderRegistry.create("openai-responses").parseStreamLine(
                        "{\"type\":\"response.output_text.delta\",\"delta\":\"hi\"}"));
        assertEquals("claude 流式", "hi",
                ProviderRegistry.create("claude").parseStreamLine(
                        "{\"type\":\"content_block_delta\",\"delta\":{\"text\":\"hi\"}}"));
        assertEquals("gemini 流式", "hi",
                ProviderRegistry.create("gemini").parseStreamLine(
                        "{\"candidates\":[{\"content\":{\"parts\":[{\"text\":\"hi\"}]}}]}"));
    }

    @Test
    public void allProvidersHandleGarbageStreamLine() {
        // 非法行不能崩，返回 null。
        for (String style : ALL) {
            assertNull(style + " 对垃圾行应返回 null",
                    ProviderRegistry.create(style).parseStreamLine("not json"));
            assertNull(style + " 对空对象应返回 null",
                    ProviderRegistry.create(style).parseStreamLine("{}"));
        }
    }

    @Test
    public void allProvidersBuildAuthHeaders() {
        // 同一接口：都要能构造鉴权头。
        for (String style : ALL) {
            Map<String, String> h = ProviderRegistry.create(style)
                    .buildAuthHeaders("sk-test", "bearer", null, null);
            assertNotNull(style + " 的头不该为 null", h);
            assertFalse(style + " 的 bearer 头不该为空", h.isEmpty());
        }
    }

    @Test
    public void authHeadersDifferByProtocol() {
        // OpenAI 用 Authorization: Bearer，Anthropic 用 x-api-key，Gemini 用 x-goog-api-key。
        Map<String, String> openai = ProviderRegistry.create("openai")
                .buildAuthHeaders("sk-1", "bearer", null, null);
        assertTrue("openai 应有 Authorization", openai.containsKey("Authorization"));
        assertEquals("openai 应是 Bearer", "Bearer sk-1", openai.get("Authorization"));

        Map<String, String> claude = ProviderRegistry.create("claude")
                .buildAuthHeaders("sk-1", "bearer", null, null);
        assertTrue("claude 应有 x-api-key", claude.containsKey("x-api-key"));
        assertEquals("claude 的 key 直接放头里", "sk-1", claude.get("x-api-key"));
        assertTrue("claude 应有 anthropic-version", claude.containsKey("anthropic-version"));

        Map<String, String> gemini = ProviderRegistry.create("gemini")
                .buildAuthHeaders("sk-1", "bearer", null, null);
        assertTrue("gemini 应有 x-goog-api-key", gemini.containsKey("x-goog-api-key"));
    }

    @Test
    public void authTypeNoneSkipsAuth() {
        for (String style : ALL) {
            Map<String, String> h = ProviderRegistry.create(style)
                    .buildAuthHeaders("sk-1", "none", null, null);
            assertFalse(style + " 的 none 模式不该带 Authorization",
                    h.containsKey("Authorization"));
            assertFalse(style + " 的 none 模式不该带 x-api-key",
                    h.containsKey("x-api-key"));
        }
    }

    @Test
    public void authTypeHeaderUsesCustomName() {
        for (String style : ALL) {
            Map<String, String> h = ProviderRegistry.create(style)
                    .buildAuthHeaders("sk-1", "header", "X-My-Key", null);
            assertEquals(style + " 应用自定义头名", "sk-1", h.get("X-My-Key"));
        }
    }

    @Test
    public void authTypeCustomSupportsPlaceholder() throws Exception {
        JSONObject custom = new JSONObject();
        custom.put("X-Key", "{key}");
        custom.put("X-Fixed", "abc");
        for (String style : ALL) {
            Map<String, String> h = ProviderRegistry.create(style)
                    .buildAuthHeaders("sk-1", "custom", null, custom);
            assertEquals(style + " 的 {key} 应被替换", "sk-1", h.get("X-Key"));
            assertEquals(style + " 的固定值应保留", "abc", h.get("X-Fixed"));
        }
    }

    // ── 协议差异：system 处理 ──

    @Test
    public void systemMessageHandledPerProtocol() throws Exception {
        // OpenAI 把 system 留在 messages 里；Anthropic/Gemini/Responses 抽到顶层。
        JSONObject openai = ProviderRegistry.create("openai")
                .buildChatBody(messages(), "m", false, null, null);
        assertEquals("openai 的 messages 应含 2 条（含 system）",
                2, openai.optJSONArray("messages").length());

        JSONObject claude = ProviderRegistry.create("claude")
                .buildChatBody(messages(), "m", false, null, null);
        assertTrue("claude 应有顶层 system", claude.has("system"));
        assertEquals("claude 的 messages 应只剩 1 条",
                1, claude.optJSONArray("messages").length());

        JSONObject gemini = ProviderRegistry.create("gemini")
                .buildChatBody(messages(), "m", false, null, null);
        assertTrue("gemini 应有 systemInstruction", gemini.has("systemInstruction"));
        assertEquals("gemini 的 contents 应只剩 1 条",
                1, gemini.optJSONArray("contents").length());

        JSONObject resp = ProviderRegistry.create("openai-responses")
                .buildChatBody(messages(), "m", false, null, null);
        assertTrue("responses 应有 instructions", resp.has("instructions"));
        assertEquals("responses 的 input 应只剩 1 条",
                1, resp.optJSONArray("input").length());
    }

    @Test
    public void claudeRequiresMaxTokens() throws Exception {
        // Anthropic 的 max_tokens 是必填，其他协议不需要。
        JSONObject claude = ProviderRegistry.create("claude")
                .buildChatBody(messages(), "m", false, null, null);
        assertTrue("claude 应有 max_tokens", claude.has("max_tokens"));
        assertTrue("max_tokens 应 > 0", claude.optInt("max_tokens") > 0);
    }

    @Test
    public void geminiMapsAssistantToModel() throws Exception {
        // Gemini 的 role 是 user/model，不是 user/assistant。
        JSONArray msgs = new JSONArray();
        msgs.put(new JSONObject().put("role", "user").put("content", "问"));
        msgs.put(new JSONObject().put("role", "assistant").put("content", "答"));
        JSONObject body = ProviderRegistry.create("gemini")
                .buildChatBody(msgs, "m", false, null, null);
        JSONArray contents = body.optJSONArray("contents");
        assertEquals("应有 2 条", 2, contents.length());
        assertEquals("第一条应是 user", "user",
                contents.optJSONObject(0).optString("role"));
        assertEquals("第二条应是 model（不是 assistant）", "model",
                contents.optJSONObject(1).optString("role"));
    }

    // ── 工具格式转换 ──

    @Test
    public void toolFormatConvertedPerProtocol() throws Exception {
        JSONObject openai = ProviderRegistry.create("openai")
                .buildChatBody(messages(), "m", true, tools(), null);
        JSONObject oTool = openai.optJSONArray("tools").optJSONObject(0);
        assertTrue("openai 工具应有 type=function", oTool.has("type"));
        assertTrue("openai 工具应嵌 function", oTool.has("function"));

        JSONObject claude = ProviderRegistry.create("claude")
                .buildChatBody(messages(), "m", true, tools(), null);
        JSONObject cTool = claude.optJSONArray("tools").optJSONObject(0);
        assertTrue("claude 工具应有 input_schema", cTool.has("input_schema"));
        assertFalse("claude 工具不该有 type=function", cTool.has("type"));

        JSONObject gemini = ProviderRegistry.create("gemini")
                .buildChatBody(messages(), "m", true, tools(), null);
        JSONObject gTools = gemini.optJSONArray("tools").optJSONObject(0);
        assertTrue("gemini 工具应有 functionDeclarations",
                gTools.has("functionDeclarations"));

        JSONObject resp = ProviderRegistry.create("openai-responses")
                .buildChatBody(messages(), "m", true, tools(), null);
        JSONObject rTool = resp.optJSONArray("tools").optJSONObject(0);
        assertTrue("responses 工具应是扁平格式（有 name 无 function）",
                rTool.has("name") && !rTool.has("function"));
    }

    // ── 响应构造辅助 ──

    private JSONObject openaiResponse(String text) throws Exception {
        return new JSONObject().put("choices", new JSONArray()
                .put(new JSONObject().put("message",
                        new JSONObject().put("content", text))));
    }

    private JSONObject responsesResponse(String text) throws Exception {
        return new JSONObject().put("output", new JSONArray()
                .put(new JSONObject().put("type", "message")
                        .put("content", new JSONArray()
                                .put(new JSONObject().put("type", "output_text")
                                        .put("text", text)))));
    }

    private JSONObject claudeResponse(String text) throws Exception {
        return new JSONObject().put("content", new JSONArray()
                .put(new JSONObject().put("type", "text").put("text", text)));
    }

    private JSONObject geminiResponse(String text) throws Exception {
        return new JSONObject().put("candidates", new JSONArray()
                .put(new JSONObject().put("content", new JSONObject()
                        .put("parts", new JSONArray()
                                .put(new JSONObject().put("text", text))))));
    }

    private JSONObject openaiToolResponse() throws Exception {
        return new JSONObject().put("choices", new JSONArray()
                .put(new JSONObject().put("message", new JSONObject()
                        .put("content", "")
                        .put("tool_calls", new JSONArray()
                                .put(new JSONObject()
                                        .put("id", "call-1")
                                        .put("function", new JSONObject()
                                                .put("name", "read_file")
                                                .put("arguments", "{\"path\":\"a\"}")))))));
    }

    private JSONObject claudeToolResponse() throws Exception {
        return new JSONObject().put("content", new JSONArray()
                .put(new JSONObject().put("type", "tool_use")
                        .put("id", "call-1")
                        .put("name", "read_file")
                        .put("input", new JSONObject().put("path", "a"))));
    }

    private JSONObject geminiToolResponse() throws Exception {
        return new JSONObject().put("candidates", new JSONArray()
                .put(new JSONObject().put("content", new JSONObject()
                        .put("parts", new JSONArray()
                                .put(new JSONObject().put("functionCall", new JSONObject()
                                        .put("name", "read_file")
                                        .put("args", new JSONObject().put("path", "a"))))))));
    }

    private JSONObject responsesToolResponse() throws Exception {
        return new JSONObject().put("output", new JSONArray()
                .put(new JSONObject().put("type", "function_call")
                        .put("call_id", "call-1")
                        .put("name", "read_file")
                        .put("arguments", "{\"path\":\"a\"}")));
    }
}
