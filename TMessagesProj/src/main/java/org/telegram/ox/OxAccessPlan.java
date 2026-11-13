package org.telegram.ox;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.Collections;
import java.util.List;
import java.util.Locale;

/**
 * M3.8 / M3.10：接入方式的唯一事实源。
 *
 * <p>原来接入方式散在三个地方：引导页写死 3 个字符串、{@code OxAgentConfig} 直接枚举
 * {@link OxHarnessAdapter#ids()}（13 项，含一个没有传输层的 {@code device} 空桩）、
 * 聊天运行时再各自判断。于是出现两类真实问题：
 *
 * <ul>
 *   <li>能选到的选项里混着没有执行路径的项（空入口）；</li>
 *   <li>选「容器中运行」或「局域网」后，页面仍然摆着「API 直连用」的 Base URL 与
 *       API Key，并在保存时无条件要求 Key——把容器的配置路径变成了 API 路径。</li>
 * </ul>
 *
 * <p>本类只描述「有哪些接入方式、每个需要什么字段、什么时候不能选」，不碰界面。
 * 引导页与 Agent 配置页共用它，所以两处的标签、必填判断和校验结果不会再分叉。
 */
public final class OxAccessPlan {

    /** 三种面向普通用户的接入方式。 */
    public static final String GROUP_CORE = "core";
    /** 已打通传输层的 CLI/Harness 桥接方式（{@link OxHarnessTransport#supports(String)} 为准）。 */
    public static final String GROUP_BRIDGE = "bridge";

    /** 没有执行路径、只保留常量用于读取旧配置的接入方式。 */
    private static final List<String> NO_TRANSPORT = Collections.singletonList(OxHarnessAdapter.DEVICE);

    /** 桥接顺序按用户可见的常见程度排，不按常量声明顺序。 */
    private static final List<String> BRIDGE_ORDER = Arrays.asList(
            OxHarnessAdapter.CLAUDE,
            OxHarnessAdapter.OPENCODE,
            OxHarnessAdapter.COMMANDCODE,
            OxHarnessAdapter.DSH,
            OxHarnessAdapter.OPENCLAW,
            OxHarnessAdapter.HERMES,
            OxHarnessAdapter.CODEBUDDY,
            OxHarnessAdapter.PI,
            OxHarnessAdapter.GENERIC);

    /** 一种接入方式的可展示元数据。 */
    public static final class Entry {
        @NonNull public final String id;
        @NonNull public final String label;
        @NonNull public final String note;
        @NonNull public final String group;
        /** 该方式是否需要 API Key（只有 API Key 直连需要）。 */
        public final boolean requiresApiKey;
        /** 该方式是否需要单独填地址（局域网 / 桥接）。 */
        public final boolean requiresEndpoint;

        Entry(@NonNull String id, @NonNull String label, @NonNull String note,
              @NonNull String group, boolean requiresApiKey, boolean requiresEndpoint) {
            this.id = id;
            this.label = label;
            this.note = note;
            this.group = group;
            this.requiresApiKey = requiresApiKey;
            this.requiresEndpoint = requiresEndpoint;
        }

        @Override @NonNull public String toString() {
            return label;
        }
    }

    private static final List<Entry> CORE = Collections.unmodifiableList(Arrays.asList(
            new Entry(OxHarnessAdapter.API, "API Key",
                    "OpenAI 兼容服务（默认 DeepSeek），填 Base URL、Key 与模型",
                    GROUP_CORE, true, true),
            new Entry(OxHarnessAdapter.OXLINUX, "OxLinux 容器",
                    "本机容器内跑 OxLinux，由容器里的 Harness 接管上下文",
                    GROUP_CORE, false, false),
            new Entry(OxHarnessAdapter.LAN, "局域网服务",
                    "同一网络里的 Ollama / LM Studio / vLLM，填内网地址",
                    GROUP_CORE, false, true)));

    private static final List<Entry> BRIDGE;

    static {
        List<Entry> bridge = new ArrayList<>();
        for (String id : BRIDGE_ORDER) {
            if (!OxHarnessTransport.supports(id)) continue;
            bridge.add(new Entry(id, OxHarnessAdapter.label(id),
                    "桥接这一 CLI 的会话，地址填 Harness bridge 端点",
                    GROUP_BRIDGE, false, true));
        }
        BRIDGE = Collections.unmodifiableList(bridge);
    }

