package org.telegram.ox;


import androidx.annotation.Nullable;
import androidx.annotation.NonNull;
import org.json.JSONArray;
import org.json.JSONObject;

import java.io.BufferedReader;
import java.io.InputStream;
import java.io.InputStreamReader;
import java.net.HttpURLConnection;
import java.net.URL;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

/**
 * OpenAI-compatible chat completions client for OrionekoX agents. Speaks the same wire
 * protocol for cloud (DeepSeek/OpenAI/...) and local (Ollama, llama.cpp server, container
 * dsh/opencode) backends: baseUrl + /chat/completions with streaming SSE, falling back to
 * plain JSON when a local server ignores stream=true.
 *
 * One round per call; the multi-round tool-calling loop is driven by the UI so permission
 * dialogs never block a thread.
 */
public class OxModelHub {

    /** Result of one completion round. */
    public static class Round {
        public String content = "";
        public final List<ToolCall> toolCalls = new ArrayList<>();
        public boolean hasToolCalls() { return !toolCalls.isEmpty(); }
    }

    public static class ToolCall {
        public String id = "";
        public String name = "";
        public String arguments = "";   // JSON string, may be {}
    }

    public interface RoundCallback {
        /** Streaming text delta (final answer text only, not tool args). */
        default void onDelta(String text) {}
        /** Round finished: either content, or toolCalls to execute, or both. */
        void onRound(Round round);
        void onError(String message);
    }

    /** Owns one HTTP exchange. Cancelling also suppresses already-posted callbacks. */
    public static final class Call {
        private volatile boolean cancelled;
        private volatile HttpURLConnection connection;
        private volatile Thread worker;
        public void cancel() {
            cancelled = true;
            HttpURLConnection active = connection;
            if (active != null) active.disconnect();
            Thread thread = worker;
            if (thread != null) thread.interrupt();
        }
    }

