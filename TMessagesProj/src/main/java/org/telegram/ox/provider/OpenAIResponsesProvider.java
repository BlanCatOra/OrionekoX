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
 * L-06：OpenAI Responses API 协议（{@code /v1/responses}）。
 *
 * <p>和 Chat Completions 的差异：
 * <ul>
 *   <li>URL：{@code {base}/responses}（不是 {@code /chat/completions}）</li>
 *   <li>{@code input} 代替 {@code messages}</li>
 *   <li>{@code instructions} 代替 system 消息</li>
 *   <li>工具格式：{@code {type:"function", name, description, parameters}}（扁平，不嵌 function）</li>
 *   <li>响应：{@code output[]} 数组，元素可能是 {@code message} 或 {@code function_call}</li>
 *   <li>流式：{@code response.output_text.delta}</li>
 * </ul>
 */
public class OpenAIResponsesProvider implements Provider {

    @NonNull
    @Override
    public String id() {
        return "openai-responses";
    }

    @NonNull
    @Override
    public String displayName() {
        return "OpenAI Responses";
    }

    @NonNull
    @Override
    public String chatUrl(@NonNull String baseUrl) {
        return baseUrl.replaceAll("/+$", "") + "/responses";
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
            body.put("stream", true);

            StringBuilder instructions = new StringBuilder();
            JSONArray input = new JSONArray();
            for (int i = 0; i < messages.length(); i++) {
                JSONObject m = messages.optJSONObject(i);
                if (m == null) continue;
                String role = m.optString("role", "user");
                String content = m.optString("content", "");
                if ("system".equals(role)) {
                    if (instructions.length() > 0) instructions.append("\n\n");
                    instructions.append(content);
                    continue;
                }
                input.put(new JSONObject()
                        .put("role", role)
                        .put("content", content));
            }
            if (instructions.length() > 0) {
                body.put("instructions", instructions.toString());
            }
            body.put("input", input);

            // 工具：扁平格式
            if (withTools && tools != null && tools.length() > 0) {
                JSONArray flat = new JSONArray();
                for (int i = 0; i < tools.length(); i++) {
                    JSONObject t = tools.optJSONObject(i);
                    if (t == null) continue;
                    JSONObject fn = t.optJSONObject("function");
                    if (fn == null) continue;
                    JSONObject f = new JSONObject();
                    f.put("type", "function");
                    f.put("name", fn.optString("name", ""));
                    f.put("description", fn.optString("description", ""));
                    JSONObject params = fn.optJSONObject("parameters");
                    if (params != null) f.put("parameters", params);
                    flat.put(f);
                }
                body.put("tools", flat);
            }

            if (extraBody != null) {
                java.util.Iterator<String> keys = extraBody.keys();
                while (keys.hasNext()) {
                    String k = keys.next();
                    if ("input".equals(k) || "instructions".equals(k)) continue;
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
        JSONArray output = body.optJSONArray("output");
        if (output == null) return r;
        StringBuilder text = new StringBuilder();
        for (int i = 0; i < output.length(); i++) {
            JSONObject item = output.optJSONObject(i);
            if (item == null) continue;
            String type = item.optString("type", "");
            if ("message".equals(type)) {
                JSONArray content = item.optJSONArray("content");
                if (content == null) continue;
                for (int j = 0; j < content.length(); j++) {
                    JSONObject c = content.optJSONObject(j);
                    if (c != null && "output_text".equals(c.optString("type"))) {
                        text.append(c.optString("text", ""));
                    }
                }
            } else if ("function_call".equals(type)) {
                ToolCall tc = new ToolCall();
                tc.id = item.optString("call_id", item.optString("id", ""));
                tc.name = item.optString("name", "");
                tc.arguments = item.optString("arguments", "{}");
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
            if ("response.output_text.delta".equals(type)) {
                String delta = o.optString("delta", "");
                return delta.isEmpty() ? null : delta;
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
            if ("response.output_item.done".equals(o.optString("type"))) {
                JSONObject item = o.optJSONObject("item");
                if (item != null && "function_call".equals(item.optString("type"))) {
                    ToolCall tc = new ToolCall();
                    tc.id = item.optString("call_id", item.optString("id", ""));
                    tc.name = item.optString("name", "");
                    tc.arguments = item.optString("arguments", "{}");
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
        if ("none".equals(authType)) {
            // 不鉴权
        } else if ("header".equals(authType) && headerName != null && !headerName.isEmpty()) {
            h.put(headerName, apiKey);
        } else if ("custom".equals(authType) && customHeaders != null) {
            java.util.Iterator<String> keys = customHeaders.keys();
            while (keys.hasNext()) {
                String k = keys.next();
                h.put(k, customHeaders.optString(k, "").replace("{key}", apiKey));
            }
        } else {
            h.put("Authorization", "Bearer " + apiKey);
        }
        return h;
    }
}
