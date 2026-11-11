package org.telegram.ox.perf;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.json.JSONObject;

import java.util.ArrayList;
import java.util.Collections;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;

/**
 * P7-2：性能档位——四档默认值 + 每项可单独调 + 自定义档位。
 *
 * <p><b>四档</b>：
 * <ol>
 *   <li>{@code saver} 省电</li>
 *   <li>{@code balanced} 均衡（默认）</li>
 *   <li>{@code performance} 性能</li>
 *   <li>{@code extreme} 极限</li>
 * </ol>
 *
 * <p><b>六项可调</b>（P7-2 明确）：
 * <ul>
 *   <li>保留轮数（{@code keepTurns}）</li>
 *   <li>上下文窗口（{@code contextWindow}）</li>
 *   <li>终端 CPU / 内存 / 并发（{@code terminalCpuPercent} / {@code terminalMemMb} / {@code terminalConcurrency}）</li>
 *   <li>向量 Top-K（{@code vectorTopK}）</li>
 *   <li>Dreaming 档位（{@code dreamingTier}）</li>
 * </ul>
 *
 * <p><b>四档默认值的依据</b>：
 * <ul>
 *   <li><b>省电</b>：给「前台有别的应用在跑」的场景。保留 10 轮够一轮对话，
 *       上下文 4k 够一次问答，终端 1 并发不抢 CPU。</li>
 *   <li><b>均衡</b>：默认。保留 30 轮、上下文 16k、终端 2 并发——
 *       这是「日常聊天不卡、后台还能干点活」的平衡点。</li>
 *   <li><b>性能</b>：保留 60 轮、上下文 64k、终端 4 并发。适合长对话和终端重活。</li>
 *   <li><b>极限</b>：保留 200 轮、上下文 200k、终端 8 并发。会明显耗电发热，
 *       只在插电时建议用。</li>
 * </ul>
 *
 * <p><b>每项可单独调</b>（P7-2 验收）：改一项不影响其他项——每个字段独立，
 * 没有联动计算。
 */
public final class OxPerformanceProfile {

    /** 档位：省电。 */
    public static final String TIER_SAVER = "saver";
    /** 档位：均衡（默认）。 */
    public static final String TIER_BALANCED = "balanced";
    /** 档位：性能。 */
    public static final String TIER_PERFORMANCE = "performance";
    /** 档位：极限。 */
    public static final String TIER_EXTREME = "extreme";

    /** 四档固定顺序。 */
    @NonNull
    public static final List<String> TIERS = Collections.unmodifiableList(
            java.util.Arrays.asList(TIER_SAVER, TIER_BALANCED,
                    TIER_PERFORMANCE, TIER_EXTREME));

    /** 默认档位。 */
    @NonNull
    public static final String DEFAULT_TIER = TIER_BALANCED;

    // ---------- 六项字段 ----------

    /** 保留轮数。 */
    public int keepTurns;
    /** 上下文窗口（token）。 */
    public int contextWindow;
    /** 终端 CPU 上限（百分比）。 */
    public int terminalCpuPercent;
    /** 终端内存上限（MB）。 */
    public int terminalMemMb;
    /** 终端并发数。 */
    public int terminalConcurrency;
    /** 向量 Top-K。 */
    public int vectorTopK;
    /** Dreaming 档位（low / mid / high）。 */
    @NonNull public String dreamingTier = "mid";

    /** 档位名（四档之一，或自定义 id）。 */
    @NonNull public String tier = DEFAULT_TIER;
    /** 自定义档位的显示名；内置档位为空。 */
    @NonNull public String customName = "";
    /** 是自定义档位吗。 */
    public boolean custom;

    public OxPerformanceProfile() {}

    // ---------- 四档默认值 ----------

    /**
     * 按档位取默认值。
     *
     * <p>四档的数值依据见类注释。
     */
    @NonNull
    public static OxPerformanceProfile forTier(@Nullable String tier) {
        String t = tier == null ? DEFAULT_TIER
                : tier.trim().toLowerCase(Locale.US);
        OxPerformanceProfile p = new OxPerformanceProfile();
        p.tier = TIERS.contains(t) ? t : DEFAULT_TIER;
        switch (p.tier) {
            case TIER_SAVER:
                p.keepTurns = 10;
                p.contextWindow = 4096;
                p.terminalCpuPercent = 25;
                p.terminalMemMb = 128;
                p.terminalConcurrency = 1;
                p.vectorTopK = 3;
                p.dreamingTier = "low";
                break;
            case TIER_PERFORMANCE:
                p.keepTurns = 60;
                p.contextWindow = 65536;
                p.terminalCpuPercent = 75;
                p.terminalMemMb = 512;
                p.terminalConcurrency = 4;
                p.vectorTopK = 10;
                p.dreamingTier = "high";
                break;
            case TIER_EXTREME:
                p.keepTurns = 200;
                p.contextWindow = 200000;
                p.terminalCpuPercent = 100;
                p.terminalMemMb = 1024;
                p.terminalConcurrency = 8;
                p.vectorTopK = 20;
                p.dreamingTier = "high";
                break;
            case TIER_BALANCED:
            default:
                p.keepTurns = 30;
                p.contextWindow = 16384;
                p.terminalCpuPercent = 50;
                p.terminalMemMb = 256;
                p.terminalConcurrency = 2;
                p.vectorTopK = 5;
                p.dreamingTier = "mid";
                break;
        }
        return p;
    }