    public static Call completeRound(final OxAgent agent, final JSONArray messages, final boolean withTools, final RoundCallback callback) {
        final Call call = new Call();
        final RoundCallback cb = new RoundCallback() {
            @Override public void onDelta(String text) { if (!call.cancelled) callback.onDelta(text); }
            @Override public void onRound(Round round) { if (!call.cancelled) callback.onRound(round); }
            @Override public void onError(String message) { if (!call.cancelled) callback.onError(message); }
        };
        if (agent.isEchoMode()) {
            // Echo mode has no model to decide tool calls - surface that clearly.
            OxRuntime.runOnUi(() -> cb.onError("echo mode: no model backend configured"));
            return call;
        }
        call.worker = new Thread(() -> {
            HttpURLConnection conn = null;
            try {
                if (call.cancelled) return;
                String effectiveModel = agent.effectiveModel();
                String effectiveBaseUrl = agent.effectiveBaseUrl();
                String effectiveApiKey = agent.effectiveApiKey();
                String effectiveEffort = agent.effectiveReasoningEffort();
                JSONObject body = new JSONObject();
                body.put("model", effectiveModel);
                body.put("messages", messages);
                body.put("stream", true);
                if (agent.temperature >= 0) body.put("temperature", agent.temperature);
                if (agent.topP >= 0) body.put("top_p", agent.topP);
                if (agent.maxTokens > 0) body.put("max_tokens", agent.maxTokens);
                if (agent.presencePenalty != 0) body.put("presence_penalty", agent.presencePenalty);
                if (agent.frequencyPenalty != 0) body.put("frequency_penalty", agent.frequencyPenalty);
                if (agent.topK > 0) body.put("top_k", agent.topK);
                if (agent.seed >= 0) body.put("seed", agent.seed);
                if (agent.stop != null && !agent.stop.trim().isEmpty()) {
                    JSONArray stop = new JSONArray();
                    for (String part : agent.stop.split(",")) {
                        if (!part.trim().isEmpty()) stop.put(part.trim());
                    }
                    if (stop.length() > 0) body.put("stop", stop);
                }
                if (!effectiveEffort.isEmpty() && !"auto".equals(effectiveEffort)) {
                    body.put("reasoning_effort", effectiveEffort);
                }
                java.util.Collection<OxTool> availableTools;
                if (withTools && OxMcpManager.hasEnabledServers() && OxMcpManager.mcpToolCount() == 0) {
                    // first use in this process: fetch MCP tool lists synchronously -
                    // we are on the worker thread, so a blocking initialize is safe
                    OxMcpManager.refreshEnabledServersSync();
                } else {
                    OxMcpManager.ensureRefreshedAsync();
                }
                availableTools = OxMcpManager.tools();
                if (withTools && !availableTools.isEmpty()) {
                    JSONArray tools = new JSONArray();
                    for (OxTool t : availableTools) {
                        JSONObject fn = new JSONObject();
                        fn.put("name", t.name());
                        fn.put("description", t.description());
                        fn.put("parameters", t.parameters());
                        tools.put(new JSONObject().put("type", "function").put("function", fn));
                    }
                    body.put("tools", tools);
                    if (agent.toolChoice != null && !agent.toolChoice.isEmpty()
                            && !"auto".equals(agent.toolChoice)) {
                        body.put("tool_choice", agent.toolChoice);
                    } else {
                        body.put("tool_choice", "auto");
                    }
                    if (agent.parallelToolCalls == false) {
                        body.put("parallel_tool_calls", false);
                    }
                }
                if (agent.extraBody != null && !agent.extraBody.trim().isEmpty()) {
                    try {
                        JSONObject extra = new JSONObject(agent.extraBody);
                        java.util.Iterator<String> keys = extra.keys();
                        while (keys.hasNext()) {
                            String k = keys.next();
                            if ("messages".equals(k) || "stream".equals(k)) continue;
                            body.put(k, extra.get(k));
                        }
                    } catch (Exception t) {
                    org.telegram.ox.OxLog.w("OxModelHub", "操作失败", t);
                    }
                }

                String url = effectiveBaseUrl.replaceAll("/+$", "") + "/chat/completions";
                if (call.cancelled) return;
                conn = (HttpURLConnection) new URL(url).openConnection();
                call.connection = conn;
                if (call.cancelled) return;
                conn.setRequestMethod("POST");
                conn.setRequestProperty("Content-Type", "application/json");
                if (!effectiveApiKey.isEmpty()) {
                    conn.setRequestProperty("Authorization", "Bearer " + effectiveApiKey);
                }
                conn.setRequestProperty("Accept", "text/event-stream");
                applyHeaders(conn, agent);
                conn.setConnectTimeout(30_000);
                conn.setReadTimeout(120_000);
                conn.setDoOutput(true);
                conn.getOutputStream().write(body.toString().getBytes(StandardCharsets.UTF_8));

                int code = conn.getResponseCode();
                if (code != 200) {
                    String err = readAll(conn.getErrorStream());
                    postError(cb, "HTTP " + code + (err.isEmpty() ? "" : ": " + err.substring(0, Math.min(err.length(), 300))));
                    return;
                }

                String ctype = conn.getHeaderField("Content-Type");
                Round round;
                if (ctype != null && ctype.contains("text/event-stream")) {
                    round = parseStream(conn.getInputStream(), cb);
                } else {
                    // Local servers (llama.cpp & friends) sometimes ignore stream=true.
                    round = parseJsonResponse(readAll(conn.getInputStream()));
                }
                final Round r = round;
                OxRuntime.runOnUi(() -> cb.onRound(r));
            } catch (Exception e) {
                if (!call.cancelled) {
                    OxRuntime.e("OxModelHub", e);
                    postError(cb, e.getMessage() == null ? e.getClass().getSimpleName() : e.getMessage());
                }
            } catch (OutOfMemoryError exhausted) {
                postError(cb, "本次请求超过可用内存，消息已保留，请调整上下文或附件后重试。");
            } finally {
                call.connection = null;
                if (conn != null) conn.disconnect();
                call.worker = null;
            }
        }, "ox-model");
        call.worker.start();
        return call;
    }

    // ---- streaming: accumulate content deltas AND tool_calls fragments (indexed) ----

