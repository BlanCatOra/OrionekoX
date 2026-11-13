package org.telegram.ox;

import androidx.annotation.Nullable;
import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

// OrionekoX agent definition - the machine-readable half of the .oxagent pair
// (AGENTS.md holds the persona/rules, this holds wiring). See docs: agent.json spec v1.
public class OxAgent {

    public static final String SPEC = "1";

    public String id;
    public String name;
    /** N-04：新建 agent 时给默认 emoji，不然 UI 拿到 null。 */
    public String emoji = "🤖";
    public String agentsMd;
    /**
     * M-01：五类人格模块的开关。
     *
     * <p>结构 {@code {"slots":{"mbti":{"enabled":["INTJ"]}, ...}}}。
     * null 或空 = 全关，此时提示词与没有这个功能时逐字节一致。
     */
    @Nullable public JSONObject persona;
    public String baseUrl;   // OpenAI-compatible endpoint root, e.g. https://api.deepseek.com - empty => offline echo mode
    public String apiKey;    // TODO(M3): move into encrypted Vault
    public String model;
    /**
     * B-03：用户从后端勾选过的模型池。
     *
     * <p>{@link #model} 是当前实际在用的那一个（一个 Agent 同时只跑一个），
     * 这里是用户勾选的全部，聊天页的模型选择器从这里出列表，不用每次重新
     * fetch。空列表表示没勾过，回落到只认 {@link #model}。
     */
    @Nullable public java.util.List<String> modelPool;
    public boolean builtIn;
    public boolean pinned;    // sticks to the top of the agents block in the chat list
    public boolean archived;  // hidden from the main agents block; lives in an Archived section
    public long tgId;         // synthetic Telegram user id when running in local-account mode (0 = not yet assigned)
    public String remark;     // note line, mirrored into the synthetic user's last name
    public String firstMes = ""; // optional card greeting; used instead of the generic hello
    public String avatarPath; // master copy of the custom avatar image (may be null)
    public String providerId = "custom"; // OxProviderPreset id, for the editor only
    /** Custom request headers: [["X-Header","value"], ...]. Applied after defaults. */
    public JSONArray headers = new JSONArray();
    /** Operit SKILL.md ids enabled for this agent (folder names under Download/Operit/skills). */
    public JSONArray skillIds = new JSONArray();
    public double temperature = 0.7;
    public double topP = 1.0;
    public int maxTokens = 0;       // 0 = let the provider decide
    public int contextLength = 0;   // 0 = auto (roughly last 20 messages)
    /**
     * 输入 token 上限（F02）。
     *
     * <p>跟 {@link #contextLength} 不是一回事：contextLength 是「带几条历史」，
     * 这个是「发出去的请求体最多多少 token」。0 = 不限制。
     *
     * <p>超限时从最旧的消息开始丢，直到装得下——不是截断单条消息的正文，
     * 那样会把用户当前的问题切一半。
     */
    public int inputLimit = 0;
    public double presencePenalty = 0;
    public double frequencyPenalty = 0;
    public int topK = 0;            // 0 = omit
    public int seed = -1;           // -1 = omit / random
    public String stop = "";        // comma-separated stop sequences
    public String reasoningEffort = "auto"; // auto | low | medium | high
    /** B-04：上下文窗口（token 数）。0 = 用模型默认值。 */
    public int contextWindow = 0;
    /** B-04：思考预算（token 数）。0 = 不限制。 */
    public int reasoningBudget = 0;
    /** B-04：勾选可用的思考等级（逗号分隔）。空 = 用默认集。 */
    public String enabledEfforts = "";
    public String toolChoice = "auto";      // auto | required | none
    public boolean parallelToolCalls = true;
    public String extraBody = "";   // JSON object merged into the request body
    /** off | normal | vector - local memory library recall mode. */
    public String memoryMode = "normal";
    /** Number of chat entries before older context is compressed into memory. */
    public int memoryThreshold = 45;
    /** Maximum number of recalled memory entries injected per turn. */
    // R13：0 = 继承全局设置/性能档位预算；老档案里的显式 6 继续按显式处理。
    public int memoryRecall = 0;
    /** api | oxlinux | claude | opencode | commandcode | openclaw | hermes |
     *  codebuddy | dsh | pi | device | generic. Only api uses our local compact. */
    public String harness = "api";
    /** Session id understood by the external harness (for /compact or resume). */
    public String harnessSession = "";
    /** Optional compact command template; {session} and {cwd} are replaced. */
    public String harnessCompactCommand = "";
    /** Host bridge base URL, e.g. http://10.0.2.2:8765 (external harnesses only). */
    public String harnessEndpoint = "";
    /** Bearer token for the host bridge; wrapped by OxVault at rest. */
    public String harnessToken = "";
    /**
     * B-08：局域网鉴权方式。
     *
     * <p>{@code bearer} / {@code header} / {@code custom} / {@code none}。
     * 空或未知按 bearer 处理（向后兼容老配置）。
     */
    public String harnessAuthType = "bearer";
    /** B-08：HEADER 模式下的头名，如 {@code X-API-Key}。 */
    public String harnessHeaderName = "";
    /** B-08：CUSTOM 模式下的自定义头，JSON 对象字符串。 */
    public String harnessCustomHeaders = "";
    /**
     * A-08：多 key 池，逗号或换行分隔。
     *
     * <p>照 Operit 的「API key pool」和 Kelivo 的「Multi-Key Mode」：
     * 非空时按轮询用池里的 key，{@link #harnessToken} 被忽略。
     */
    public String harnessKeyPool = "";
    public String harnessTransport = "";

