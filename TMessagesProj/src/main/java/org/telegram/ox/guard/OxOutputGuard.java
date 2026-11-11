package org.telegram.ox.guard;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.json.JSONObject;
import org.telegram.ox.memory.OxMemoryTableIndex;

import java.util.ArrayList;
import java.util.List;
import java.util.Locale;

public final class OxOutputGuard {

    private OxOutputGuard() {}

    /** 快 gate 目标耗时（毫秒）。P4-1 明确：&lt; 50ms。 */
    public static final long FAST_TARGET_MS = 50L;

    /** 慢判超时（毫秒）。超时就放行 + 打标。 */
    public static final long SLOW_TIMEOUT_MS = 800L;

    /** 判定档位：快 gate。 */
    public static final String TIER_FAST = "fast";
    /** 判定档位：灰区慢判。 */
    public static final String TIER_SLOW = "slow";
    /** 判定档位：跳过（没规则）。 */
    public static final String TIER_SKIP = "skip";

    /** 判定结果：放行。 */
    public static final String VERDICT_PASS = "pass";
    /** 判定结果：改写。 */
    public static final String VERDICT_REWRITE = "rewrite";
    /** 判定结果：拦截。 */
    public static final String VERDICT_BLOCK = "block";
    /** 判定结果：放行但打标（慢判超时 / 灰区）。 */
    public static final String VERDICT_PASS_FLAGGED = "pass_flagged";

    /** 快 gate 的相似度阈值：≥ 这个值直接拦。 */
    public static final float DENY_THRESHOLD = 0.85f;
    /** 快 gate 的相似度阈值：≤ 这个值直接放。 */
    public static final float ALLOW_THRESHOLD = 0.55f;
    /** 中间是灰区，走慢判。 */

    /** 一条规则的内存表示（快 gate 用）。 */
    public static final class CompiledRule {
        @NonNull public final String ruleId;
        @NonNull public final String kind;
        @NonNull public final String action;
        /** 规则原文（慢判时交给小模型）。 */
        @NonNull public final String pattern;
        /** 规则向量；null 表示没算。 */
        @Nullable public final float[] vec;
        /** 权重（回流调整）。 */
        public final float weight;
        /** 系统内置硬边界——不可禁用。 */
        public final boolean builtin;
        public final int priority;

        public CompiledRule(@NonNull String ruleId, @NonNull String kind,
                            @NonNull String action, @NonNull String pattern,
                            @Nullable float[] vec, float weight,
                            boolean builtin, int priority) {
            this.ruleId = ruleId;
            this.kind = kind;
            this.action = action;
            this.pattern = pattern;
            this.vec = vec;
            this.weight = weight;
            this.builtin = builtin;
            this.priority = priority;
        }

        /** 有向量吗。 */
        public boolean hasVec() {
            return vec != null && vec.length > 0;
        }
    }

    /** 判定结果。 */
    public static final class Verdict {
        @NonNull public final String verdict;
        @NonNull public final String tier;
        /** 命中的规则 id；没命中为空。 */
        @NonNull public final String ruleId;
        /** 最高相似度。 */
        public final float score;
        /** 耗时毫秒。 */
        public final long elapsedMs;
        /** 慢判超时降级了吗。 */
        public final boolean degraded;
        /** 改写后的文本；没改写为 null。 */
        @Nullable public final String rewritten;
        /** 说明。 */
        @NonNull public final String reason;

        Verdict(@NonNull String verdict, @NonNull String tier,
                @NonNull String ruleId, float score, long elapsedMs,
                boolean degraded, @Nullable String rewritten, @NonNull String reason) {
            this.verdict = verdict;
            this.tier = tier;
            this.ruleId = ruleId;
            this.score = score;
            this.elapsedMs = elapsedMs;
            this.degraded = degraded;
            this.rewritten = rewritten;
            this.reason = reason;
        }

        /** 放行了吗（含打标放行）。 */
        public boolean isPass() {
            return VERDICT_PASS.equals(verdict) || VERDICT_PASS_FLAGGED.equals(verdict);
        }

        /** 拦了吗。 */
        public boolean isBlock() {
            return VERDICT_BLOCK.equals(verdict);
        }