    private static Round parseStream(InputStream in, RoundCallback cb) throws Exception {
        Round round = new Round();
        Map<Integer, ToolCall> calls = new LinkedHashMap<>();
        StringBuilder content = new StringBuilder();
        try (BufferedReader reader = new BufferedReader(new InputStreamReader(in, StandardCharsets.UTF_8))) {
            String line;
            while ((line = reader.readLine()) != null) {
                if (!line.startsWith("data:")) continue;
                String payload = line.substring(5).trim();
                if ("[DONE]".equals(payload)) break;
                if (payload.isEmpty()) continue;
                JSONObject chunk = new JSONObject(payload);
                JSONArray choices = chunk.optJSONArray("choices");
                if (choices == null || choices.length() == 0) continue;
                JSONObject choice = choices.getJSONObject(0);
                JSONObject delta = choice.optJSONObject("delta");
                if (delta != null) {
                    String piece = delta.optString("content", "");
                    if (!piece.isEmpty()) {
                        content.append(piece);
                        final String p = piece;
                        OxRuntime.runOnUi(() -> cb.onDelta(p));
                    }
                    JSONArray tcs = delta.optJSONArray("tool_calls");
                    if (tcs != null) {
                        for (int i = 0; i < tcs.length(); i++) {
                            JSONObject tc = tcs.getJSONObject(i);
                            int idx = tc.optInt("index", 0);
                            ToolCall c = calls.computeIfAbsent(idx, k -> new ToolCall());
                            if (tc.has("id")) c.id = tc.getString("id");
                            JSONObject fn = tc.optJSONObject("function");
                            if (fn != null) {
                                if (fn.has("name") && !fn.isNull("name")) {
                                    String n = fn.optString("name", "");
                                    if (!n.isEmpty() && !"null".equals(n)) c.name += n;
                                }
                                if (fn.has("arguments") && !fn.isNull("arguments")) {
                                    String a = fn.optString("arguments", "");
                                    if (!"null".equals(a)) c.arguments += a;
                                }
                            }
                        }
                    }
                }
            }
        }
        round.content = content.toString();
        round.toolCalls.addAll(calls.values());
        round.toolCalls.removeIf(c -> c.name.isEmpty());
        return round;
    }

    // ---- non-streaming response ----

    /**
     * L-09：解析 OpenAI 格式的响应体。
     *
     * <p>改成包私有以便单测——这是纯 JSON 解析，不碰网络。
     */
    static Round parseJsonResponse(String body) throws Exception {
        Round round = new Round();
        JSONObject resp = new JSONObject(body);
        JSONArray choices = resp.optJSONArray("choices");
        if (choices == null || choices.length() == 0) {
            throw new IllegalArgumentException("no choices in response");
        }
        JSONObject msg = choices.getJSONObject(0).optJSONObject("message");
        if (msg == null) throw new IllegalArgumentException("no message in response");
        round.content = msg.optString("content", "");
        JSONArray tcs = msg.optJSONArray("tool_calls");
        if (tcs != null) {
            for (int i = 0; i < tcs.length(); i++) {
                JSONObject tc = tcs.getJSONObject(i);
                ToolCall c = new ToolCall();
                c.id = tc.optString("id", "");
                JSONObject fn = tc.optJSONObject("function");
                if (fn != null) {
                    c.name = fn.optString("name", "");
                    c.arguments = fn.optString("arguments", "{}");
                }
                if (!c.name.isEmpty()) round.toolCalls.add(c);
            }
        }
        return round;
    }

    private static void postError(final RoundCallback cb, final String msg) {
        OxRuntime.runOnUi(() -> cb.onError(msg));
    }

    private static String readAll(InputStream in) {
        if (in == null) return "";
        try (BufferedReader r = new BufferedReader(new InputStreamReader(in, StandardCharsets.UTF_8))) {
            StringBuilder sb = new StringBuilder();
            String line;
            while ((line = r.readLine()) != null) sb.append(line);
            return sb.toString();
        } catch (Exception e) {
            return "";
        }
    }

