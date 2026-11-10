package org.telegram.ox.ui.chat;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.json.JSONObject;

/**
 * Harness 工具事件的持久化形状（F05.4）。
 *
 * <p>一条 {@code harness_event} 落盘时写成什么，全部在这里决定：
 * <ul>
 *   <li>正文前缀：{@code tool_call} → ↗，{@code is_error} → ✗，其余 → ↳</li>
 *   <li>标题：优先 {@code name}，没有就用 {@code type}</li>
 *   <li>body：{@code tool_call} 取 arguments，{@code tool_result} 取 content，
 *       其余取整个 event 的缩进 JSON</li>
 *   <li>payload：{@code {t,b,e,harness_event}} —— {@code harness_event} 原样保留，
 *       不裁剪不改写，回放时才能拿到真实事件</li>
 * </ul>
 *
 * <p>抽成纯函数是因为 {@link OxChatSession} 依赖 Handler/Looper，纯 JVM
 * 测不了；而「事件变成哪一行」本身不依赖 Android。
 */
public final class OxHarnessEventRow {
    private OxHarnessEventRow() { }

    /** 正文前缀。 */
    @NonNull
    public static String mark(@NonNull String type, boolean failed) {
        if ("tool_call".equals(type)) return "↗";
        if (failed) return "✗";
        return "↳";
    }

    /** 标题：优先 name，没有就用 type。 */
    @NonNull
    public static String title(@NonNull JSONObject event) {
        String type = event.optString("type", "");
        String name = event.optString("name", "");
        return name.isEmpty() ? type : name;
    }

    /** body：按事件类型取不同字段。 */
    @NonNull
    public static String body(@NonNull JSONObject event) {
        String type = event.optString("type", "");
        if ("tool_call".equals(type)) return event.optString("arguments", "");
        if ("tool_result".equals(type)) return event.optString("content", "");
        return event.toString();
    }

    /** 落盘的正文行（带前缀和标题）。 */
    @NonNull
    public static String line(@NonNull JSONObject event) {
        String type = event.optString("type", "");
        boolean failed = event.optBoolean("is_error", false);
        return mark(type, failed) + " tool_calling · " + title(event);
    }

    /** 落盘的 payload：harness_event 原样保留。 */
    @NonNull
    public static String payload(@NonNull JSONObject event) {
        try {
            JSONObject out = new JSONObject();
            out.put("t", title(event));
            out.put("b", body(event));
            out.put("e", event.optBoolean("is_error", false));
            out.put("harness_event", event);
            return out.toString();
        } catch (Exception impossible) {
            throw new IllegalStateException(impossible);
        }
    }

    /** 这条事件是否算失败（is_error）。 */
    public static boolean failed(@NonNull JSONObject event) {
        return event.optBoolean("is_error", false);
    }

    /** 事件类型。 */
    @NonNull
    public static String type(@NonNull JSONObject event) {
        return event.optString("type", "");
    }
}
