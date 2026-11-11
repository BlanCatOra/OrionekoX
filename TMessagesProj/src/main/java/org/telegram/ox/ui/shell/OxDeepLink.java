package org.telegram.ox.ui.shell;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import java.util.ArrayList;
import java.util.Collections;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;

/**
 * P8-6：深度链接路由——通知点击直接进对应会话 / 消息。
 *
 * <p><b>问题</b>：原来点通知只回首页，用户还得自己找会话。
 *
 * <p><b>路由格式</b>：
 * <ul>
 *   <li>{@code orionekox://chat/<agentId>} —— 进某个 agent 的会话</li>
 *   <li>{@code orionekox://chat/<agentId>?msg=<msgId>} —— 进会话并定位到某条消息</li>
 *   <li>{@code orionekox://settings/<section>} —— 进设置某段</li>
 *   <li>{@code orionekox://terminal/<tab>} —— 进终端某个标签</li>
 * </ul>
 *
 * <p><b>为什么路由表要单独抽</b>：解析是纯字符串处理，可测；
 * 真正跳转要 Activity，测不了。
 */
public final class OxDeepLink {

    /** scheme。 */
    @NonNull
    public static final String SCHEME = "orionekox";

    /** 目标：会话。 */
    public static final String TARGET_CHAT = "chat";
    /** 目标：设置。 */
    public static final String TARGET_SETTINGS = "settings";
    /** 目标：终端。 */
    public static final String TARGET_TERMINAL = "terminal";

    /** 参数名：消息 id。 */
    @NonNull
    public static final String PARAM_MSG = "msg";

    /** 解析结果。 */
    public static final class Route {
        @NonNull public final String target;
        /** 路径段（如 agentId / section / tab）。 */
        @NonNull public final String path;
        /** 查询参数。 */
        @NonNull public final Map<String, String> params;
        /** 原始 URI。 */
        @NonNull public final String raw;

        Route(@NonNull String target, @NonNull String path,
              @NonNull Map<String, String> params, @NonNull String raw) {
            this.target = target;
            this.path = path;
            this.params = Collections.unmodifiableMap(new LinkedHashMap<>(params));
            this.raw = raw;
        }

        /** 是会话路由吗。 */
        public boolean isChat() {
            return TARGET_CHAT.equals(target);
        }

        /** 有消息定位吗。 */
        public boolean hasMessage() {
            return params.containsKey(PARAM_MSG) && !params.get(PARAM_MSG).isEmpty();
        }

        /** 消息 id；没有返回 0。 */
        public long messageId() {
            if (!hasMessage()) return 0L;
            try {
                return Long.parseLong(params.get(PARAM_MSG));
            } catch (Throwable t) {
                return 0L;
            }
        }

        @NonNull
        @Override
        public String toString() {
            return target + "/" + path
                    + (hasMessage() ? "?msg=" + messageId() : "");
        }
    }

    private OxDeepLink() {}

    /**
     * 解析 URI。
     *
     * @param uri 形如 {@code orionekox://chat/agent-1?msg=42}
     * @return 路由；非法返回 null
     */
    @Nullable
    public static Route parse(@Nullable String uri) {
        if (uri == null) return null;
        String s = uri.trim();
        if (s.isEmpty()) return null;

        // 检查 scheme
        String prefix = SCHEME + "://";
        if (!s.startsWith(prefix)) return null;
        String rest = s.substring(prefix.length());
        if (rest.isEmpty()) return null;

        // 拆查询串
        String pathPart = rest;
        Map<String, String> params = new LinkedHashMap<>();
        int q = rest.indexOf('?');
        if (q >= 0) {
            pathPart = rest.substring(0, q);
            String query = rest.substring(q + 1);
            for (String pair : query.split("&")) {
                if (pair.isEmpty()) continue;
                int eq = pair.indexOf('=');
                if (eq < 0) {
                    params.put(pair, "");
                } else {
                    params.put(pair.substring(0, eq), pair.substring(eq + 1));
                }
            }
        }

        // 拆 target / path
        int slash = pathPart.indexOf('/');
        String target;
        String path;
        if (slash < 0) {
            target = pathPart;
            path = "";
        } else {
            target = pathPart.substring(0, slash);
            path = pathPart.substring(slash + 1);
        }
        if (target.isEmpty()) return null;
        if (!isValidTarget(target)) return null;

        return new Route(target, path, params, s);
    }

    /** 目标合法吗。 */
    public static boolean isValidTarget(@Nullable String target) {
        return TARGET_CHAT.equals(target) || TARGET_SETTINGS.equals(target)
                || TARGET_TERMINAL.equals(target);
    }

    // ---------- 构造 ----------

    /** 构造会话链接。 */
    @NonNull
    public static String chatLink(@NonNull String agentId) {
        return SCHEME + "://" + TARGET_CHAT + "/" + agentId;
    }

    /** 构造会话 + 消息链接。 */
    @NonNull
    public static String chatMessageLink(@NonNull String agentId, long messageId) {
        return SCHEME + "://" + TARGET_CHAT + "/" + agentId
                + "?" + PARAM_MSG + "=" + messageId;
    }

    /** 构造设置链接。 */
    @NonNull
    public static String settingsLink(@NonNull String section) {
        return SCHEME + "://" + TARGET_SETTINGS + "/" + section;
    }

    /** 构造终端链接。 */
    @NonNull
    public static String terminalLink(@NonNull String tab) {
        return SCHEME + "://" + TARGET_TERMINAL + "/" + tab;
    }

    // ---------- 通知 → 路由 ----------

    /**
     * 从通知参数推路由。
     *
     * <p>P8-6：通知点击 → 直接进对应会话 / 消息。
     *
     * @param agentId   会话 id
     * @param messageId 消息 id（0 = 不定位）
     * @return 路由 URI
     */
    @NonNull
    public static String routeForNotification(@Nullable String agentId, long messageId) {
        if (agentId == null || agentId.isEmpty()) {
            // 没会话 id → 回首页
            return SCHEME + "://" + TARGET_CHAT + "/";
        }
        if (messageId > 0) {
            return chatMessageLink(agentId, messageId);
        }
        return chatLink(agentId);
    }

    /** 全部目标。 */
    @NonNull
    public static List<String> targets() {
        return java.util.Arrays.asList(TARGET_CHAT, TARGET_SETTINGS, TARGET_TERMINAL);
    }

    /** 说明文案。 */
    @NonNull
    public static String noticeText() {
        return String.format(Locale.US,
                "深度链接：%s://chat/<agentId>?msg=<msgId> 直接进会话并定位消息；"
                        + "%s://settings/<section> 进设置；%s://terminal/<tab> 进终端。"
                        + "点通知不再回首页。",
                SCHEME, SCHEME, SCHEME);
    }

    /** 空列表（测试辅助）。 */
    @NonNull
    static List<String> emptyList() {
        return new ArrayList<>();
    }
}
