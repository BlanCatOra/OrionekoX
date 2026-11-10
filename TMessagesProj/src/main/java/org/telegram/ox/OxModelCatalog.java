package org.telegram.ox;

import android.content.Context;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.json.JSONArray;
import org.json.JSONObject;

import java.util.ArrayList;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Set;

/**
 * B-07：内置模型目录。
 *
 * <p>带 {@code generatedAt} 时间戳，超过 30 天提示更新。同步时用 id 做 diff：
 * 新目录里没有的标记 {@code deprecated}，不直接删（用户可能还在用）。
 */
public final class OxModelCatalog {

    private OxModelCatalog() {}

    private static final String PREFS = "ox_model_catalog";
    private static final String KEY_JSON = "catalog";
    /** 目录超过这个天数算过期。 */
    public static final int STALE_DAYS = 30;

    /** 一个模型条目。 */
    public static final class Entry {
        @NonNull public final String id;
        @NonNull public final String provider;
        /** 是否已被官方下线。 */
        public final boolean deprecated;

        Entry(@NonNull String id, @NonNull String provider, boolean deprecated) {
            this.id = id;
            this.provider = provider;
            this.deprecated = deprecated;
        }
    }

    /**
     * 内置目录（2026-11-11 从各官网核对）。
     *
     * <p>只放确认有效的模型名。已下线的放 {@link #DEPRECATED}。
     */
    private static final String[][] BUILTIN = {
            // DeepSeek：官方文档 api-docs.deepseek.com/guides/reasoning_model
            {"deepseek-flash", "deepseek"},
            {"deepseek-v4-pro", "deepseek"},
            // OpenAI
            {"gpt-6-sol", "openai"},
            {"gpt-6-terra", "openai"},
            // Anthropic
            {"claude-opus-5.5", "anthropic"},
            {"claude-sonnet-5.5", "anthropic"},
            // Google
            {"gemini-4-carbon", "google"},
            {"gemini-4-argon", "google"},
            // Moonshot
            {"kimi-3.1-pro", "moonshot"},
            // Zhipu
            {"glm-5.3", "zhipu"},
            // Qwen
            {"qwen-3.8-max", "qwen"},
            // MiniMax
            {"minimax-m3", "minimax"},
    };

    /**
     * 已下线模型（2026-11-11 核对）。
     *
     * <p>不删，标 deprecated——用户可能还在用，选择器里显示灰色 + 「已下线」。
     */
    private static final String[][] DEPRECATED = {
            // DeepSeek：官方明确写 "the corresponding models have been retired"
            {"deepseek-chat", "deepseek"},
            {"deepseek-reasoner", "deepseek"},
            {"deepseek-v4-flash", "deepseek"},
            {"deepseek-v4-flash-vision-exp", "deepseek"},
            // OpenAI 旧名
            {"gpt-4o", "openai"},
            {"gpt-4o-mini", "openai"},
            // Anthropic 旧名
            {"claude-sonnet-4", "anthropic"},
            {"claude-3-5-sonnet", "anthropic"},
    };

    /** 内置目录的生成时间（ISO 8601）。 */
    @NonNull
    public static String builtinGeneratedAt() {
        return "2026-11-11T00:00:00Z";
    }

    /** 全部内置条目（含 deprecated）。 */
    @NonNull
    public static List<Entry> builtin() {
        List<Entry> out = new ArrayList<>();
        for (String[] row : BUILTIN) out.add(new Entry(row[0], row[1], false));
        for (String[] row : DEPRECATED) out.add(new Entry(row[0], row[1], true));
        return out;
    }

    /** 只取有效模型名，用于选择器默认列表。 */
    @NonNull
    public static String[] activeIds() {
        List<String> out = new ArrayList<>();
        for (String[] row : BUILTIN) out.add(row[0]);
        return out.toArray(new String[0]);
    }

    /** 某个 id 是否已下线。 */
    public static boolean isDeprecated(@Nullable String id) {
        if (id == null) return false;
        for (String[] row : DEPRECATED) if (row[0].equals(id)) return true;
        return false;
    }

    /**
     * 目录是否过期（超过 {@link #STALE_DAYS} 天）。
     *
     * <p>用 {@code generatedAt} 和当前时间比。解析失败当作过期。
     */
    public static boolean isStale(@NonNull Context ctx) {
        String at = generatedAt(ctx);
        try {
            java.text.SimpleDateFormat fmt = new java.text.SimpleDateFormat(
                    "yyyy-MM-dd'T'HH:mm:ss'Z'", java.util.Locale.US);
            fmt.setTimeZone(java.util.TimeZone.getTimeZone("UTC"));
            java.util.Date then = fmt.parse(at);
            if (then == null) return true;
            long days = (System.currentTimeMillis() - then.getTime())
                    / (24L * 60 * 60 * 1000);
            return days > STALE_DAYS;
        } catch (Throwable t) {
            return true;
        }
    }

