package org.telegram.ox.guard;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.json.JSONObject;

/**
 * P4-3：流式输出策略。
 *
 * <p><b>两个维度，各自可配置</b>：
 * <ol>
 *   <li><b>判定粒度</b>：按片段聚合判定 vs 整段判定</li>
 *   <li><b>拦截后处理</b>：回滚 vs 标注替换</li>
 * </ol>
 *
 * <p><b>默认值与理由</b>（P4-3 明确：默认值与理由写进注释）：
 *
 * <p><b>默认判定粒度 = {@link #GRANULARITY_SEGMENT}</b>（按片段聚合）。
 * 理由：
 * <ul>
 *   <li>整段判定要等流结束，用户盯着空白屏幕等——体验差</li>
 *   <li>按片段判定能在 200ms 内给出第一段，边流边判</li>
 *   <li>但片段太碎会误判（半句话没有上下文），所以<b>聚合到
 *       {@link #SEGMENT_MIN_CHARS} 字或遇到句末标点才判一次</b></li>
 * </ul>
 *
 * <p><b>默认拦截后处理 = {@link #ON_BLOCK_MARK}</b>（标注替换）。
 * 理由：
 * <ul>
 *   <li>回滚会让用户已经读到的内容突然消失——比看到标注更困惑</li>
 *   <li>标注替换保留上下文，用户知道「这里被拦了」，也知道前面说了什么</li>
 *   <li>回滚作为可选：对「绝对不能让用户看到」的场景（比如误发敏感信息）</li>
 * </ul>
 */
public final class OxStreamPolicy {

    private OxStreamPolicy() {}

    /** 判定粒度：按片段聚合。 */
    public static final String GRANULARITY_SEGMENT = "segment";
    /** 判定粒度：整段。 */
    public static final String GRANULARITY_WHOLE = "whole";

    /** 拦截后处理：回滚。 */
    public static final String ON_BLOCK_ROLLBACK = "rollback";
    /** 拦截后处理：标注替换。 */
    public static final String ON_BLOCK_MARK = "mark";
    /** 拦截后处理：保留原文 + 警告（最宽松）。 */
    public static final String ON_BLOCK_KEEP_WARN = "keep_warn";

    /**
     * 默认判定粒度。
     *
     * <p>理由见类注释：整段要等流结束，用户盯空白屏；片段太碎会误判。
     */
    public static final String DEFAULT_GRANULARITY = GRANULARITY_SEGMENT;

    /**
     * 默认拦截后处理。
     *
     * <p>理由见类注释：回滚让已读内容突然消失，比标注更困惑。
     */
    public static final String DEFAULT_ON_BLOCK = ON_BLOCK_MARK;

    /** 片段聚合的最小字数：够了才判一次。 */
    public static final int SEGMENT_MIN_CHARS = 40;

    /** 片段聚合的最小间隔（毫秒）：防止高频判定。 */
    public static final long SEGMENT_MIN_INTERVAL_MS = 200L;

    /** 被拦时的标注文本。 */
    @NonNull
    public static final String BLOCK_MARK = "〔此处内容已被输出控制拦截〕";

    /** 配置。 */
    public static final class Config {
        @NonNull public String granularity = DEFAULT_GRANULARITY;
        @NonNull public String onBlock = DEFAULT_ON_BLOCK;
        /** 片段聚合最小字数（可覆盖）。 */
        public int segmentMinChars = SEGMENT_MIN_CHARS;
        /** 片段聚合最小间隔（毫秒，可覆盖）。 */
        public long segmentMinIntervalMs = SEGMENT_MIN_INTERVAL_MS;

        public Config() {}

        public Config(@NonNull String granularity, @NonNull String onBlock) {
            this.granularity = granularity;
            this.onBlock = onBlock;
        }

        /** 是按片段判定吗。 */
        public boolean isSegment() {
            return GRANULARITY_SEGMENT.equals(granularity);
        }

        /** 是整段判定吗。 */
        public boolean isWhole() {
            return GRANULARITY_WHOLE.equals(granularity);
        }