    /** Applies user-defined headers last, so they can override Authorization if needed. */
    private static void applyHeaders(HttpURLConnection conn, OxAgent agent) {
        if (agent == null || agent.headers == null) return;
        for (int i = 0; i < agent.headers.length(); i++) {
            JSONArray pair = agent.headers.optJSONArray(i);
            if (pair == null || pair.length() < 2) continue;
            String name = pair.optString(0, "").trim();
            String value = pair.optString(1, "");
            if (name.isEmpty() || name.contains("\r") || name.contains("\n")
                    || value.contains("\r") || value.contains("\n")) {
                continue;
            }
            try {
                conn.setRequestProperty(name, value);
            } catch (Throwable t) {
            org.telegram.ox.OxLog.e("OxModelHub", "网络请求失败", t);
            }
        }
    }

    public interface ModelsCallback {
        void onResult(java.util.List<String> ids, String error);
    }

    /**
     * B-03：带能力信息的模型条目。
     *
     * <p>后端返回的 /models 里，OpenAI 兼容接口通常只给 id；但有些实现
     * （OpenRouter、vLLM、LM Studio）会带 context_length、capabilities 之类。
     * 能读到就填，读不到留默认——不猜。
     */
    public static final class ModelInfo {
        @NonNull public final String id;
        /** 上下文长度，0 表示后端没说。 */
        public final int contextLength;
        /** 是否支持工具调用，null 表示后端没说。 */
        @Nullable public final Boolean tools;
        /** 是否支持视觉输入，null 表示后端没说。 */
        @Nullable public final Boolean vision;
        /** 是否推理模型，null 表示后端没说。 */
        public final Boolean reasoning;

        public ModelInfo(@NonNull String id, int contextLength,
                         @Nullable Boolean tools, @Nullable Boolean vision,
                         @Nullable Boolean reasoning) {
            this.id = id;
            this.contextLength = contextLength;
            this.tools = tools;
            this.vision = vision;
            this.reasoning = reasoning;
        }

        /** B-03：能力徽章串，照 RikkaHub 的 T / 图 / 推 / 1.1M。 */
        @NonNull
        public String badges() {
            StringBuilder out = new StringBuilder();
            if (Boolean.TRUE.equals(tools)) out.append("T ");
            if (Boolean.TRUE.equals(vision)) out.append("\u56fe ");
            if (Boolean.TRUE.equals(reasoning)) out.append("\u63a8 ");
            if (contextLength > 0) {
                if (contextLength >= 1_000_000) {
                    out.append(String.format(java.util.Locale.ROOT, "%.1fM",
                            contextLength / 1_000_000f));
                } else if (contextLength >= 1000) {
                    out.append(contextLength / 1000).append("K");
                } else {
                    out.append(contextLength);
                }
            }
            return out.toString().trim();
        }
    }

    /** B-03：带能力信息的回调。 */
    public interface ModelInfoCallback {
        void onResult(java.util.List<ModelInfo> models, String error);
    }