    /** Working directory the harness should run in on the bridge host. */
    public String harnessCwd = "";
    /** Optional provider/model override interpreted by the harness itself. */
    public String harnessModel = "";
    /** OpenClaw agent id (optional; other harnesses ignore it). */
    public String harnessAgent = "";
    /** Explicit, read-only mirror of harness turns into the local memory library.
     *  Mirror rows are never injected back into the harness. */
    public boolean harnessMirror = false;
    // tool name -> "auto" | "ask" | "deny"; missing entries fall back to the tool default
    public JSONObject toolsPolicy = new JSONObject();

    public static OxAgent fromJson(JSONObject o) throws JSONException {
        OxAgent a = new OxAgent();
        a.id = o.optString("id");
        a.name = o.optString("name");
        a.emoji = o.optString("emoji", "🤖");
        a.agentsMd = o.optString("agents_md", "");
        a.persona = o.optJSONObject("persona");
        a.baseUrl = o.optString("base_url", "");
        a.apiKey = o.optString("api_key", "");
        a.model = o.optString("model", "");
        a.builtIn = o.optBoolean("built_in", false);
        a.pinned = o.optBoolean("pinned", false);
        a.archived = o.optBoolean("archived", false);
        a.tgId = o.optLong("tg_id", 0);
        a.remark = o.optString("remark", "");
        a.firstMes = o.optString("first_mes", "");
        a.avatarPath = o.optString("avatar_path", "");
        org.json.JSONArray pool = o.optJSONArray("model_pool");
        if (pool != null && pool.length() > 0) {
            java.util.List<String> list = new java.util.ArrayList<>();
            for (int i = 0; i < pool.length(); i++) {
                String m = pool.optString(i, "");
                if (!m.isEmpty()) list.add(m);
            }
            a.modelPool = list;
        }
        a.providerId = o.optString("provider_id", "custom");
        JSONArray h = o.optJSONArray("headers");
        a.headers = h == null ? new JSONArray() : h;
        JSONArray skills = o.optJSONArray("skill_ids");
        a.skillIds = skills == null ? new JSONArray() : skills;
        // M5.17：缺省时用全局温度，而不是写死 0.7——否则设置里的温度对老 Agent 完全没有影响。
        a.temperature = o.optDouble("temperature", org.telegram.ox.OxMode.getTemperature());
        a.topP = o.optDouble("top_p", 1.0);
        a.maxTokens = o.optInt("max_tokens", 0);
        a.contextLength = o.optInt("context_length", 0);
        a.inputLimit = o.optInt("input_limit", 0);
        a.presencePenalty = o.optDouble("presence_penalty", 0);
        a.frequencyPenalty = o.optDouble("frequency_penalty", 0);
        a.topK = o.optInt("top_k", 0);
        a.seed = o.optInt("seed", -1);
        a.stop = o.optString("stop", "");
        a.reasoningEffort = o.optString("reasoning_effort", "auto");
        a.contextWindow = o.optInt("context_window", 0);
        a.reasoningBudget = o.optInt("reasoning_budget", 0);
        a.enabledEfforts = o.optString("enabled_efforts", "");
        a.toolChoice = o.optString("tool_choice", "auto");
        a.parallelToolCalls = o.optBoolean("parallel_tool_calls", true);
        a.extraBody = o.optString("extra_body", "");
        a.memoryMode = o.optString("memory_mode", "normal");
        a.memoryThreshold = o.optInt("memory_threshold", 45);
        a.memoryRecall = o.optInt("memory_recall", 0);
        a.harness = o.optString("harness", "api");
        a.harnessSession = o.optString("harness_session", "");
        a.harnessCompactCommand = o.optString("harness_compact_command", "");
        a.harnessEndpoint = o.optString("harness_endpoint", "");
        a.harnessTransport = o.optString("harness_transport", "");
        a.harnessToken = o.optString("harness_token", "");
        // B-08：鉴权配置。老配置没有这几个键，回落到 bearer。
        a.harnessAuthType = o.optString("harness_auth_type", "bearer");
        a.harnessHeaderName = o.optString("harness_header_name", "");
        a.harnessCustomHeaders = o.optString("harness_custom_headers", "");
        a.harnessKeyPool = o.optString("harness_key_pool", "");
        a.harnessCwd = o.optString("harness_cwd", "");
        a.harnessModel = o.optString("harness_model", "");
        a.harnessAgent = o.optString("harness_agent", "");
        a.harnessMirror = o.optBoolean("harness_mirror", false);
        JSONObject tp = o.optJSONObject("tools_policy");
        a.toolsPolicy = tp == null ? new JSONObject() : tp;
        return a;
    }

