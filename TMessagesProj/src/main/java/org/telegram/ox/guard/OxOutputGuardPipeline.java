package org.telegram.ox.guard;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.json.JSONObject;

import java.util.ArrayList;
import java.util.List;

/**
 * P4-4：聊天链路接入——把三档判定 + 流式策略串成一条管道。
 *
 * <p><b>接入位置</b>：{@code OxModelHub.parseStream} 收到每个 delta 之后、
 * {@code cb.onDelta} 展示之前。
 *
 * <p><b>流式行为</b>（P4-4 明确）：
 * <ul>
 *   <li>边流边判定，不等整段</li>
 *   <li>慢判超时按放行 + 打标</li>
 * </ul>
 *
 * <p><b>为什么单独一个类</b>：{@code OxModelHub} 是网络层，不该知道
 * 判定细节。管道负责「收片段 → 聚合 → 判定 → 决定展示什么」，
 * 网络层只调 {@link #onDelta} 和 {@link #onEnd}。
 */
public final class OxOutputGuardPipeline {

    /** 判定器（可注入，测试用假实现）。 */
    public interface Judge {
        /**
         * 判一段文本。
         *
         * @param text 待判文本
         * @return 判定结果；null 表示跳过
         */
        @Nullable
        OxOutputGuard.Verdict judge(@NonNull String text);
    }

    /** 展示回调（网络层实现）。 */
    public interface Sink {
        /** 展示一段文本。 */
        void show(@NonNull String text);
        /** 整段被回滚（清空已展示）。 */
        void rollback();
        /** 打标（慢判超时 / 灰区）。 */
        void flag(@NonNull String reason);
    }

    /** 事件记录回调（写 ox_output_events）。 */
    public interface EventSink {
        void record(@NonNull OxOutputGuard.Verdict verdict,
                    @NonNull String original,
                    @NonNull String turnId);
    }

    @NonNull private final OxStreamPolicy.Config config;
    @NonNull private final OxStreamPolicy.Aggregator aggregator;
    @Nullable private final Judge judge;
    @Nullable private final EventSink eventSink;
    @NonNull private final String agentId;
    @NonNull private final String turnId;

    /** 已展示的全文（回滚时要清）。 */
    @NonNull private final StringBuilder shown = new StringBuilder();
    /** 待判内容缓冲（与 aggregator 的 pending 分离，避免职责混淆）。 */
    @NonNull private final StringBuilder judgeBuffer = new StringBuilder();
    /** 被拦过吗。 */
    private boolean blocked;
    /** 本轮拦截最终命中的规则（落盘元数据用，避免留空）。 */
    @NonNull private String blockedRuleId = "";
    /** 本轮拦截时的档位。 */
    @NonNull private String blockedTier = "";
    /** 打标过吗。 */
    private boolean flagged;
    /** 拦截次数。 */
    private int blockCount;
    /** 判定次数。 */
    private int judgeCount;

    public OxOutputGuardPipeline(@NonNull String agentId,
                                 @NonNull String turnId,
                                 @NonNull OxStreamPolicy.Config config,
                                 @Nullable Judge judge,
                                 @Nullable EventSink eventSink) {
        this.agentId = agentId;
        this.turnId = turnId;
        this.config = config;
        this.aggregator = new OxStreamPolicy.Aggregator(config);
        this.judge = judge;
        this.eventSink = eventSink;
    }

    /** 默认配置的管道。 */
    @NonNull
    public static OxOutputGuardPipeline withDefaults(@NonNull String agentId,
                                                     @NonNull String turnId,
                                                     @Nullable Judge judge,
                                                     @Nullable EventSink eventSink) {
        return new OxOutputGuardPipeline(agentId, turnId,
                OxStreamPolicy.Config.defaults(), judge, eventSink);
    }

    /**
     * 收到一个流式片段。
     *
     * <p>P4-4：边流边判定，不等整段。
     *
     * @param chunk 片段
     * @param sink  展示回调
     * @param nowMs 当前时间
     */
    public void onDelta(@Nullable String chunk,
                        @NonNull Sink sink,
                        long nowMs) {
        if (chunk == null || chunk.isEmpty()) return;
        if (blocked) return;  // 已拦，不再收

        // judgeBuffer 累积「待判内容」，aggregator 只负责「该判了吗」。
        //
        // 为什么分开：aggregator 的 pending 同时被用来算阈值和取待判文本，
        // 一旦为了防重复展示而 consume 掉，阈值判断就失效了。
        // 两个职责分开后，judgeBuffer 只增不减（判定时整体清），
        // aggregator 的 pending 只用于阈值判断。
        judgeBuffer.append(chunk);
        boolean shouldJudge = aggregator.feed(chunk, nowMs);

        if (!shouldJudge) {
            // 还没到判定点——先展示（乐观展示，判定后可能回滚）
            //
            // 为什么先展示：按片段判定的意义就是「边流边显示」。
            // 如果等判定完再显示，就退化成整段模式了。
            shown.append(chunk);
            sink.show(chunk);
            return;
        }

        // 到判定点了：取出待判内容判一次
        String toJudge = judgeBuffer.toString();
        judgeBuffer.setLength(0);
        aggregator.take();  // 清掉 aggregator 的 pending
        if (toJudge.isEmpty()) {
            shown.append(chunk);
            sink.show(chunk);
            return;
        }

        judgeCount++;
        OxOutputGuard.Verdict verdict = judge == null ? null : judge.judge(toJudge);

        if (verdict == null || verdict.isPass()) {
            // 放行。
            //
            // 注意：这段内容在「未到判定点先展示」那一步已经 append + show 过了
            // （乐观展示）。这里不能再展示一遍——否则同一段内容会出现两次。
            // 踩过这个坑：shownTextAccumulates 断言 expected abcdef but was abcdefabcdef。
            if (verdict != null && verdict.degraded) {
                flagged = true;
                sink.flag(verdict.reason);
                record(verdict, toJudge);
            }
            return;
        }

        // 拦了 / 改了
        blockCount++;
        blocked = true;
        blockedRuleId = verdict.ruleId;
        blockedTier = verdict.tier;
        record(verdict, toJudge);

        OxStreamPolicy.HandleResult handled = OxStreamPolicy.handleBlocked(
                shown.toString(), toJudge, config);

        if (handled.rolledBack) {
            shown.setLength(0);
            sink.rollback();
        } else {
            // 标注替换：已展示的保留，被拦的换成标注
            // 先清掉已展示里可能重复的部分——这里简化处理：
            // 直接把标注追加到已展示之后。
            shown.setLength(0);
            shown.append(handled.display);
            sink.show("\n" + OxStreamPolicy.BLOCK_MARK);
        }
    }