    /**
     * B-03：拉模型列表并尽量读出能力信息。
     *
     * <p>和 {@link #fetchModels(OxAgent, ModelsCallback)} 走同一个端点，
     * 只是多解析几个可选字段。字段缺失时对应能力留 null，UI 不显示徽章——
     * 不猜「大概支持工具」。
     */
    public static void fetchModelInfo(final OxAgent agent, @NonNull final ModelInfoCallback cb) {
        if (agent == null || agent.baseUrl == null || agent.baseUrl.trim().isEmpty()) {
            OxRuntime.runOnUi(() -> cb.onResult(new ArrayList<>(), "Base URL is empty"));
            return;
        }
        new Thread(() -> {
            HttpURLConnection conn = null;
            try {
                String url = agent.baseUrl.replaceAll("/+$", "") + "/models";
                conn = (HttpURLConnection) new URL(url).openConnection();
                conn.setRequestMethod("GET");
                if (agent.apiKey != null && !agent.apiKey.trim().isEmpty()) {
                    conn.setRequestProperty("Authorization", "Bearer " + agent.apiKey);
                }
                applyHeaders(conn, agent);
                conn.setConnectTimeout(15_000);
                conn.setReadTimeout(30_000);
                int code = conn.getResponseCode();
                String raw = code == 200 ? readAll(conn.getInputStream()) : readAll(conn.getErrorStream());
                if (code != 200) {
                    final String msg = "HTTP " + code + (raw.isEmpty() ? "" : ": " + raw.substring(0, Math.min(raw.length(), 160)));
                    OxRuntime.runOnUi(() -> cb.onResult(new ArrayList<>(), msg));
                    return;
                }
                JSONObject obj = new JSONObject(raw);
                JSONArray data = obj.optJSONArray("data");
                if (data == null) data = obj.optJSONArray("models");
                java.util.List<ModelInfo> out = new ArrayList<>();
                if (data != null) {
                    for (int i = 0; i < data.length(); i++) {
                        JSONObject m = data.optJSONObject(i);
                        String id = m == null ? data.optString(i)
                                : m.optString("id", m.optString("name", ""));
                        if (id == null || id.isEmpty()) continue;
                        String lower = id.toLowerCase();
                        if (lower.contains("embedding") || lower.contains("whisper") || lower.contains("tts")
                                || lower.contains("dall-e") || lower.contains("moderation")) {
                            continue;
                        }
                        int ctx = 0;
                        Boolean tools = null, vision = null, reasoning = null;
                        if (m != null) {
                            ctx = m.optInt("context_length", m.optInt("context_window", 0));
                            JSONObject caps = m.optJSONObject("capabilities");
                            if (caps != null) {
                                if (caps.has("tools")) tools = caps.optBoolean("tools");
                                if (caps.has("vision")) vision = caps.optBoolean("vision");
                                if (caps.has("reasoning")) reasoning = caps.optBoolean("reasoning");
                            }
                            // OpenRouter 风格：architecture.input_modalities
                            JSONObject arch = m.optJSONObject("architecture");
                            if (arch != null && vision == null) {
                                JSONArray mods = arch.optJSONArray("input_modalities");
                                if (mods != null) {
                                    for (int k = 0; k < mods.length(); k++) {
                                        if ("image".equals(mods.optString(k))) { vision = true; break; }
                                    }
                                }
                            }
                        }
                        boolean dup = false;
                        for (ModelInfo existing : out) if (existing.id.equals(id)) { dup = true; break; }
                        if (dup) continue;
                        out.add(new ModelInfo(id, ctx, tools, vision, reasoning));
                    }
                }
                java.util.Collections.sort(out, (a, b) -> a.id.compareToIgnoreCase(b.id));
                final java.util.List<ModelInfo> result = out;
                OxRuntime.runOnUi(() -> cb.onResult(result,
                        result.isEmpty() ? "No models returned" : null));
            } catch (Exception e) {
                final String msg = e.getClass().getSimpleName() + ": " + e.getMessage();
                OxRuntime.runOnUi(() -> cb.onResult(new ArrayList<>(), msg));
            } finally {
                if (conn != null) conn.disconnect();
            }
        }, "ox-model-info").start();
    }

    /** GET /models with the agent's auth and custom headers. */
    /**
     * 按地址和凭证拉模型列表。
     *
     * <p>给「测试局域网连接」用（R02）：用户还没保存 Agent，只有两个输入框
     * 的值。内部构造一个临时 OxAgent 复用同一套请求逻辑，不另写一份——
     * 两份实现迟早会走偏。
     */
    public static void fetchModels(@NonNull final String baseUrl,
                                   @NonNull final String token,
                                   @NonNull final ModelsCallback cb) {
        OxAgent probe = new OxAgent();
        probe.baseUrl = baseUrl;
        probe.apiKey = token;
        fetchModels(probe, cb);
    }