    /** 默认档位（均衡）。 */
    @NonNull
    public static OxPerformanceProfile defaults() {
        return forTier(DEFAULT_TIER);
    }

    // ---------- 每项可单独调 ----------

    /**
     * 改一项，返回新实例。
     *
     * <p>P7-2 验收：改一项不影响其他项。这里用不可变风格——
     * 返回副本，原件不动。
     */
    @NonNull
    public OxPerformanceProfile withKeepTurns(int v) {
        OxPerformanceProfile p = copy();
        p.keepTurns = clamp(v, 1, 1000);
        return p;
    }

    @NonNull
    public OxPerformanceProfile withContextWindow(int v) {
        OxPerformanceProfile p = copy();
        p.contextWindow = clamp(v, 1024, 2_000_000);
        return p;
    }

    @NonNull
    public OxPerformanceProfile withTerminalCpuPercent(int v) {
        OxPerformanceProfile p = copy();
        p.terminalCpuPercent = clamp(v, 5, 100);
        return p;
    }

    @NonNull
    public OxPerformanceProfile withTerminalMemMb(int v) {
        OxPerformanceProfile p = copy();
        p.terminalMemMb = clamp(v, 32, 8192);
        return p;
    }

    @NonNull
    public OxPerformanceProfile withTerminalConcurrency(int v) {
        OxPerformanceProfile p = copy();
        p.terminalConcurrency = clamp(v, 1, 32);
        return p;
    }

    @NonNull
    public OxPerformanceProfile withVectorTopK(int v) {
        OxPerformanceProfile p = copy();
        p.vectorTopK = clamp(v, 1, 100);
        return p;
    }

    @NonNull
    public OxPerformanceProfile withDreamingTier(@Nullable String v) {
        OxPerformanceProfile p = copy();
        p.dreamingTier = isValidDreamingTier(v) ? v.trim().toLowerCase(Locale.US) : "mid";
        return p;
    }

    /** 夹取。 */
    private static int clamp(int v, int min, int max) {
        return Math.max(min, Math.min(max, v));
    }

    /** Dreaming 档位合法吗。 */
    public static boolean isValidDreamingTier(@Nullable String t) {
        if (t == null) return false;
        String s = t.trim().toLowerCase(Locale.US);
        return "low".equals(s) || "mid".equals(s) || "high".equals(s);
    }

    // ---------- 自定义档位 ----------

    /**
     * 从现有档位派生一个自定义档位。
     *
     * <p>P7-2：自定义档位——新建、命名、保存、导入导出。
     *
     * @param baseTier 基于哪一档
     * @param name     显示名
     * @param id       自定义 id（用于保存和引用）
     */
    @NonNull
    public static OxPerformanceProfile custom(@Nullable String baseTier,
                                              @NonNull String name,
                                              @NonNull String id) {
        OxPerformanceProfile p = forTier(baseTier);
        p.custom = true;
        p.customName = name;
        p.tier = id;
        return p;
    }

    /** 复制。 */
    @NonNull
    public OxPerformanceProfile copy() {
        OxPerformanceProfile p = new OxPerformanceProfile();
        p.keepTurns = keepTurns;
        p.contextWindow = contextWindow;
        p.terminalCpuPercent = terminalCpuPercent;
        p.terminalMemMb = terminalMemMb;
        p.terminalConcurrency = terminalConcurrency;
        p.vectorTopK = vectorTopK;
        p.dreamingTier = dreamingTier;
        p.tier = tier;
        p.customName = customName;
        p.custom = custom;
        return p;
    }

    // ---------- 校验 ----------

    /**
     * 校验。
     *
     * @return 错误信息；null 表示通过
     */
    @Nullable
    public String validate() {
        if (tier.trim().isEmpty()) return "tier 不能为空";
        if (custom && customName.trim().isEmpty()) return "自定义档位必须有名字";
        if (keepTurns < 1) return "keepTurns 必须 ≥ 1";
        if (contextWindow < 1024) return "contextWindow 必须 ≥ 1024";
        if (terminalCpuPercent < 5 || terminalCpuPercent > 100) {
            return "terminalCpuPercent 应在 5-100";
        }
        if (terminalMemMb < 32) return "terminalMemMb 必须 ≥ 32";
        if (terminalConcurrency < 1) return "terminalConcurrency 必须 ≥ 1";
        if (vectorTopK < 1) return "vectorTopK 必须 ≥ 1";
        if (!isValidDreamingTier(dreamingTier)) {
            return "dreamingTier 非法：" + dreamingTier;
        }
        return null;
    }