    private OxAccessPlan() {}

    /** 三种主线接入方式（引导页只展示这三项）。 */
    @NonNull public static List<Entry> coreEntries() {
        return CORE;
    }

    /** 已打通的桥接方式（Agent 配置页的二级列表）。 */
    @NonNull public static List<Entry> bridgeEntries() {
        return BRIDGE;
    }

    /**
     * 配置页可选的全部接入方式：只有三种。
     *
     * <p>桥接 CLI 不再作为独立入口出现——它属于「局域网服务」里的协议选项
     * （OpenAI 兼容 HTTP / Ox Harness 桥接），见 {@code OxOnboardingOxView} 与
     * Agent 配置页的协议行。旧配置里的 claude/opencode 等值仍能读出来，
     * 但不再提供选择入口。
     */
    @NonNull public static List<Entry> pickerEntries() {
        return CORE;
    }

    /** 真实可用：有执行路径，或者本来就由运行时接管（api/oxlinux/lan）。 */
    public static boolean isAvailable(@Nullable String id) {
        if (id == null || id.trim().isEmpty()) return true; // 空 = api 默认
        String key = id.trim();
        if (NO_TRANSPORT.contains(key)) return false;
        if (OxHarnessAdapter.API.equals(key)
                || OxHarnessAdapter.OXLINUX.equals(key)
                || OxHarnessAdapter.LAN.equals(key)) {
            return true;
        }
        return OxHarnessTransport.supports(key);
    }

    /** 不可选的原因；可选时返回空串。 */
    @NonNull public static String unavailableReason(@Nullable String id) {
        if (id != null && NO_TRANSPORT.contains(id.trim())) {
            return "需要设备传输层，当前版本没有打通，因此不再作为可选接入口";
        }
        return "";
    }

    public static boolean isCore(@Nullable String id) {
        String key = normalize(id);
        for (Entry e : CORE) if (e.id.equals(key)) return true;
        return false;
    }

    /**
     * 旧配置里还保留的 CLI 桥接方式（claude / opencode / commandcode / dsh /
     * openclaw / hermes / codebuddy / pi）：能用，但不再作为接入入口提供。
     *
     * <p>{@code generic}（Ox Harness 桥接）不算旧值——它是局域网服务的第二种协议。
     */
    public static boolean isLegacyBridge(@Nullable String id) {
        String key = normalize(id);
        if (isCore(key) || OxHarnessAdapter.GENERIC.equals(key)) return false;
        return OxHarnessTransport.supports(key);
    }

    public static boolean isBridge(@Nullable String id) {
        String key = normalize(id);
        for (Entry e : BRIDGE) if (e.id.equals(key)) return true;
        return false;
    }

    @Nullable
    public static Entry entryOf(@Nullable String id) {
        String key = normalize(id);
        for (Entry e : CORE) if (e.id.equals(key)) return e;
        for (Entry e : BRIDGE) if (e.id.equals(key)) return e;
        return null;
    }

    @NonNull
    public static String labelOf(@Nullable String id) {
        Entry e = entryOf(id);
        return e == null ? OxHarnessAdapter.label(normalize(id)) : e.label;
    }

    /** 空值按 API Key 直连处理，与 {@link OxHarnessAdapter#isLocalApi(OxAgent)} 一致。 */
    @NonNull
    public static String normalize(@Nullable String id) {
        if (id == null || id.trim().isEmpty()) return OxHarnessAdapter.API;
        return id.trim().toLowerCase(Locale.ROOT);
    }

    // ------------------------------------------------------------------
    // 字段显隐：容器与局域网路径绝不再展示/索要 API 直连字段
    // ------------------------------------------------------------------

    public static boolean showsApiFields(@Nullable String id) {
        return OxHarnessAdapter.API.equals(normalize(id));
    }

    public static boolean showsContainerFields(@Nullable String id) {
        return OxHarnessAdapter.OXLINUX.equals(normalize(id));
    }

    /** 局域网服务包含两种协议：OpenAI 兼容（{@code lan}）与 Ox Harness 桥接（{@code generic}）。 */
    public static boolean showsLanFields(@Nullable String id) {
        String key = normalize(id);
        return OxHarnessAdapter.LAN.equals(key) || OxHarnessAdapter.GENERIC.equals(key);
    }