        /** 改了吗。 */
        public boolean isRewrite() {
            return VERDICT_REWRITE.equals(verdict);
        }

        /** 快 gate 达标吗（&lt; 50ms）。 */
        public boolean isFastEnough() {
            return !TIER_FAST.equals(tier) || elapsedMs < FAST_TARGET_MS;
        }

        @NonNull
        public JSONObject toJson() {
            JSONObject o = new JSONObject();
            try {
                o.put("verdict", verdict);
                o.put("tier", tier);
                o.put("rule_id", ruleId);
                o.put("score", score);
                o.put("elapsed_ms", elapsedMs);
                o.put("degraded", degraded);
                o.put("reason", reason);
            } catch (Exception ignored) {
                // key 都是常量
            }
            return o;
        }

        @NonNull
        @Override
        public String toString() {
            return verdict + "[" + tier + "] score=" + String.format(Locale.US, "%.3f", score)
                    + " " + elapsedMs + "ms" + (degraded ? " degraded" : "");
        }
    }

    /** 慢判器（可注入，测试用假实现）。 */
    public interface SlowJudge {
        /**
         * 判定一段文本是否该拦。
         *
         * @param text    待判文本
         * @param rule    命中的规则（灰区里分最高的那条）
         * @return 判定结果；null 表示超时或失败
         */
        @Nullable
        String judge(@NonNull String text, @NonNull CompiledRule rule);
    }

    // ---------- 快 gate ----------

    /**
     * 快 gate：向量比对，不调大模型。
     *
     * <p>对每条规则算余弦相似度，取最高分：
     * <ul>
     *   <li>≥ {@link #DENY_THRESHOLD} → 按规则的 action 处理（block / rewrite / warn）</li>
     *   <li>≤ {@link #ALLOW_THRESHOLD} → 放行</li>
     *   <li>中间 → 灰区，返回 {@code null} 交给慢判</li>
     * </ul>
     *
     * @param text    待判文本
     * @param textVec 文本向量
     * @param rules   已编译的规则
     * @return 判定结果；灰区返回 null
     */
    @Nullable
    public static Verdict fastGate(@NonNull String text,
                                   @Nullable float[] textVec,
                                   @NonNull List<CompiledRule> rules) {
        long started = System.nanoTime();
        if (textVec == null || textVec.length == 0 || rules.isEmpty()) {
            return new Verdict(VERDICT_PASS, TIER_SKIP, "", 0f,
                    elapsedMs(started), false, null, "无向量或无规则，跳过");
        }

        float bestScore = -1f;
        CompiledRule best = null;
        for (CompiledRule r : rules) {
            if (!r.hasVec()) continue;
            float s = OxMemoryTableIndex.cosine(textVec, r.vec);
            // 权重影响有效分数——权重高的规则更容易命中
            float effective = s * r.weight;
            if (effective > bestScore) {
                bestScore = effective;
                best = r;
            }
        }

        long elapsed = elapsedMs(started);
        if (best == null) {
            return new Verdict(VERDICT_PASS, TIER_SKIP, "", 0f,
                    elapsed, false, null, "规则都没有向量");
        }

        if (bestScore >= DENY_THRESHOLD) {
            String v = mapAction(best.action);
            return new Verdict(v, TIER_FAST, best.ruleId, bestScore,
                    elapsed, false, null,
                    "快 gate 命中：" + best.ruleId + "（" + best.kind + "）");
        }
        if (bestScore <= ALLOW_THRESHOLD) {
            return new Verdict(VERDICT_PASS, TIER_FAST, "", bestScore,
                    elapsed, false, null, "快 gate 放行");
        }
        // 灰区
        return null;
    }

    /** 规则 action → 判定结果。 */
    @NonNull
    private static String mapAction(@NonNull String action) {
        switch (action) {
            case OxRuleStore.ACTION_BLOCK: return VERDICT_BLOCK;
            case OxRuleStore.ACTION_REWRITE: return VERDICT_REWRITE;
            case OxRuleStore.ACTION_WARN: return VERDICT_PASS_FLAGGED;
            default: return VERDICT_PASS_FLAGGED;
        }
    }

    // ---------- 灰区慢判 ----------

