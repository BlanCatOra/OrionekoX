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
 * L-06：Google Gemini 原生协议。
 *
 * <p>和 OpenAI 的差异：
 * <ul>
 *   <li>URL：{@code {base}/models/{model}:streamGenerateContent?alt=sse}</li>
 *   <li>role 是 {@code user} / {@code model}（不是 {@code assistant}）</li>
 *   <li>消息内容：{@code {role, parts:[{text:"..."}]}}</li>
 *   <li>{@code systemInstruction} 是顶层字段</li>
 *   <li>工具：{@code {functionDeclarations:[...]}}</li>
 *   <li>响应：{@code candidates[0].content.parts[]}</li>
 *   <li>鉴权：{@code x-goog-api-key} 或 query 参数 {@code ?key=}</li>
 * </ul>
 */
public class GeminiProvider implements Provider {

    @NonNull
    @Override
    public String id() {
        return "gemini";
    }

    @NonNull
    @Override
    public String displayName() {
        return "Google Gemini";
    }

    @NonNull
    @Override
    public String chatUrl(@NonNull String baseUrl) {
        // model 在 buildChatBody 里，URL 需要它——这里用占位，
        // 调用方拿到 model 后调 chatUrlFor(baseUrl, model)。
        return baseUrl.replaceAll("/+$", "") + "/models/{model}:streamGenerateContent?alt=sse";
    }

    /** 带 model 的 URL（Gemini 的 model 在路径里）。 */
    @NonNull
    public String chatUrlFor(@NonNull String baseUrl, @NonNull String model) {
        return baseUrl.replaceAll("/+$", "") + "/models/" + model
                + ":streamGenerateContent?alt=sse";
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
            // Gemini 的 model 在 URL 路径里，但 body 里也带一份——
            // 有些自建代理只读 body，不解析路径。
            body.put("model", model);
            // system 抽到 systemInstruction
            StringBuilder system = new StringBuilder();
            JSONArray contents = new JSONArray();
            for (int i = 0; i < messages.length(); i++) {
                JSONObject m = messages.optJSONObject(i);
                if (m == null) continue;
                String role = m.optString("role", "user");
                String content = m.optString("content", "");
                if ("system".equals(role)) {
                    if (system.length() > 0) system.append("\n\n");
                    system.append(content);
                    continue;
                }
                JSONObject c = new JSONObject();
                // assistant → model
                c.put("role", "assistant".equals(role) ? "model" : "user");
                JSONArray parts = new JSONArray();
                parts.put(new JSONObject().put("text", content));
                c.put("parts", parts);
                contents.put(c);
            }
            if (system.length() > 0) {
                body.put("systemInstruction", new JSONObject()
                        .put("parts", new JSONArray()
                                .put(new JSONObject().put("text", system.toString()))));
            }
            body.put("contents", contents);

            // 工具：OpenAI function → Gemini functionDeclarations
            if (withTools && tools != null && tools.length() > 0) {
                JSONArray decls = new JSONArray();
                for (int i = 0; i < tools.length(); i++) {
                    JSONObject t = tools.optJSONObject(i);
                    if (t == null) continue;
                    JSONObject fn = t.optJSONObject("function");
                    if (fn == null) continue;
                    JSONObject d = new JSONObject();
                    d.put("name", fn.optString("name", ""));
                    d.put("description", fn.optString("description", ""));
                    JSONObject params = fn.optJSONObject("parameters");
                    if (params != null) d.put("parameters", params);
                    decls.put(d);
                }
                body.put("tools", new JSONArray()
                        .put(new JSONObject().put("functionDeclarations", decls)));
            }

            if (extraBody != null) {
                java.util.Iterator<String> keys = extraBody.keys();
                while (keys.hasNext()) {
                    String k = keys.next();
                    if ("contents".equals(k) || "systemInstruction".equals(k)) continue;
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
        JSONArray candidates = body.optJSONArray("candidates");
        if (candidates == null || candidates.length() == 0) return r;
        JSONObject content = candidates.optJSONObject(0) == null
                ? null : candidates.optJSONObject(0).optJSONObject("content");
        if (content == null) return r;
        JSONArray parts = content.optJSONArray("parts");
        if (parts == null) return r;
        StringBuilder text = new StringBuilder();
        for (int i = 0; i < parts.length(); i++) {
            JSONObject p = parts.optJSONObject(i);
            if (p == null) continue;
            if (p.has("text")) {
                text.append(p.optString("text", ""));
            } else if (p.has("functionCall")) {
                JSONObject fc = p.optJSONObject("functionCall");
                if (fc == null) continue;
                ToolCall tc = new ToolCall();
                tc.id = "gemini-" + i;
                tc.name = fc.optString("name", "");
                JSONObject args = fc.optJSONObject("args");
                tc.arguments = args == null ? "{}" : args.toString();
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
            JSONArray candidates = o.optJSONArray("candidates");
            if (candidates == null || candidates.length() == 0) return null;
            JSONObject content = candidates.optJSONObject(0) == null
                    ? null : candidates.optJSONObject(0).optJSONObject("content");
            if (content == null) return null;
            JSONArray parts = content.optJSONArray("parts");
            if (parts == null) return null;
            StringBuilder sb = new StringBuilder();
            for (int i = 0; i < parts.length(); i++) {
                JSONObject p = parts.optJSONObject(i);
                if (p != null && p.has("text")) sb.append(p.optString("text", ""));
            }
            return sb.length() == 0 ? null : sb.toString();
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
            JSONArray candidates = o.optJSONArray("candidates");
            if (candidates == null || candidates.length() == 0) return out;
            JSONObject content = candidates.optJSONObject(0) == null
                    ? null : candidates.optJSONObject(0).optJSONObject("content");
            if (content == null) return out;
            JSONArray parts = content.optJSONArray("parts");
            if (parts == null) return out;
            for (int i = 0; i < parts.length(); i++) {
                JSONObject p = parts.optJSONObject(i);
                if (p == null || !p.has("functionCall")) continue;
                JSONObject fc = p.optJSONObject("functionCall");
                if (fc == null) continue;
                ToolCall tc = new ToolCall();
                tc.id = "gemini-" + i;
                tc.name = fc.optString("name", "");
                JSONObject args = fc.optJSONObject("args");
                tc.arguments = args == null ? "{}" : args.toString();
                out.add(tc);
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
            // Gemini 默认用 x-goog-api-key
            h.put("x-goog-api-key", apiKey);
        }
        return h;
    }
}