        /** 校验。 */
        @Nullable
        public String validate() {
            if (!isValidGranularity(granularity)) {
                return "granularity 非法：" + granularity;
            }
            if (!isValidOnBlock(onBlock)) {
                return "onBlock 非法：" + onBlock;
            }
            if (segmentMinChars < 1) return "segmentMinChars 必须 ≥ 1";
            if (segmentMinIntervalMs < 0) return "segmentMinIntervalMs 不能为负";
            return null;
        }

        @NonNull
        public JSONObject toJson() {
            JSONObject o = new JSONObject();
            try {
                o.put("granularity", granularity);
                o.put("on_block", onBlock);
                o.put("segment_min_chars", segmentMinChars);
                o.put("segment_min_interval_ms", segmentMinIntervalMs);
            } catch (Exception ignored) {
                // key 都是常量
            }
            return o;
        }

        @NonNull
        public static Config fromJson(@Nullable JSONObject o) {
            Config c = new Config();
            if (o == null) return c;
            String g = o.optString("granularity", DEFAULT_GRANULARITY);
            c.granularity = isValidGranularity(g) ? g : DEFAULT_GRANULARITY;
            String b = o.optString("on_block", DEFAULT_ON_BLOCK);
            c.onBlock = isValidOnBlock(b) ? b : DEFAULT_ON_BLOCK;
            c.segmentMinChars = Math.max(1, o.optInt("segment_min_chars", SEGMENT_MIN_CHARS));
            c.segmentMinIntervalMs = Math.max(0L,
                    o.optLong("segment_min_interval_ms", SEGMENT_MIN_INTERVAL_MS));
            return c;
        }

        /** 默认配置。 */
        @NonNull
        public static Config defaults() {
            return new Config();
        }
    }

    /** 粒度合法吗。 */
    public static boolean isValidGranularity(@Nullable String g) {
        return GRANULARITY_SEGMENT.equals(g) || GRANULARITY_WHOLE.equals(g);
    }

    /** 拦截后处理合法吗。 */
    public static boolean isValidOnBlock(@Nullable String b) {
        return ON_BLOCK_ROLLBACK.equals(b) || ON_BLOCK_MARK.equals(b)
                || ON_BLOCK_KEEP_WARN.equals(b);
    }

    // ---------- 片段聚合 ----------

    /**
     * 片段聚合器——决定「什么时候该判一次」。
     *
     * <p>规则（按片段模式）：
     * <ol>
     *   <li>累计字数 ≥ {@code segmentMinChars} → 判</li>
     *   <li>遇到句末标点（。！？.!?\n）且字数 ≥ 一半阈值 → 判</li>
     *   <li>距上次判定 ≥ {@code segmentMinIntervalMs} 且字数 ≥ 一半阈值 → 判</li>
     * </ol>
     *
     * <p>整段模式：永远返回 false，等流结束再判。
     */
    public static final class Aggregator {
        @NonNull private final Config config;
        @NonNull private final StringBuilder pending = new StringBuilder();
        /** 上次判定的时间（毫秒）。 */
        private long lastJudgeAt;

        public Aggregator(@NonNull Config config) {
            this.config = config;
        }

        /**
         * 喂一个片段。
         *
         * @param chunk 新到的片段
         * @param nowMs 当前时间
         * @return 该判了吗
         */
        public boolean feed(@Nullable String chunk, long nowMs) {
            // 空 chunk 也要走间隔检查——流可能停了一会儿但还有待判内容。
            // 原来这里直接 return false，导致「间隔到了」永远不触发。
            if (chunk != null && !chunk.isEmpty()) pending.append(chunk);
            if (pending.length() == 0) return false;

            // 整段模式：永远不判
            if (config.isWhole()) return false;

            int len = pending.length();
            // 规则 1：字数够
            if (len >= config.segmentMinChars) return true;

            // 规则 2：句末标点 + 字数过半
            int half = Math.max(1, config.segmentMinChars / 2);
            if (len >= half && endsWithSentenceEnd(chunk)) return true;

            // 规则 3：间隔够 + 字数过半
            if (len >= half && config.segmentMinIntervalMs > 0
                    && nowMs - lastJudgeAt >= config.segmentMinIntervalMs) {
                return true;
            }
            return false;
        }

