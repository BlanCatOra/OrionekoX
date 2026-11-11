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
 * L-06：OpenAI Chat Completions 协议。
 *
 * <p>这是基准实现——其他 provider 的差异都以它为参照。
 *
 * <p>协议特征：
 * <ul>
 *   <li>URL：{@code {base}/chat/completions}</li>
 *   <li>请求体：{@code {model, messages, stream, tools?, tool_choice?}}</li>
 *   <li>响应：{@code choices[0].message.content} + {@code choices[0].message.tool_calls}</li>
 *   <li>流式：{@code data: {"choices":[{"delta":{"content":"..."}}]}}</li>
 *   <li>鉴权：{@code Authorization: Bearer <key>}</li>
 * </ul>
 */
public class OpenAIProvider implements Provider {

    @NonNull
    @Override
    public String id() {
        return "openai";
    }

    @NonNull
    @Override
    public String displayName() {
        return "OpenAI 兼容";
    }

    @NonNull
    @Override
    public String chatUrl(@NonNull String baseUrl) {
        return baseUrl.replaceAll("/+$", "") + "/chat/completions";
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
            body.put("messages", messages);
            body.put("stream", true);
            if (withTools && tools != null && tools.length() > 0) {
                body.put("tools", tools);
                body.put("tool_choice", "auto");
            }
            if (extraBody != null) {
                java.util.Iterator<String> keys = extraBody.keys();
                while (keys.hasNext()) {
                    String k = keys.next();
                    if ("messages".equals(k) || "stream".equals(k)) continue;
                    body.put(k, extraBody.get(k));
                }
            }
        } catch (Exception ignored) {
            // JSONObject.put 只在 key 为 null 时抛，这里 key 都是常量
        }
        return body;
    }

    @NonNull
    @Override
    public ChatResult parseChatResponse(@NonNull JSONObject body) {
        ChatResult r = new ChatResult();
        JSONArray choices = body.optJSONArray("choices");
        if (choices == null || choices.length() == 0) return r;
        JSONObject msg = choices.optJSONObject(0) == null
                ? null : choices.optJSONObject(0).optJSONObject("message");
        if (msg == null) return r;
        r.content = msg.optString("content", "");
        JSONArray calls = msg.optJSONArray("tool_calls");
        if (calls != null) {
            for (int i = 0; i < calls.length(); i++) {
                JSONObject c = calls.optJSONObject(i);
                if (c == null) continue;
                JSONObject fn = c.optJSONObject("function");
                if (fn == null) continue;
                ToolCall tc = new ToolCall();
                tc.id = c.optString("id", "");
                tc.name = fn.optString("name", "");
                tc.arguments = fn.optString("arguments", "{}");
                r.toolCalls.add(tc);
            }
        }
        return r;
    }

    @Nullable
    @Override
    public String parseStreamLine(@NonNull String data) {
        try {
            JSONObject o = new JSONObject(data);
            JSONArray choices = o.optJSONArray("choices");
            if (choices == null || choices.length() == 0) return null;
            JSONObject delta = choices.optJSONObject(0) == null
                    ? null : choices.optJSONObject(0).optJSONObject("delta");
            if (delta == null) return null;
            String text = delta.optString("content", "");
            return text.isEmpty() ? null : text;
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
            JSONArray choices = o.optJSONArray("choices");
            if (choices == null || choices.length() == 0) return out;
            JSONObject delta = choices.optJSONObject(0) == null
                    ? null : choices.optJSONObject(0).optJSONObject("delta");
            if (delta == null) return out;
            JSONArray calls = delta.optJSONArray("tool_calls");
            if (calls == null) return out;
            for (int i = 0; i < calls.length(); i++) {
                JSONObject c = calls.optJSONObject(i);
                if (c == null) continue;
                JSONObject fn = c.optJSONObject("function");
                if (fn == null) continue;
                ToolCall tc = new ToolCall();
                tc.id = c.optString("id", "");
                tc.name = fn.optString("name", "");
                tc.arguments = fn.optString("arguments", "{}");
                out.add(tc);
            }
        } catch (Exception ignored) {
            // 流式行可能不完整，忽略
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
        if ("none".equals(authType)) {
            // 不鉴权
        } else if ("header".equals(authType) && headerName != null && !headerName.isEmpty()) {
            h.put(headerName, apiKey);
        } else if ("custom".equals(authType) && customHeaders != null) {
            java.util.Iterator<String> keys = customHeaders.keys();
            while (keys.hasNext()) {
                String k = keys.next();
                String v = customHeaders.optString(k, "");
                // 支持 {key} 占位符
                h.put(k, v.replace("{key}", apiKey));
            }
        } else {
            // 默认 bearer
            h.put("Authorization", "Bearer " + apiKey);
        }
        return h;
    }
}