    public JSONObject toJson() throws JSONException {
        JSONObject o = new JSONObject();
        o.put("spec", SPEC);
        o.put("id", id);
        o.put("name", name);
        o.put("emoji", emoji);
        o.put("agents_md", agentsMd);
        if (persona != null) o.put("persona", persona);
        o.put("base_url", baseUrl);
        o.put("api_key", apiKey);
        o.put("model", model);
        o.put("built_in", builtIn);
        o.put("pinned", pinned);
        o.put("archived", archived);
        o.put("tg_id", tgId);
        o.put("remark", remark == null ? "" : remark);
        o.put("first_mes", firstMes == null ? "" : firstMes);
        o.put("avatar_path", avatarPath == null ? "" : avatarPath);
        if (modelPool != null && !modelPool.isEmpty()) {
            org.json.JSONArray pool = new org.json.JSONArray();
            for (String m : modelPool) pool.put(m);
            o.put("model_pool", pool);
        }
        o.put("provider_id", providerId == null ? "custom" : providerId);
        o.put("headers", headers == null ? new JSONArray() : headers);
        o.put("skill_ids", skillIds == null ? new JSONArray() : skillIds);
        o.put("temperature", temperature);
        o.put("top_p", topP);
        o.put("max_tokens", maxTokens);
        o.put("context_length", contextLength);
        o.put("input_limit", inputLimit);
        o.put("presence_penalty", presencePenalty);
        o.put("frequency_penalty", frequencyPenalty);
        o.put("top_k", topK);
        o.put("seed", seed);
        o.put("stop", stop == null ? "" : stop);
        o.put("reasoning_effort", reasoningEffort == null ? "auto" : reasoningEffort);
        o.put("context_window", contextWindow);
        o.put("reasoning_budget", reasoningBudget);
        o.put("enabled_efforts", enabledEfforts == null ? "" : enabledEfforts);
        o.put("tool_choice", toolChoice == null ? "auto" : toolChoice);
        o.put("parallel_tool_calls", parallelToolCalls);
        o.put("extra_body", extraBody == null ? "" : extraBody);
        o.put("memory_mode", memoryMode == null ? "normal" : memoryMode);
        o.put("memory_threshold", memoryThreshold);
        o.put("memory_recall", memoryRecall);
        o.put("harness", harness == null ? "api" : harness);
        o.put("harness_session", harnessSession == null ? "" : harnessSession);
        o.put("harness_compact_command",
                harnessCompactCommand == null ? "" : harnessCompactCommand);
        o.put("harness_endpoint", harnessEndpoint == null ? "" : harnessEndpoint);
        o.put("harness_transport", harnessTransport == null ? "" : harnessTransport);
        o.put("harness_token", harnessToken == null ? "" : harnessToken);
        o.put("harness_auth_type", harnessAuthType == null ? "bearer" : harnessAuthType);
        o.put("harness_header_name", harnessHeaderName == null ? "" : harnessHeaderName);
        o.put("harness_custom_headers", harnessCustomHeaders == null ? "" : harnessCustomHeaders);
        o.put("harness_key_pool", harnessKeyPool == null ? "" : harnessKeyPool);
        o.put("harness_cwd", harnessCwd == null ? "" : harnessCwd);
        o.put("harness_model", harnessModel == null ? "" : harnessModel);
        o.put("harness_agent", harnessAgent == null ? "" : harnessAgent);
        o.put("harness_mirror", harnessMirror);
        o.put("tools_policy", toolsPolicy);
        return o;
    }