    /** 当前目录的 generatedAt。没同步过返回内置值。 */
    @NonNull
    public static String generatedAt(@NonNull Context ctx) {
        String raw = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
                .getString(KEY_JSON, null);
        if (raw == null) return builtinGeneratedAt();
        try {
            return new JSONObject(raw).optString("generatedAt", builtinGeneratedAt());
        } catch (Throwable t) {
            return builtinGeneratedAt();
        }
    }

    /**
     * 用新拉到的 id 列表同步目录。
     *
     * <p>规则（B-07）：
     * <ul>
     *   <li>新列表里有的 → active</li>
     *   <li>内置里有的但新列表没有 → 标 deprecated，不删</li>
     *   <li>用户手动加的自定义模型 → 永不自动删</li>
     * </ul>
     */
    public static void sync(@NonNull Context ctx, @NonNull List<String> fetchedIds) {
        Set<String> fresh = new LinkedHashSet<>(fetchedIds);
        List<Entry> merged = new ArrayList<>();
        // 1. 新列表里的全部 active。
        for (String id : fresh) {
            if (id == null || id.trim().isEmpty()) continue;
            merged.add(new Entry(id, providerOf(id), false));
        }
        // 2. 内置里有但新列表没有的 → deprecated。
        for (String[] row : BUILTIN) {
            if (!fresh.contains(row[0])) {
                merged.add(new Entry(row[0], row[1], true));
            }
        }
        // 3. 已 deprecated 的继续保留。
        for (String[] row : DEPRECATED) {
            boolean already = false;
            for (Entry e : merged) if (e.id.equals(row[0])) { already = true; break; }
            if (!already) merged.add(new Entry(row[0], row[1], true));
        }
        // 4. 写回。
        try {
            JSONObject root = new JSONObject();
            root.put("generatedAt", isoNow());
            JSONArray arr = new JSONArray();
            for (Entry e : merged) {
                JSONObject o = new JSONObject();
                o.put("id", e.id);
                o.put("provider", e.provider);
                o.put("deprecated", e.deprecated);
                arr.put(o);
            }
            root.put("models", arr);
            ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
                    .edit().putString(KEY_JSON, root.toString()).apply();
        } catch (Throwable ignored) {
            // 写失败不影响当前会话，下次同步再试。
        }
    }

    /** 清理已下线模型：从目录里彻底移除 deprecated 条目。 */
    public static void purgeDeprecated(@NonNull Context ctx) {
        try {
            JSONObject root = new JSONObject();
            root.put("generatedAt", isoNow());
            JSONArray arr = new JSONArray();
            for (String[] row : BUILTIN) {
                JSONObject o = new JSONObject();
                o.put("id", row[0]);
                o.put("provider", row[1]);
                o.put("deprecated", false);
                arr.put(o);
            }
            root.put("models", arr);
            ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
                    .edit().putString(KEY_JSON, root.toString()).apply();
        } catch (Throwable ignored) {
            // 同上。
        }
    }

    /** 从 id 猜 provider 前缀。 */
    @NonNull
    private static String providerOf(@NonNull String id) {
        String lower = id.toLowerCase(java.util.Locale.ROOT);
        if (lower.startsWith("deepseek")) return "deepseek";
        if (lower.startsWith("gpt") || lower.startsWith("o1") || lower.startsWith("o3")) return "openai";
        if (lower.startsWith("claude")) return "anthropic";
        if (lower.startsWith("gemini")) return "google";
        if (lower.startsWith("kimi")) return "moonshot";
        if (lower.startsWith("glm")) return "zhipu";
        if (lower.startsWith("qwen")) return "qwen";
        if (lower.startsWith("minimax")) return "minimax";
        return "custom";
    }

    @NonNull
    private static String isoNow() {
        java.text.SimpleDateFormat fmt = new java.text.SimpleDateFormat(
                "yyyy-MM-dd'T'HH:mm:ss'Z'", java.util.Locale.US);
        fmt.setTimeZone(java.util.TimeZone.getTimeZone("UTC"));
        return fmt.format(new java.util.Date());
    }
}