    public static void fetchModels(final OxAgent agent, final ModelsCallback cb) {
        if (agent == null || agent.baseUrl == null || agent.baseUrl.trim().isEmpty()) {
            OxRuntime.runOnUi(() -> cb.onResult(new ArrayList<>(), "Base URL is empty"));
            return;
        }
        new Thread(() -> {
            HttpURLConnection conn = null;
            try {
                String url = agent.baseUrl.replaceAll("/+$", "") + "/models";
                conn = (HttpURLConnection) new URL(url).openConnection();
                conn.setRequestMethod("GET");
                if (agent.apiKey != null && !agent.apiKey.trim().isEmpty()) {
                    conn.setRequestProperty("Authorization", "Bearer " + agent.apiKey);
                }
                applyHeaders(conn, agent);
                conn.setConnectTimeout(15_000);
                conn.setReadTimeout(30_000);
                int code = conn.getResponseCode();
                String raw = code == 200 ? readAll(conn.getInputStream()) : readAll(conn.getErrorStream());
                if (code != 200) {
                    final String msg = "HTTP " + code + (raw.isEmpty() ? "" : ": " + raw.substring(0, Math.min(raw.length(), 160)));
                    OxRuntime.runOnUi(() -> cb.onResult(new ArrayList<>(), msg));
                    return;
                }
                JSONObject obj = new JSONObject(raw);
                JSONArray data = obj.optJSONArray("data");
                if (data == null) data = obj.optJSONArray("models");
                java.util.List<String> ids = new ArrayList<>();
                if (data != null) {
                    for (int i = 0; i < data.length(); i++) {
                        JSONObject m = data.optJSONObject(i);
                        String id = m == null ? data.optString(i) : m.optString("id", m.optString("name", ""));
                        if (id == null || id.isEmpty()) continue;
                        String lower = id.toLowerCase();
                        if (lower.contains("embedding") || lower.contains("whisper") || lower.contains("tts")
                                || lower.contains("dall-e") || lower.contains("moderation")) {
                            continue;
                        }
                        if (!ids.contains(id)) ids.add(id);
                    }
                }
                java.util.Collections.sort(ids);
                final java.util.List<String> out = ids;
                OxRuntime.runOnUi(() -> cb.onResult(out, out.isEmpty() ? "No models returned" : null));
            } catch (Exception e) {
                final String msg = e.getClass().getSimpleName() + ": " + e.getMessage();
                OxRuntime.runOnUi(() -> cb.onResult(new ArrayList<>(), msg));
            } finally {
                if (conn != null) conn.disconnect();
            }
        }, "ox-model-list").start();
    }

    public interface TestCallback {
        void onResult(boolean ok, String message);
    }

    /** One tiny non-streaming round-trip used by the editor's "Test connection" row. */
    public static void test(final OxAgent agent, final TestCallback cb) {
        if (agent == null || agent.baseUrl == null || agent.baseUrl.trim().isEmpty()) {
            OxRuntime.runOnUi(() -> cb.onResult(false, "Base URL is empty"));
            return;
        }
        new Thread(() -> {
            HttpURLConnection conn = null;
            try {
                JSONObject body = new JSONObject();
                body.put("model", agent.model == null ? "" : agent.model);
                body.put("max_tokens", 8);
                body.put("stream", false);
                JSONArray messages = new JSONArray();
                messages.put(new JSONObject().put("role", "user").put("content", "Reply with OK."));
                body.put("messages", messages);

                String url = agent.baseUrl.replaceAll("/+$", "") + "/chat/completions";
                conn = (HttpURLConnection) new URL(url).openConnection();
                conn.setRequestMethod("POST");
                conn.setRequestProperty("Content-Type", "application/json");
                if (agent.apiKey != null && !agent.apiKey.trim().isEmpty()) {
                    conn.setRequestProperty("Authorization", "Bearer " + agent.apiKey);
                }
                conn.setRequestProperty("Accept", "application/json");
                applyHeaders(conn, agent);
                conn.setConnectTimeout(20_000);
                conn.setReadTimeout(30_000);
                conn.setDoOutput(true);
                conn.getOutputStream().write(body.toString().getBytes(StandardCharsets.UTF_8));

                int code = conn.getResponseCode();
                String resp = code == 200 ? readAll(conn.getInputStream()) : readAll(conn.getErrorStream());
                String detail = resp.length() > 180 ? resp.substring(0, 180) : resp;
                boolean ok = code == 200;
                String message = "HTTP " + code + (detail.isEmpty() ? "" : " · " + detail);
                OxRuntime.runOnUi(() -> cb.onResult(ok, message));
            } catch (Exception e) {
                String message = e.getClass().getSimpleName() + ": " + e.getMessage();
                OxRuntime.runOnUi(() -> cb.onResult(false, message));
            } finally {
                if (conn != null) conn.disconnect();
            }
        }, "ox-model-test").start();
    }
}