    /**
     * 流结束。
     *
     * <p>整段模式下，这里是唯一一次判定。
     *
     * @param sink 展示回调
     */
    public void onEnd(@NonNull Sink sink) {
        if (blocked) return;

        String remaining = judgeBuffer.toString();
        judgeBuffer.setLength(0);
        aggregator.take();
        if (remaining.isEmpty()) return;

        // 只展示还没展示过的部分：用 shown 长度做差。
        //
        // 按片段模式下，judgeBuffer 里累积的内容可能有一部分已经「乐观展示」过
        // （feed 时未到判定点就 show 了）。整段模式下则全都没展示过。
        String alreadyShown = shown.toString();
        String notYetShown = remaining;
        if (!alreadyShown.isEmpty() && remaining.startsWith(alreadyShown)) {
            notYetShown = remaining.substring(alreadyShown.length());
        }

        judgeCount++;
        OxOutputGuard.Verdict verdict = judge == null ? null : judge.judge(remaining);

        if (verdict == null || verdict.isPass()) {
            if (!notYetShown.isEmpty()) {
                shown.append(notYetShown);
                sink.show(notYetShown);
            }
            if (verdict != null && verdict.degraded) {
                flagged = true;
                sink.flag(verdict.reason);
                record(verdict, remaining);
            }
            return;
        }

        blockCount++;
        blocked = true;
        blockedRuleId = verdict.ruleId;
        blockedTier = verdict.tier;
        record(verdict, remaining);

        OxStreamPolicy.HandleResult handled = OxStreamPolicy.handleBlocked(
                shown.toString(), remaining, config);
        if (handled.rolledBack) {
            shown.setLength(0);
            sink.rollback();
        } else {
            shown.setLength(0);
            shown.append(handled.display);
            sink.show("\n" + OxStreamPolicy.BLOCK_MARK);
        }
    }

    private void record(@NonNull OxOutputGuard.Verdict v, @NonNull String original) {
        if (eventSink != null) eventSink.record(v, original, turnId);
    }

    // ---------- 状态查询 ----------

    /** 已展示的全文。 */
    @NonNull
    public String shownText() {
        return shown.toString();
    }

    /** 被拦过吗。 */
    public boolean wasBlocked() {
        return blocked;
    }

    /** 本轮拦截命中的规则 id；没拦过为空。 */
    @NonNull
    public String blockedRuleId() {
        return blockedRuleId;
    }

    /** 本轮拦截时的判定档位；没拦过为空。 */
    @NonNull
    public String blockedTier() {
        return blockedTier;
    }

    /** 打标过吗。 */
    public boolean wasFlagged() {
        return flagged;
    }

    /** 拦截次数。 */
    public int blockCount() {
        return blockCount;
    }

    /** 判定次数。 */
    public int judgeCount() {
        return judgeCount;
    }

    /** 转成事件行（给 {@code ox_output_events}）。 */
    @NonNull
    public JSONObject toSummaryRow(long nowMs) {
        JSONObject o = new JSONObject();
        try {
            o.put("agent_id", agentId);
            o.put("turn_id", turnId);
            o.put("verdict", blocked ? OxOutputGuard.VERDICT_BLOCK
                    : (flagged ? OxOutputGuard.VERDICT_PASS_FLAGGED
                    : OxOutputGuard.VERDICT_PASS));
            o.put("tier", config.isSegment() ? OxOutputGuard.TIER_FAST
                    : OxOutputGuard.TIER_SLOW);
            o.put("elapsed_ms", 0);
            o.put("degraded", flagged ? 1 : 0);
            o.put("feedback", 0);
            o.put("created_at", nowMs);
        } catch (Exception ignored) {
            // key 都是常量
        }
        return o;
    }

    /** 配置。 */
    @NonNull
    public OxStreamPolicy.Config config() {
        return config;
    }

    // ---------- 从规则库建判定器 ----------

    /**
     * 用规则库建一个判定器。
     *
     * <p>快 gate 用规则向量，慢判用 {@code slowJudge}。
     */
    @NonNull
    public static Judge judgeFromRules(@NonNull List<OxOutputGuard.CompiledRule> rules,
                                       @Nullable float[] textVec,
                                       @Nullable OxOutputGuard.SlowJudge slowJudge) {
        return text -> OxOutputGuard.judge(text, textVec, rules, slowJudge,
                OxOutputGuard.SLOW_TIMEOUT_MS);
    }

    /** 空判定器（永远放行，给测试和「没配规则」用）。 */
    @NonNull
    public static Judge passThrough() {
        return text -> null;
    }

    /** 空规则列表。 */
    @NonNull
    public static List<OxOutputGuard.CompiledRule> noRules() {
        return new ArrayList<>();
    }
}