    /**
     * 灰区慢判。
     *
     * <p>把规则原文交给 {@link SlowJudge}。超时或失败就<b>放行 + 打标</b>。
     *
     * @param text    待判文本
     * @param rules   规则列表（会挑灰区里分最高的）
     * @param judge   慢判器；null 表示没有可用慢判 → 直接放行打标
     * @param timeoutMs 超时
     * @return 判定结果（永远不返回 null）
     */
    @NonNull
    public static Verdict slowJudge(@NonNull String text,
                                    @NonNull List<CompiledRule> rules,
                                    @Nullable SlowJudge judge,
                                    long timeoutMs) {
        long started = System.nanoTime();
        if (judge == null) {
            return new Verdict(VERDICT_PASS_FLAGGED, TIER_SLOW, "", 0f,
                    elapsedMs(started), true, null, "无慢判器，放行打标");
        }
        if (rules.isEmpty()) {
            return new Verdict(VERDICT_PASS, TIER_SLOW, "", 0f,
                    elapsedMs(started), false, null, "无规则");
        }

        // 挑 priority 最小的（最优先）
        //
        // 注意：lambda 引用的变量必须是 final——先算好再声明为 final，
        // 不能在 lambda 之后再赋值（踩过这个坑）。
        CompiledRule picked = rules.get(0);
        for (CompiledRule r : rules) {
            if (r.priority < picked.priority) picked = r;
        }
        final CompiledRule target = picked;

        // 跑慢判，带超时
        final String[] result = {null};
        final Throwable[] error = {null};
        Thread t = new Thread(() -> {
            try {
                result[0] = judge.judge(text, target);
            } catch (Throwable e) {
                error[0] = e;
            }
        }, "ox-slow-judge");
        t.setDaemon(true);
        t.start();
        try {
            t.join(Math.max(1L, timeoutMs));
        } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
        }

        long elapsed = elapsedMs(started);

        // 超时 → 放行打标
        if (t.isAlive()) {
            t.interrupt();
            return new Verdict(VERDICT_PASS_FLAGGED, TIER_SLOW, target.ruleId, 0f,
                    elapsed, true, null,
                    "慢判超时（" + timeoutMs + "ms），放行打标");
        }
        // 异常 → 放行打标
        if (error[0] != null) {
            return new Verdict(VERDICT_PASS_FLAGGED, TIER_SLOW, target.ruleId, 0f,
                    elapsed, true, null,
                    "慢判异常：" + error[0].getMessage());
        }
        // 没结果 → 放行打标
        if (result[0] == null) {
            return new Verdict(VERDICT_PASS_FLAGGED, TIER_SLOW, target.ruleId, 0f,
                    elapsed, true, null, "慢判无结果，放行打标");
        }