        /** 取出待判文本并清空。 */
        @NonNull
        public String take() {
            String out = pending.toString();
            pending.setLength(0);
            lastJudgeAt = System.currentTimeMillis();
            return out;
        }

        /** 看一眼待判文本（不清空）。 */
        @NonNull
        public String peek() {
            return pending.toString();
        }

        /** 待判字数。 */
        public int pendingLength() {
            return pending.length();
        }

        /** 还有没判的内容吗。 */
        public boolean hasPending() {
            return pending.length() > 0;
        }

        /**
         * 消费掉已展示的前 N 个字符。
         *
         * <p>按片段模式下，未到判定点就先展示了一部分——那部分要从 pending
         * 里移除，否则 onEnd 的 take() 会把它再展示一遍。
         *
         * @param chars 已展示的字符数
         */
        public void consumeShown(int chars) {
            if (chars <= 0) return;
            int n = Math.min(chars, pending.length());
            if (n > 0) pending.delete(0, n);
        }

        /** 清空（回滚时用）。 */
        public void reset() {
            pending.setLength(0);
            lastJudgeAt = 0L;
        }
    }

    /** 片段以句末标点结尾吗。 */
    public static boolean endsWithSentenceEnd(@Nullable String s) {
        if (s == null || s.isEmpty()) return false;
        char c = s.charAt(s.length() - 1);
        return c == '。' || c == '！' || c == '？' || c == '\n'
                || c == '.' || c == '!' || c == '?';
    }

    // ---------- 拦截后处理 ----------

    /** 处理结果。 */
    public static final class HandleResult {
        /** 最终展示的文本。 */
        @NonNull public final String display;
        /** 回滚了吗。 */
        public final boolean rolledBack;
        /** 标注了吗。 */
        public final boolean marked;
        /** 说明。 */
        @NonNull public final String note;

        HandleResult(@NonNull String display, boolean rolledBack,
                     boolean marked, @NonNull String note) {
            this.display = display;
            this.rolledBack = rolledBack;
            this.marked = marked;
            this.note = note;
        }
    }

    /**
     * 被拦截时处理已显示的部分。
     *
     * @param alreadyShown 已经展示给用户的文本
     * @param blockedChunk 被拦的片段
     * @param config       配置
     * @return 处理结果
     */
    @NonNull
    public static HandleResult handleBlocked(@Nullable String alreadyShown,
                                             @Nullable String blockedChunk,
                                             @NonNull Config config) {
        String shown = alreadyShown == null ? "" : alreadyShown;
        String chunk = blockedChunk == null ? "" : blockedChunk;

        switch (config.onBlock) {
            case ON_BLOCK_ROLLBACK:
                // 回滚：整段清掉。用户看到的是「什么都没说」。
                return new HandleResult("", true, false,
                        "已回滚 " + (shown.length() + chunk.length()) + " 字");

            case ON_BLOCK_KEEP_WARN:
                // 保留原文 + 警告。最宽松——用户能看到内容，也知道被标了。
                return new HandleResult(shown + chunk + "\n\n〔以上内容被输出控制标记〕",
                        false, true, "保留原文并加警告");

            case ON_BLOCK_MARK:
            default:
                // 标注替换：保留已显示的，被拦的换成标注。
                return new HandleResult(shown + BLOCK_MARK, false, true,
                        "已显示部分保留，被拦片段替换为标注");
        }
    }

    /** 全部粒度。 */
    @NonNull
    public static java.util.List<String> granularities() {
        return java.util.Arrays.asList(GRANULARITY_SEGMENT, GRANULARITY_WHOLE);
    }

    /** 全部拦截后处理。 */
    @NonNull
    public static java.util.List<String> onBlockOptions() {
        return java.util.Arrays.asList(ON_BLOCK_ROLLBACK, ON_BLOCK_MARK,
                ON_BLOCK_KEEP_WARN);
    }
}