    public String toolPolicy(OxTool tool) {
        String p = toolsPolicy.optString(tool.name(), null);
        return p == null || p.isEmpty() ? tool.defaultPolicy() : p;
    }

    /** 是否已配置该 Agent 专属 API 凭据（非全局继承）。 */
    public boolean hasDedicatedApiConfig() {
        return (apiKey != null && !apiKey.trim().isEmpty())
                || (!builtIn && baseUrl != null && !baseUrl.trim().isEmpty());
    }

    /** 有效 Base URL：专属配置优先；未配置专属凭据的非 echo Agent 继承全局 Provider。 */
    @androidx.annotation.NonNull
    public String effectiveBaseUrl() {
        if ("echo".equals(id) && (apiKey == null || apiKey.trim().isEmpty())) {
            return baseUrl == null ? "" : baseUrl.trim();
        }
        if (hasDedicatedApiConfig() && baseUrl != null && !baseUrl.trim().isEmpty()) {
            return baseUrl.trim();
        }
        String gUrl = OxMode.getGlobalBaseUrl();
        if (!gUrl.isEmpty()) return gUrl;
        return baseUrl == null ? "" : baseUrl.trim();
    }

    /** 有效 API Key：专属 Key 优先，空时继承全局 Provider Key。 */
    @androidx.annotation.NonNull
    public String effectiveApiKey() {
        if (apiKey != null && !apiKey.trim().isEmpty()) return apiKey.trim();
        if ("echo".equals(id)) return "";
        return OxMode.getGlobalApiKey();
    }

    /** 有效模型 ID：专属配置优先，未配置专属凭据时优先继承全局默认模型。 */
    @androidx.annotation.NonNull
    public String effectiveModel() {
        if (hasDedicatedApiConfig() && model != null && !model.trim().isEmpty()) {
            return model.trim();
        }
        String gModel = OxMode.getGlobalModel();
        if (!gModel.isEmpty()) return gModel;
        return model == null ? "" : model.trim();
    }

    /** 有效思考强度：Agent 显式指定（非 auto）优先，否则继承全局思考强度。 */
    @androidx.annotation.NonNull
    public String effectiveReasoningEffort() {
        if (reasoningEffort != null && !reasoningEffort.trim().isEmpty()
                && !"auto".equals(reasoningEffort.trim())) {
            return reasoningEffort.trim();
        }
        return OxMode.getReasoningEffort();
    }

    // Echo mode only when no backend at all. External harnesses deliberately
    // have no baseUrl - the host bridge owns the model - so they must never be
    // treated as offline echo mode.
    public boolean isEchoMode() {
        if (!OxHarnessAdapter.isLocalApi(this)) return false;
        return effectiveBaseUrl().isEmpty();
    }

    public String statusLine() {
        if (!OxHarnessAdapter.isLocalApi(this)) {
            String line = OxHarnessAdapter.label(harness);
            if (harnessModel != null && !harnessModel.isEmpty()) line += " · " + harnessModel;
            if (harnessSession != null && !harnessSession.isEmpty()) line += " · " + harnessSession;
            return line;
        }
        if (isEchoMode()) {
            return "offline · echo mode";
        }
        String u = effectiveBaseUrl();
        String m = effectiveModel();
        return m.isEmpty() ? u : m + " · " + u;
    }
}