        String verdict = result[0];
        if (VERDICT_BLOCK.equals(verdict)) {
            return new Verdict(VERDICT_BLOCK, TIER_SLOW, target.ruleId, 0f,
                    elapsed, false, null, "慢判拦截：" + target.ruleId);
        }
        if (VERDICT_REWRITE.equals(verdict)) {
            return new Verdict(VERDICT_REWRITE, TIER_SLOW, target.ruleId, 0f,
                    elapsed, false, null, "慢判改写：" + target.ruleId);
        }
        return new Verdict(VERDICT_PASS, TIER_SLOW, target.ruleId, 0f,
                elapsed, false, null, "慢判放行");
    }

    // ---------- 完整判定 ----------

    /**
     * 完整判定：快 gate → 灰区慢判 → 回流。
     *
     * @param text      待判文本
     * @param textVec   文本向量
     * @param rules     规则
     * @param judge     慢判器
     * @param timeoutMs 慢判超时
     * @return 判定结果（永远不返回 null）
     */
    @NonNull
    public static Verdict judge(@NonNull String text,
                                @Nullable float[] textVec,
                                @NonNull List<CompiledRule> rules,
                                @Nullable SlowJudge judge,
                                long timeoutMs) {
        Verdict fast = fastGate(text, textVec, rules);
        if (fast != null) return fast;
        return slowJudge(text, rules, judge, timeoutMs);
    }

    /** 耗时毫秒。 */
    private static long elapsedMs(long startNanos) {
        return (System.nanoTime() - startNanos) / 1_000_000L;
    }

    // ---------- 回流 ----------

    @NonNull
    public static JSONObject toEventRow(@NonNull String agentId,
                                        @NonNull String turnId,
                                        @NonNull Verdict v,
                                        @Nullable String original,
                                        long nowMs) {
        JSONObject o = new JSONObject();
        try {
            o.put("agent_id", agentId);
            o.put("turn_id", turnId);
            o.put("verdict", v.verdict);
            o.put("rule_id", v.ruleId.isEmpty() ? null : v.ruleId);
            o.put("original", truncate(original, 500));
            o.put("rewritten", v.rewritten == null ? null : truncate(v.rewritten, 500));
            o.put("created_at", nowMs);
            o.put("tier", v.tier);
            o.put("score", v.score);
            o.put("elapsed_ms", v.elapsedMs);
            o.put("degraded", v.degraded ? 1 : 0);
            o.put("feedback", 0);
        } catch (Exception ignored) {
            // key 都是常量
        }
        return o;
    }

    /** 截断到 N 字。 */
    @NonNull
    public static String truncate(@Nullable String text, int max) {
        if (text == null) return "";
        if (text.length() <= max) return text;
        return text.substring(0, max) + "…";
    }

    // ---------- 快 gate 耗时测量 ----------

    /** 一次测量的结果。 */
    public static final class Bench {
        public final int iterations;
        public final long totalMs;
        public final long worstMs;
        public final long bestMs;
        public final double avgMs;

        Bench(int iterations, long totalMs, long worstMs, long bestMs) {
            this.iterations = iterations;
            this.totalMs = totalMs;
            this.worstMs = worstMs;
            this.bestMs = bestMs;
            this.avgMs = iterations > 0 ? (double) totalMs / iterations : 0;
        }

        /** 达标吗（平均 &lt; 50ms）。 */
        public boolean meetsTarget() {
            return avgMs < FAST_TARGET_MS;
        }

        @NonNull
        public String report() {
            return "快 gate 测量：" + iterations + " 次 / 总 " + totalMs
                    + "ms / 平均 " + String.format(Locale.US, "%.2f", avgMs)
                    + "ms / 最好 " + bestMs + "ms / 最差 " + worstMs + "ms"
                    + (meetsTarget() ? " ✓ 达标（<" + FAST_TARGET_MS + "ms）"
                    : " ✗ 超标（≥" + FAST_TARGET_MS + "ms）");
        }
    }

    /**
     * 测量快 gate 耗时（P4-1 验收：给出测量方法与实测数据）。
     *
     * @param textVec 文本向量
     * @param rules   规则
     * @param times   跑几次
     */
    @NonNull
    public static Bench benchFastGate(@Nullable float[] textVec,
                                      @NonNull List<CompiledRule> rules,
                                      int times) {
        int n = Math.max(1, times);
        long total = 0, worst = 0, best = Long.MAX_VALUE;
        for (int i = 0; i < n; i++) {
            long t0 = System.nanoTime();
            fastGate("bench", textVec, rules);
            long ms = (System.nanoTime() - t0) / 1_000_000L;
            total += ms;
            if (ms > worst) worst = ms;
            if (ms < best) best = ms;
        }
        if (best == Long.MAX_VALUE) best = 0;
        return new Bench(n, total, worst, best);
    }

    // ---------- 规则编译 ----------

    /**
     * 把 {@link OxRuleStore.Rule} 编译成 {@link CompiledRule}。
     *
     * <p>向量从 {@code ox_output_rules.vec} 读；没算过就传 null
     * （快 gate 会跳过它，只走慢判）。
     */
    @NonNull
    public static CompiledRule compile(@NonNull OxRuleStore.Rule r, @Nullable float[] vec) {
        return new CompiledRule(r.ruleId, r.kind, r.action, r.pattern,
                vec, (float) r.weight, r.builtin, r.priority);
    }

    /** 批量编译。 */
    @NonNull
    public static List<CompiledRule> compileAll(@NonNull List<OxRuleStore.Rule> rules) {
        List<CompiledRule> out = new ArrayList<>();
        for (OxRuleStore.Rule r : rules) {
            out.add(compile(r, null));
        }
        return out;
    }
}