    /** 是内置档位吗。 */
    public boolean isBuiltin() {
        return !custom && TIERS.contains(tier);
    }

    // ---------- JSON 导入导出 ----------

    @NonNull
    public JSONObject toJson() {
        JSONObject o = new JSONObject();
        try {
            o.put("tier", tier);
            o.put("custom", custom);
            o.put("custom_name", customName);
            o.put("keep_turns", keepTurns);
            o.put("context_window", contextWindow);
            o.put("terminal_cpu_percent", terminalCpuPercent);
            o.put("terminal_mem_mb", terminalMemMb);
            o.put("terminal_concurrency", terminalConcurrency);
            o.put("vector_top_k", vectorTopK);
            o.put("dreaming_tier", dreamingTier);
        } catch (Exception ignored) {
            // key 都是常量
        }
        return o;
    }

    @Nullable
    public static OxPerformanceProfile fromJson(@Nullable JSONObject o) {
        if (o == null) return null;
        try {
            OxPerformanceProfile p = new OxPerformanceProfile();
            p.tier = o.optString("tier", DEFAULT_TIER);
            p.custom = o.optBoolean("custom", false);
            p.customName = o.optString("custom_name", "");
            p.keepTurns = o.optInt("keep_turns", 30);
            p.contextWindow = o.optInt("context_window", 16384);
            p.terminalCpuPercent = o.optInt("terminal_cpu_percent", 50);
            p.terminalMemMb = o.optInt("terminal_mem_mb", 256);
            p.terminalConcurrency = o.optInt("terminal_concurrency", 2);
            p.vectorTopK = o.optInt("vector_top_k", 5);
            p.dreamingTier = o.optString("dreaming_tier", "mid");
            return p;
        } catch (Throwable t) {
            return null;
        }
    }

    @NonNull
    public String toJsonString() {
        try {
            return toJson().toString(2);
        } catch (Throwable t) {
            return toJson().toString();
        }
    }

    @Nullable
    public static OxPerformanceProfile fromJsonString(@Nullable String json) {
        if (json == null || json.trim().isEmpty()) return null;
        try {
            return fromJson(new JSONObject(json));
        } catch (Throwable t) {
            return null;
        }
    }

    /** 内容相等吗（比 JSON）。 */
    public boolean contentEquals(@Nullable OxPerformanceProfile other) {
        if (other == null) return false;
        return toJson().toString().equals(other.toJson().toString());
    }

    // ---------- 档位表（给 UI 显示）----------

    /** 一行档位说明。 */
    public static final class TierRow {
        @NonNull public final String tier;
        @NonNull public final String label;
        public final int keepTurns;
        public final int contextWindow;
        public final int terminalCpuPercent;
        public final int terminalMemMb;
        public final int terminalConcurrency;
        public final int vectorTopK;
        @NonNull public final String dreamingTier;

        TierRow(@NonNull String tier, @NonNull String label, int keepTurns,
                int contextWindow, int cpu, int mem, int conc, int topK,
                @NonNull String dreaming) {
            this.tier = tier;
            this.label = label;
            this.keepTurns = keepTurns;
            this.contextWindow = contextWindow;
            this.terminalCpuPercent = cpu;
            this.terminalMemMb = mem;
            this.terminalConcurrency = conc;
            this.vectorTopK = topK;
            this.dreamingTier = dreaming;
        }
    }

    /** 四档表。 */
    @NonNull
    public static TierRow[] tierTable() {
        TierRow[] out = new TierRow[TIERS.size()];
        for (int i = 0; i < TIERS.size(); i++) {
            OxPerformanceProfile p = forTier(TIERS.get(i));
            out[i] = new TierRow(p.tier, tierLabel(p.tier), p.keepTurns,
                    p.contextWindow, p.terminalCpuPercent, p.terminalMemMb,
                    p.terminalConcurrency, p.vectorTopK, p.dreamingTier);
        }
        return out;
    }

    /** 档位中文名。 */
    @NonNull
    public static String tierLabel(@Nullable String tier) {
        if (tier == null) return "";
        switch (tier) {
            case TIER_SAVER: return "省电";
            case TIER_BALANCED: return "均衡";
            case TIER_PERFORMANCE: return "性能";
            case TIER_EXTREME: return "极限";
            default: return tier;
        }
    }

