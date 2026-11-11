package org.telegram.ox.provider;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.json.JSONArray;
import org.json.JSONObject;

import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

/**
 * L-06：Anthropic Messages 协议。
 *
 * <p>和 OpenAI 的差异（这是抽接口的价值所在）：
 * <ul>
 *   <li>URL：{@code {base}/messages}（不是 {@code /chat/completions}）</li>
 *   <li>{@code system} 是<b>顶层字段</b>，不在 {@code messages} 里</li>
 *   <li>{@code max_tokens} <b>必填</b>（OpenAI 可选）</li>
 *   <li>工具格式：{@code {name, description, input_schema}}（不是 {@code {type:"function", function:{...}}}）</li>
 *   <li>响应：{@code content} 是<b>数组</b>（可能有 text 块和 tool_use 块）</li>
 *   <li>鉴权：{@code x-api-key} + {@code anthropic-version}（不是 Bearer）</li>
 * </ul>
 */
public class AnthropicProvider implements Provider {

    /** Anthropic 要求显式版本头。 */
    private static final String API_VERSION = "2023-06-01";

    /** max_tokens 必填，给个合理默认。 */
    private static final int DEFAULT_MAX_TOKENS = 4096;

    @NonNull
    @Override
    public String id() {
        return "anthropic";
    }

    @NonNull
    @Override
    public String displayName() {
        return "Anthropic";
    }

    @NonNull
    @Override
    public String chatUrl(@NonNull String baseUrl) {
        return baseUrl.replaceAll("/+$", "") + "/messages";
    }

    @NonNull
    @Override
    public JSONObject buildChatBody(@NonNull JSONArray messages,
                                    @NonNull String model,
                                    boolean withTools,
                                    @Nullable JSONArray tools,
                                    @Nullable JSONObject extraBody) {
        JSONObject body = new JSONObject();
        try {
            body.put("model", model);
            body.put("max_tokens", DEFAULT_MAX_TOKENS);
            body.put("stream", true);

            // system 要单独抽出来，不能留在 messages 里
            StringBuilder system = new StringBuilder();
            JSONArray rest = new JSONArray();
            for (int i = 0; i < messages.length(); i++) {
                JSONObject m = messages.optJSONObject(i);
                if (m == null) continue;
                if ("system".equals(m.optString("role"))) {
                    if (system.length() > 0) system.append("\n\n");
                    system.append(m.optString("content", ""));
                } else {
                    rest.put(m);
                }
            }
            if (system.length() > 0) body.put("system", system.toString());
            body.put("messages", rest);

            // 工具格式转换：OpenAI function → Anthropic input_schema
            if (withTools && tools != null && tools.length() > 0) {
                JSONArray converted = new JSONArray();
                for (int i = 0; i < tools.length(); i++) {
                    JSONObject t = tools.optJSONObject(i);
                    if (t == null) continue;
                    JSONObject fn = t.optJSONObject("function");
                    if (fn == null) continue;
                    JSONObject c = new JSONObject();
                    c.put("name", fn.optString("name", ""));
                    c.put("description", fn.optString("description", ""));
                    c.put("input_schema", fn.optJSONObject("parameters") == null
                            ? new JSONObject().put("type", "object")
                            : fn.optJSONObject("parameters"));
                    converted.put(c);
                }
                body.put("tools", converted);
            }

            if (extraBody != null) {
                java.util.Iterator<String> keys = extraBody.keys();
                while (keys.hasNext()) {
                    String k = keys.next();
                    if ("messages".equals(k) || "stream".equals(k) || "system".equals(k)) continue;
                    body.put(k, extraBody.get(k));
                }
            }
        } catch (Exception ignored) {
            // key 都是常量
        }
        return body;
    }

    @NonNull
    @Override
    public ChatResult parseChatResponse(@NonNull JSONObject body) {
        ChatResult r = new ChatResult();
        JSONArray content = body.optJSONArray("content");
        if (content == null) return r;
        StringBuilder text = new StringBuilder();
        for (int i = 0; i < content.length(); i++) {
            JSONObject block = content.optJSONObject(i);
            if (block == null) continue;
            String type = block.optString("type", "");
            if ("text".equals(type)) {
                text.append(block.optString("text", ""));
            } else if ("tool_use".equals(type)) {
                ToolCall tc = new ToolCall();
                tc.id = block.optString("id", "");
                tc.name = block.optString("name", "");
                JSONObject input = block.optJSONObject("input");
                tc.arguments = input == null ? "{}" : input.toString();
                r.toolCalls.add(tc);
            }
        }
        r.content = text.toString();
        return r;
    }

    @Nullable
    @Override
    public String parseStreamLine(@NonNull String data) {
        try {
            JSONObject o = new JSONObject(data);
            String type = o.optString("type", "");
            if ("content_block_delta".equals(type)) {
                JSONObject delta = o.optJSONObject("delta");
                if (delta == null) return null;
                String text = delta.optString("text", "");
                return text.isEmpty() ? null : text;
            }
            return null;
        } catch (Exception e) {
            return null;
        }
    }

    @NonNull
    @Override
    public List<ToolCall> parseStreamToolCalls(@NonNull String data) {
        List<ToolCall> out = new ArrayList<>();
        try {
            JSONObject o = new JSONObject(data);
            // Anthropic 的 tool_use 在 content_block_start 里给完整块
            if ("content_block_start".equals(o.optString("type"))) {
                JSONObject block = o.optJSONObject("content_block");
                if (block != null && "tool_use".equals(block.optString("type"))) {
                    ToolCall tc = new ToolCall();
                    tc.id = block.optString("id", "");
                    tc.name = block.optString("name", "");
                    JSONObject input = block.optJSONObject("input");
                    tc.arguments = input == null ? "{}" : input.toString();
                    out.add(tc);
                }
            }
        } catch (Exception ignored) {
            // 流式行可能不完整
        }
        return out;
    }

    @NonNull
    @Override
    public Map<String, String> buildAuthHeaders(@NonNull String apiKey,
                                                @NonNull String authType,
                                                @Nullable String headerName,
                                                @Nullable JSONObject customHeaders) {
        Map<String, String> h = new LinkedHashMap<>();
        // Anthropic 必须带版本头
        h.put("anthropic-version", API_VERSION);
        if ("none".equals(authType)) {
            // 不鉴权（本地代理场景）
        } else if ("header".equals(authType) && headerName != null && !headerName.isEmpty()) {
            h.put(headerName, apiKey);
        } else if ("custom".equals(authType) && customHeaders != null) {
            java.util.Iterator<String> keys = customHeaders.keys();
            while (keys.hasNext()) {
                String k = keys.next();
                h.put(k, customHeaders.optString(k, "").replace("{key}", apiKey));
            }
        } else {
            // Anthropic 默认用 x-api-key，不是 Authorization
            h.put("x-api-key", apiKey);
        }
        return h;
    }
}