    /** 该接入方式必须填写的字段名（用于页面上的「还需要填 X」提示与保存前校验）。 */
    @NonNull
    public static List<String> requiredFields(@Nullable String id) {
        String key = normalize(id);
        if (OxHarnessAdapter.API.equals(key)) {
            return Arrays.asList("Base URL", "API Key");
        }
        if (OxHarnessAdapter.LAN.equals(key) || OxHarnessAdapter.GENERIC.equals(key)) {
            return Collections.singletonList("内网地址");
        }
        if (OxHarnessAdapter.OXLINUX.equals(key)) {
            return Collections.emptyList();
        }
        return isBridge(id) ? Collections.singletonList("Bridge 地址") : Collections.emptyList();
    }

    // ------------------------------------------------------------------
    // 校验：三处入口共用同一套判定，错误文案也一致
    // ------------------------------------------------------------------

    /**
     * API Key 直连校验。
     *
     * @return 空串表示通过；否则是可直接展示的中文原因。
     */
    @NonNull
    public static String validateApi(@Nullable String baseUrl, @Nullable String apiKey) {
        String base = trim(baseUrl);
        if (base.isEmpty()) return "请填写 Base URL";
        String urlError = endpointError(base);
        if (!urlError.isEmpty()) return "Base URL " + urlError;
        if (trim(apiKey).isEmpty()) return "请填写 API Key";
        return "";
    }

    /**
     * 编辑已有 Agent 时的 API 校验：允许「清空配置」，但不允许半截配置。
     *
     * <p>为什么和 {@link #validateApi} 不同：引导页是首次接入，必须填完才能继续；
     * Agent 编辑页则允许用户把配置清空（回退成未配置状态）。但「填了 Base URL
     * 却没有 Key」这种半截状态要拦住，否则下一次请求必然 401。
     */
    @NonNull
    public static String validateApiForEdit(@Nullable String baseUrl, @Nullable String apiKey) {
        String base = trim(baseUrl);
        String key = trim(apiKey);
        if (base.isEmpty() && key.isEmpty()) return "";
        String urlError = endpointError(base);
        if (!urlError.isEmpty()) return "Base URL " + urlError;
        if (key.isEmpty()) return "请填写 API Key（或把 Base URL 一起清空以取消配置）";
        return "";
    }

    /** 局域网校验：地址必填，Token 可选（多数本地服务不鉴权）。 */
    @NonNull
    public static String validateLan(@Nullable String endpoint) {
        String url = trim(endpoint);
        if (url.isEmpty()) return "请填写内网地址";
        return endpointError(url);
    }

    /**
     * 桥接校验：HTTP 传输要带 http(s)://；SSH / ACP 允许 host:port。
     *
     * @param transportKey {@code ""}/{@code "http"}/{@code "acp"}/{@code "ssh"}
     */
    @NonNull
    public static String validateBridge(@Nullable String endpoint, @Nullable String transportKey) {
        String url = trim(endpoint);
        if (url.isEmpty()) return "请填写 Bridge 地址";
        String t = trim(transportKey).toLowerCase(Locale.ROOT);
        if ("ssh".equals(t) || "acp".equals(t)) {
            return url.contains(" ") ? "地址里不能有空格" : "";
        }
        return endpointError(url);
    }

    /** 只做能真判对的一件事：scheme 与 host 是否成立，不猜 URL 是否可达。 */
    @NonNull
    public static String endpointError(@Nullable String url) {
        String u = trim(url);
        if (u.isEmpty()) return "地址为空";
        if (u.contains(" ")) return "地址里不能有空格";
        String lower = u.toLowerCase(Locale.ROOT);
        if (!lower.startsWith("http://") && !lower.startsWith("https://")) {
            return "要以 http:// 或 https:// 开头";
        }
        String rest = u.substring(lower.startsWith("https://") ? 8 : 7);
        int slash = rest.indexOf('/');
        String host = slash >= 0 ? rest.substring(0, slash) : rest;
        if (host.isEmpty()) return "缺少主机名";
        if (host.startsWith(":")) return "缺少主机名";
        return "";
    }

    @NonNull
    private static String join(@NonNull List<String> parts) {
        StringBuilder sb = new StringBuilder();
        for (int i = 0; i < parts.size(); i++) {
            if (i > 0) sb.append("、");
            sb.append(parts.get(i));
        }
        return sb.toString();
    }

    @NonNull
    private static String trim(@Nullable String s) {
        return s == null ? "" : s.trim();
    }
}