    /** 四档表的文本形式。 */
    @NonNull
    public static String tierTableText() {
        StringBuilder sb = new StringBuilder();
        sb.append("档位  保留轮数  上下文    终端CPU  终端内存  并发  向量TopK  Dreaming\n");
        sb.append("----  --------  --------  -------  --------  ----  --------  --------\n");
        for (TierRow r : tierTable()) {
            sb.append(String.format(Locale.US,
                    "%-4s  %-8d  %-8d  %-7d  %-8d  %-4d  %-8d  %s",
                    r.label, r.keepTurns, r.contextWindow, r.terminalCpuPercent,
                    r.terminalMemMb, r.terminalConcurrency, r.vectorTopK,
                    r.dreamingTier));
            sb.append('\n');
        }
        return sb.toString();
    }

    /** 摘要（日志用）。 */
    @NonNull
    public String summary() {
        return (custom ? customName + "(" + tier + ")" : tierLabel(tier))
                + "：轮数 " + keepTurns + " / 上下文 " + contextWindow
                + " / 终端 " + terminalCpuPercent + "% " + terminalMemMb + "MB "
                + terminalConcurrency + "并发 / TopK " + vectorTopK
                + " / Dreaming " + dreamingTier;
    }

    // ---------- 按会话覆盖 ----------

    /**
     * 会话级覆盖表。
     *
     * <p>P7-2：按会话覆盖——某个会话可以有自己的档位，
     * 不影响全局。
     */
    public static final class Overrides {
        @NonNull private final Map<String, OxPerformanceProfile> bySession =
                new LinkedHashMap<>();
        /** 全局档位。 */
        @NonNull private OxPerformanceProfile global = defaults();

        /** 设全局档位。 */
        public void setGlobal(@NonNull OxPerformanceProfile p) {
            global = p.copy();
        }

        /** 取全局档位。 */
        @NonNull
        public OxPerformanceProfile global() {
            return global;
        }

        /** 给某个会话设覆盖。 */
        public void set(@NonNull String sessionId, @NonNull OxPerformanceProfile p) {
            bySession.put(sessionId, p.copy());
        }

        /** 取某个会话的档位（有覆盖用覆盖，没有用全局）。 */
        @NonNull
        public OxPerformanceProfile forSession(@Nullable String sessionId) {
            if (sessionId == null) return global;
            OxPerformanceProfile p = bySession.get(sessionId);
            return p != null ? p : global;
        }

        /** 某个会话有覆盖吗。 */
        public boolean hasOverride(@NonNull String sessionId) {
            return bySession.containsKey(sessionId);
        }

        /** 清掉某个会话的覆盖。 */
        public boolean clear(@NonNull String sessionId) {
            return bySession.remove(sessionId) != null;
        }

        /** 覆盖数。 */
        public int overrideCount() {
            return bySession.size();
        }

        /** 全部覆盖（只读）。 */
        @NonNull
        public Map<String, OxPerformanceProfile> all() {
            return Collections.unmodifiableMap(new LinkedHashMap<>(bySession));
        }

        @NonNull
        public JSONObject toJson() {
            JSONObject o = new JSONObject();
            try {
                o.put("global", global.toJson());
                JSONObject ov = new JSONObject();
                for (Map.Entry<String, OxPerformanceProfile> e : bySession.entrySet()) {
                    ov.put(e.getKey(), e.getValue().toJson());
                }
                o.put("overrides", ov);
            } catch (Exception ignored) {
                // key 都是常量
            }
            return o;
        }

        @NonNull
        public static Overrides fromJson(@Nullable JSONObject o) {
            Overrides ov = new Overrides();
            if (o == null) return ov;
            OxPerformanceProfile g = OxPerformanceProfile.fromJson(
                    o.optJSONObject("global"));
            if (g != null) ov.setGlobal(g);
            JSONObject map = o.optJSONObject("overrides");
            if (map != null) {
                java.util.Iterator<String> it = map.keys();
                while (it.hasNext()) {
                    String k = it.next();
                    OxPerformanceProfile p = OxPerformanceProfile.fromJson(
                            map.optJSONObject(k));
                    if (p != null) ov.set(k, p);
                }
            }
            return ov;
        }
    }

    /** 新建覆盖表。 */
    @NonNull
    public static Overrides newOverrides() {
        return new Overrides();
    }

    /** 全部档位 id。 */
    @NonNull
    public static List<String> tiers() {
        return TIERS;
    }

    /** 档位合法吗。 */
    public static boolean isValidTier(@Nullable String tier) {
        return tier != null && TIERS.contains(tier.trim().toLowerCase(Locale.US));
    }

    /** 空列表（测试辅助）。 */
    @NonNull
    static List<String> emptyList() {
        return new ArrayList<>();
    }
}
