package org.telegram.ox.memory.dreaming;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.json.JSONArray;
import org.json.JSONObject;
import org.telegram.ox.memory.OxMemoryTableIndex;

import java.util.ArrayList;
import java.util.Collections;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;

/**
 * P5-2：Dreaming 六步。
 *
 * <p>每一步都是<b>独立的静态方法</b>——可以单独调用、单独测试。
 *
 * <ol>
 *   <li><b>选候选</b>：未处理对话、低置信 note、冲突 note、高频召回 note</li>
 *   <li><b>回放验真</b>：证实 / 纠错 / 废弃，纠错写 {@code provenance}</li>
 *   <li><b>去重合并</b>：向量聚类（阈值 0.85）+ 小模型判断</li>
 *   <li><b>提炼泛化</b>：多轮重复提炼为偏好 / 规则</li>
 *   <li><b>建 wiki</b>：V1 只留数据结构</li>
 *   <li><b>升降级</b>：{@code 重要度 = 最近度 × 召回频率 × 用户权重 × 成功率}</li>
 * </ol>
 *
 * <p><b>纯函数原则</b>：所有步骤接受输入、返回输出，不直接读写数据库。
 * 数据库操作由调用方（{@link OxDreamingWorker}）负责——这样每步都能单测。
 */
public final class OxDreamingSteps {

    private OxDreamingSteps() {}

    /** 聚类阈值（P5-2 明确：0.85）。 */
    public static final float CLUSTER_THRESHOLD = 0.85f;

    /** 高频召回的阈值（召回次数 ≥ 这个值算高频）。 */
    public static final int HIGH_RECALL_COUNT = 3;

    /** 低置信的阈值（importance < 这个值算低置信）。 */
    public static final double LOW_CONFIDENCE = 0.4;

    /** 提炼泛化：同一主题出现次数 ≥ 这个值才提炼。 */
    public static final int GENERALIZE_MIN_REPEAT = 3;

    // ══════════════ 步骤 1：选候选 ══════════════

    /** 候选类型。 */
    public static final String CANDIDATE_UNPROCESSED_TURN = "unprocessed_turn";
    public static final String CANDIDATE_LOW_CONFIDENCE = "low_confidence";
    public static final String CANDIDATE_CONFLICT = "conflict";
    public static final String CANDIDATE_HIGH_RECALL = "high_recall";

    /** 一个候选。 */
    public static final class Candidate {
        @NonNull public final String kind;
        /** 来源表（ox_turns / ox_memory_notes）。 */
        @NonNull public final String table;
        public final long id;
        @NonNull public final String text;
        /** 为什么被选中。 */
        @NonNull public final String reason;
        /** 当前重要度（note 才有）。 */
        public final double importance;

        public Candidate(@NonNull String kind, @NonNull String table, long id,
                         @NonNull String text, @NonNull String reason, double importance) {
            this.kind = kind;
            this.table = table;
            this.id = id;
            this.text = text;
            this.reason = reason;
            this.importance = importance;
        }

        @NonNull
        public JSONObject toJson() {
            JSONObject o = new JSONObject();
            try {
                o.put("kind", kind);
                o.put("table", table);
                o.put("id", id);
                o.put("text", text);
                o.put("reason", reason);
                o.put("importance", importance);
            } catch (Exception ignored) {
                // key 都是常量
            }
            return o;
        }

        @NonNull
        @Override
        public String toString() {
            return kind + ":" + table + "#" + id;
        }
    }

    /** 一条待处理的对话轮。 */
    public static final class Turn {
        public final long id;
        @NonNull public final String text;
        public final boolean sealed;

        public Turn(long id, @NonNull String text, boolean sealed) {
            this.id = id;
            this.text = text;
            this.sealed = sealed;
        }
    }

    /** 一条 note（步骤 1 的输入）。 */
    public static final class NoteIn {
        public final long id;
        @NonNull public final String publicId;
        @NonNull public final String text;
        public final double importance;
        public final int recallCount;
        /** 与哪条冲突（public_id）；空表示不冲突。 */
        @NonNull public final String conflictsWith;

        public NoteIn(long id, @NonNull String publicId, @NonNull String text,
                      double importance, int recallCount, @NonNull String conflictsWith) {
            this.id = id;
            this.publicId = publicId;
            this.text = text;
            this.importance = importance;
            this.recallCount = recallCount;
            this.conflictsWith = conflictsWith;
        }
    }

    /**
     * 步骤 1：选候选。
     *
     * <p>四类：
     * <ol>
     *   <li>未处理对话（{@code sealed=false}）</li>
     *   <li>低置信 note（{@code importance < 0.4}）</li>
     *   <li>冲突 note（{@code conflictsWith} 非空）</li>
     *   <li>高频召回 note（{@code recallCount ≥ 3}）</li>
     * </ol>
     *
     * @param turns 对话轮
     * @param notes note
     * @param limit 最多返回几条
     * @return 候选列表
     */
    @NonNull
    public static List<Candidate> step1SelectCandidates(@NonNull List<Turn> turns,
                                                        @NonNull List<NoteIn> notes,
                                                        int limit) {
        List<Candidate> out = new ArrayList<>();

        // 1a. 未处理对话
        for (Turn t : turns) {
            if (t.sealed) continue;
            out.add(new Candidate(CANDIDATE_UNPROCESSED_TURN, "ox_turns", t.id,
                    t.text, "未处理对话", 0.5));
        }

        // 1b. 低置信 note
        for (NoteIn n : notes) {
            if (n.importance < LOW_CONFIDENCE) {
                out.add(new Candidate(CANDIDATE_LOW_CONFIDENCE, "ox_memory_notes", n.id,
                        n.text, "低置信（" + String.format(Locale.US, "%.2f", n.importance) + "）",
                        n.importance));
            }
        }

        // 1c. 冲突 note
        for (NoteIn n : notes) {
            if (!n.conflictsWith.isEmpty()) {
                out.add(new Candidate(CANDIDATE_CONFLICT, "ox_memory_notes", n.id,
                        n.text, "与 " + n.conflictsWith + " 冲突", n.importance));
            }
        }

        // 1d. 高频召回 note
        for (NoteIn n : notes) {
            if (n.recallCount >= HIGH_RECALL_COUNT) {
                out.add(new Candidate(CANDIDATE_HIGH_RECALL, "ox_memory_notes", n.id,
                        n.text, "高频召回（" + n.recallCount + " 次）", n.importance));
            }
        }

        if (limit > 0 && out.size() > limit) {
            return new ArrayList<>(out.subList(0, limit));
        }
        return out;
    }

    // ══════════════ 步骤 2：回放验真 ══════════════

    /** 验真结论：证实。 */
    public static final String VERDICT_CONFIRM = "confirm";
    /** 验真结论：纠错。 */
    public static final String VERDICT_CORRECT = "correct";
    /** 验真结论：废弃。 */
    public static final String VERDICT_DISCARD = "discard";

    /** 验真结果。 */
    public static final class VerifyResult {
        @NonNull public final String verdict;
        /** 纠错后的文本；没纠错为 null。 */
        @Nullable public final String correctedText;
        /** 新的 provenance；没纠错为 null。 */
        @Nullable public final String newProvenance;
        @NonNull public final String reason;

        VerifyResult(@NonNull String verdict, @Nullable String correctedText,
                     @Nullable String newProvenance, @NonNull String reason) {
            this.verdict = verdict;
            this.correctedText = correctedText;
            this.newProvenance = newProvenance;
            this.reason = reason;
        }

        public boolean isConfirm() { return VERDICT_CONFIRM.equals(verdict); }
        public boolean isCorrect() { return VERDICT_CORRECT.equals(verdict); }
        public boolean isDiscard() { return VERDICT_DISCARD.equals(verdict); }
    }

    /**
     * 步骤 2：回放验真。
     *
     * <p>拿候选的原文去和对话历史比对：
     * <ul>
     *   <li>历史里能找到支持 → {@code confirm}</li>
     *   <li>历史里有相反说法 → {@code correct}，写 {@code provenance}</li>
     *   <li>历史里完全找不到 → {@code discard}</li>
     * </ul>
     *
     * @param candidate 候选
     * @param history   对话历史（原文）
     * @param nowMs     当前时间
     * @return 验真结果
     */
    @NonNull
    public static VerifyResult step2Verify(@NonNull Candidate candidate,
                                           @NonNull List<String> history,
                                           long nowMs) {
        if (history.isEmpty()) {
            return new VerifyResult(VERDICT_DISCARD, null, null,
                    "没有历史可对照");
        }

        String text = candidate.text;
        // 找包含候选关键词的历史
        int support = 0;
        int contradict = 0;
        for (String h : history) {
            if (h.contains(text) || text.contains(h)) {
                support++;
            } else if (looksContradicting(h, text)) {
                contradict++;
            }
        }

        if (support > 0 && contradict == 0) {
            return new VerifyResult(VERDICT_CONFIRM, null, null,
                    "历史里有 " + support + " 条支持");
        }
        if (contradict > 0) {
            return new VerifyResult(VERDICT_CORRECT, text,
                    "verified_at=" + nowMs + ";support=" + support
                            + ";contradict=" + contradict,
                    "历史里有 " + contradict + " 条相反说法");
        }
        return new VerifyResult(VERDICT_DISCARD, null, null,
                "历史里找不到支持");
    }

    /** 两段文本看起来矛盾吗（简化：否定词差异）。 */
    static boolean looksContradicting(@NonNull String a, @NonNull String b) {
        String[] negations = {"不", "没", "别", "非", "无", "not ", "no ", "never "};
        boolean aNeg = false, bNeg = false;
        for (String n : negations) {
            if (a.contains(n)) aNeg = true;
            if (b.contains(n)) bNeg = true;
        }
        // 一个有一个没有，且共享足够多的字 → 可能矛盾
        if (aNeg == bNeg) return false;
        return sharedChars(a, b) >= 2;
    }

    /** 两段文本共享的字符数。 */
    static int sharedChars(@NonNull String a, @NonNull String b) {
        int n = 0;
        for (int i = 0; i < a.length(); i++) {
            if (b.indexOf(a.charAt(i)) >= 0) n++;
        }
        return n;
    }

    // ══════════════ 步骤 3：去重合并 ══════════════

    /** 一个聚类。 */
    public static final class Cluster {
        @NonNull public final List<Candidate> members;
        /** 代表文本（最长的那条）。 */
        @NonNull public final String representative;
        /** 平均相似度。 */
        public final float avgSimilarity;

        Cluster(@NonNull List<Candidate> members, @NonNull String representative,
                float avgSimilarity) {
            this.members = Collections.unmodifiableList(new ArrayList<>(members));
            this.representative = representative;
            this.avgSimilarity = avgSimilarity;
        }

        public int size() {
            return members.size();
        }
    }

    /**
     * 步骤 3：去重合并——向量聚类。
     *
     * <p>阈值 {@link #CLUSTER_THRESHOLD}（0.85）。两两算余弦，超过阈值的归一类。
     *
     * @param candidates 候选
     * @param vectors    每个候选的向量（与 candidates 同序）；null 表示没向量
     * @return 聚类列表（每类至少 1 条）
     */
    @NonNull
    public static List<Cluster> step3Cluster(@NonNull List<Candidate> candidates,
                                             @Nullable List<float[]> vectors) {
        List<Cluster> out = new ArrayList<>();
        if (candidates.isEmpty()) return out;

        boolean[] used = new boolean[candidates.size()];
        for (int i = 0; i < candidates.size(); i++) {
            if (used[i]) continue;
            List<Candidate> members = new ArrayList<>();
            members.add(candidates.get(i));
            used[i] = true;
            float sumSim = 0;
            int simCount = 0;

            for (int j = i + 1; j < candidates.size(); j++) {
                if (used[j]) continue;
                float sim = similarity(vectors, i, j);
                if (sim >= CLUSTER_THRESHOLD) {
                    members.add(candidates.get(j));
                    used[j] = true;
                    sumSim += sim;
                    simCount++;
                }
            }

            // 代表文本：最长的那条
            String rep = members.get(0).text;
            for (Candidate c : members) {
                if (c.text.length() > rep.length()) rep = c.text;
            }
            float avg = simCount > 0 ? sumSim / simCount : 1.0f;
            out.add(new Cluster(members, rep, avg));
        }
        return out;
    }

    /** 两个候选的相似度。 */
    private static float similarity(@Nullable List<float[]> vectors, int i, int j) {
        if (vectors == null || i >= vectors.size() || j >= vectors.size()) return 0f;
        float[] a = vectors.get(i);
        float[] b = vectors.get(j);
        if (a == null || b == null) return 0f;
        return OxMemoryTableIndex.cosine(a, b);
    }

    /**
     * 步骤 3 的第二半：小模型判断。
     *
     * <p>聚类只是「看起来像」，真正要不要合并要小模型判断。
     * 这里定义接口，实现由调用方注入。
     */
    public interface MergeJudge {
        /**
         * 两条文本该合并吗。
         *
         * @return true = 合并，false = 不合并，null = 超时/失败（保守：不合并）
         */
        @Nullable
        Boolean shouldMerge(@NonNull String a, @NonNull String b);
    }

    /**
     * 用聚类 + 小模型判断得到最终合并组。
     *
     * @param clusters 聚类结果
     * @param judge    小模型判断；null 表示跳过（全部保留）
     * @return 合并后的组（每组至少 1 条）
     */
    @NonNull
    public static List<Cluster> step3Merge(@NonNull List<Cluster> clusters,
                                           @Nullable MergeJudge judge) {
        if (judge == null) return clusters;

        List<Cluster> out = new ArrayList<>();
        for (Cluster c : clusters) {
            if (c.size() <= 1) {
                out.add(c);
                continue;
            }
            // 逐条问小模型：和代表文本该合并吗
            List<Candidate> kept = new ArrayList<>();
            kept.add(c.members.get(0));
            for (int i = 1; i < c.members.size(); i++) {
                Boolean merge = null;
                try {
                    merge = judge.shouldMerge(c.representative, c.members.get(i).text);
                } catch (Throwable ignored) {
                    // 保守：不合并
                }
                if (Boolean.TRUE.equals(merge)) {
                    kept.add(c.members.get(i));
                } else {
                    // 不合并 → 单独成组
                    out.add(new Cluster(Collections.singletonList(c.members.get(i)),
                            c.members.get(i).text, 1.0f));
                }
            }
            out.add(new Cluster(kept, c.representative, c.avgSimilarity));
        }
        return out;
    }

    // ══════════════ 步骤 4：提炼泛化 ══════════════

    /** 提炼出的偏好 / 规则。 */
    public static final class Generalized {
        /** 主题（关键词）。 */
        @NonNull public final String topic;
        /** 提炼出的规则文本。 */
        @NonNull public final String rule;
        /** 支持这个规则的原文条数。 */
        public final int supportCount;
        /** 置信度（支持数 / 总条数）。 */
        public final double confidence;

        Generalized(@NonNull String topic, @NonNull String rule,
                    int supportCount, double confidence) {
            this.topic = topic;
            this.rule = rule;
            this.supportCount = supportCount;
            this.confidence = confidence;
        }

        @NonNull
        public JSONObject toJson() {
            JSONObject o = new JSONObject();
            try {
                o.put("topic", topic);
                o.put("rule", rule);
                o.put("support_count", supportCount);
                o.put("confidence", confidence);
            } catch (Exception ignored) {
                // key 都是常量
            }
            return o;
        }
    }

    /**
     * 步骤 4：提炼泛化——多轮重复提炼为偏好 / 规则。
     *
     * <p>同一主题出现 ≥ {@link #GENERALIZE_MIN_REPEAT}（3）次才提炼。
     *
     * @param texts 已经过步骤 3 合并的文本
     * @return 提炼出的规则
     */
    @NonNull
    public static List<Generalized> step4Generalize(@NonNull List<String> texts) {
        List<Generalized> out = new ArrayList<>();
        if (texts.isEmpty()) return out;

        // 按「主题关键词」分组——简化：取每段前 6 个字当主题
        Map<String, List<String>> byTopic = new LinkedHashMap<>();
        for (String t : texts) {
            String topic = topicOf(t);
            if (topic.isEmpty()) continue;
            byTopic.computeIfAbsent(topic, k -> new ArrayList<>()).add(t);
        }

        for (Map.Entry<String, List<String>> e : byTopic.entrySet()) {
            List<String> group = e.getValue();
            if (group.size() < GENERALIZE_MIN_REPEAT) continue;
            // 规则文本：取最长的那条作为代表
            String rule = group.get(0);
            for (String g : group) {
                if (g.length() > rule.length()) rule = g;
            }
            double confidence = (double) group.size() / texts.size();
            out.add(new Generalized(e.getKey(), rule, group.size(), confidence));
        }
        return out;
    }

    /** 取文本的主题（前 6 个字，去掉标点）。 */
    @NonNull
    static String topicOf(@NonNull String text) {
        StringBuilder sb = new StringBuilder();
        for (int i = 0; i < text.length() && sb.length() < 6; i++) {
            char c = text.charAt(i);
            if (c == '。' || c == '，' || c == '！' || c == '？'
                    || c == ',' || c == '.' || c == '!' || c == '?'
                    || Character.isWhitespace(c)) continue;
            sb.append(c);
        }
        return sb.toString();
    }

    // ══════════════ 步骤 5：建 wiki ══════════════

    /** 一个 wiki 页。 */
    public static final class WikiPage {
        @NonNull public final String pageId;
        @NonNull public final String title;
        @NonNull public final String body;
        /** 链接到其他页的 page_id。 */
        @NonNull public final List<String> links;
        /** 来源 note 的 public_id。 */
        @NonNull public final List<String> sourceNoteIds;
        public final double confidence;

        public WikiPage(@NonNull String pageId, @NonNull String title,
                        @NonNull String body, @NonNull List<String> links,
                        @NonNull List<String> sourceNoteIds, double confidence) {
            this.pageId = pageId;
            this.title = title;
            this.body = body;
            this.links = Collections.unmodifiableList(new ArrayList<>(links));
            this.sourceNoteIds = Collections.unmodifiableList(new ArrayList<>(sourceNoteIds));
            this.confidence = confidence;
        }

        @NonNull
        public JSONObject toJson() {
            JSONObject o = new JSONObject();
            try {
                o.put("page_id", pageId);
                o.put("title", title);
                o.put("body", body);
                JSONArray l = new JSONArray();
                for (String s : links) l.put(s);
                o.put("links", l);
                JSONArray s = new JSONArray();
                for (String x : sourceNoteIds) s.put(x);
                o.put("source_note_ids", s);
                o.put("confidence", confidence);
            } catch (Exception ignored) {
                // key 都是常量
            }
            return o;
        }
    }

    /**
     * 步骤 5：建 wiki——V1 只留数据结构。
     *
     * <p>把提炼出的规则转成 wiki 页。不做渲染、不做页面树。
     *
     * @param generalized 步骤 4 的产物
     * @param sourceIds   对应的来源 note public_id（与 generalized 同序）
     * @return wiki 页列表
     */
    @NonNull
    public static List<WikiPage> step5BuildWiki(@NonNull List<Generalized> generalized,
                                                @Nullable List<String> sourceIds) {
        List<WikiPage> out = new ArrayList<>();
        for (int i = 0; i < generalized.size(); i++) {
            Generalized g = generalized.get(i);
            String pageId = "wiki-" + slug(g.topic);
            List<String> src = new ArrayList<>();
            if (sourceIds != null && i < sourceIds.size()) {
                src.add(sourceIds.get(i));
            }
            out.add(new WikiPage(pageId, g.topic, g.rule,
                    new ArrayList<>(), src, g.confidence));
        }
        return out;
    }

    /** 把主题转成 slug（ASCII 安全）。 */
    @NonNull
    static String slug(@NonNull String topic) {
        StringBuilder sb = new StringBuilder();
        for (int i = 0; i < topic.length(); i++) {
            char c = topic.charAt(i);
            if (Character.isLetterOrDigit(c) && c < 128) {
                sb.append(Character.toLowerCase(c));
            } else {
                sb.append(Integer.toHexString(c));
            }
        }
        return sb.length() == 0 ? "page" : sb.toString();
    }

    // ══════════════ 步骤 6：升降级 ══════════════

    /**
     * 步骤 6：升降级。
     *
     * <p>P5-2 明确公式：{@code 重要度 = 最近度 × 召回频率 × 用户权重 × 成功率}
     *
     * <p>四个因子的定义：
     * <ul>
     *   <li><b>最近度</b>：{@code 1 / (1 + 天数/30)}——30 天衰减一半</li>
     *   <li><b>召回频率</b>：{@code min(1, 召回次数/10)}</li>
     *   <li><b>用户权重</b>：用户手动设的权重（0-2，默认 1）</li>
     *   <li><b>成功率</b>：{@code 命中 / (命中 + 误报)}，没数据时 0.5</li>
     * </ul>
     */
    public static final class ImportanceInput {
        /** 最后访问时间（毫秒）。 */
        public final long lastAccessMs;
        /** 召回次数。 */
        public final int recallCount;
        /** 用户权重（0-2）。 */
        public final double userWeight;
        /** 命中次数。 */
        public final int hitCount;
        /** 误报次数。 */
        public final int falsePositiveCount;

        public ImportanceInput(long lastAccessMs, int recallCount,
                               double userWeight, int hitCount, int falsePositiveCount) {
            this.lastAccessMs = lastAccessMs;
            this.recallCount = Math.max(0, recallCount);
            this.userWeight = Math.max(0, Math.min(2, userWeight));
            this.hitCount = Math.max(0, hitCount);
            this.falsePositiveCount = Math.max(0, falsePositiveCount);
        }
    }

    /**
     * 步骤 6：算重要度。
     *
     * @param in    输入
     * @param nowMs 当前时间
     * @return 重要度（0-1）
     */
    public static double step6Importance(@NonNull ImportanceInput in, long nowMs) {
        double recency = recency(in.lastAccessMs, nowMs);
        double frequency = Math.min(1.0, in.recallCount / 10.0);
        double weight = in.userWeight;
        double success = successRate(in.hitCount, in.falsePositiveCount);

        double raw = recency * frequency * weight * success;
        // 夹到 0-1
        return Math.max(0.0, Math.min(1.0, raw));
    }

    /** 最近度：30 天衰减一半。 */
    public static double recency(long lastAccessMs, long nowMs) {
        if (lastAccessMs <= 0) return 0.5;  // 没数据给中间值
        long days = Math.max(0, (nowMs - lastAccessMs) / 86_400_000L);
        return 1.0 / (1.0 + days / 30.0);
    }

    /** 成功率：命中 / (命中 + 误报)。 */
    public static double successRate(int hitCount, int falsePositiveCount) {
        int total = hitCount + falsePositiveCount;
        if (total == 0) return 0.5;  // 没数据给中间值
        return (double) hitCount / total;
    }

    /**
     * 步骤 6 的升降级决策。
     *
     * @param importance 算出的重要度
     * @return 动作：promote / keep / demote
     */
    @NonNull
    public static String step6Decide(double importance) {
        if (importance >= 0.7) return "promote";
        if (importance <= 0.2) return "demote";
        return "keep";
    }

    // ══════════════ 六步串联 ══════════════

    /** 一次完整 Dreaming 的结果。 */
    public static final class RunResult {
        public final int candidates;
        public final int confirmed;
        public final int corrected;
        public final int discarded;
        public final int clusters;
        public final int generalized;
        public final int wikiPages;
        @NonNull public final List<String> decisions;

        RunResult(int candidates, int confirmed, int corrected, int discarded,
                  int clusters, int generalized, int wikiPages,
                  @NonNull List<String> decisions) {
            this.candidates = candidates;
            this.confirmed = confirmed;
            this.corrected = corrected;
            this.discarded = discarded;
            this.clusters = clusters;
            this.generalized = generalized;
            this.wikiPages = wikiPages;
            this.decisions = Collections.unmodifiableList(new ArrayList<>(decisions));
        }

        @NonNull
        public JSONObject toJson() {
            JSONObject o = new JSONObject();
            try {
                o.put("candidates", candidates);
                o.put("confirmed", confirmed);
                o.put("corrected", corrected);
                o.put("discarded", discarded);
                o.put("clusters", clusters);
                o.put("generalized", generalized);
                o.put("wiki_pages", wikiPages);
            } catch (Exception ignored) {
                // key 都是常量
            }
            return o;
        }

        @NonNull
        public String toLogLine() {
            return "候选 " + candidates + " / 证实 " + confirmed
                    + " / 纠错 " + corrected + " / 废弃 " + discarded
                    + " / 聚类 " + clusters + " / 提炼 " + generalized
                    + " / wiki " + wikiPages;
        }
    }

    /**
     * 跑完整六步（纯逻辑，不碰数据库）。
     *
     * @param turns    对话轮
     * @param notes    note
     * @param history  对话历史
     * @param vectors  候选向量（可为 null）
     * @param merge    小模型合并判断（可为 null）
     * @param limit    候选上限
     * @param nowMs    当前时间
     * @return 结果
     */
    @NonNull
    public static RunResult runAll(@NonNull List<Turn> turns,
                                   @NonNull List<NoteIn> notes,
                                   @NonNull List<String> history,
                                   @Nullable List<float[]> vectors,
                                   @Nullable MergeJudge merge,
                                   int limit,
                                   long nowMs) {
        List<String> decisions = new ArrayList<>();

        // 步骤 1
        List<Candidate> candidates = step1SelectCandidates(turns, notes, limit);
        decisions.add("步骤1 选出 " + candidates.size() + " 个候选");

        // 步骤 2
        int confirmed = 0, corrected = 0, discarded = 0;
        List<Candidate> survivors = new ArrayList<>();
        for (Candidate c : candidates) {
            VerifyResult v = step2Verify(c, history, nowMs);
            if (v.isConfirm()) { confirmed++; survivors.add(c); }
            else if (v.isCorrect()) { corrected++; survivors.add(c); }
            else { discarded++; }
        }
        decisions.add("步骤2 证实 " + confirmed + " / 纠错 " + corrected
                + " / 废弃 " + discarded);

        // 步骤 3
        List<Cluster> clusters = step3Cluster(survivors, vectors);
        clusters = step3Merge(clusters, merge);
        decisions.add("步骤3 聚成 " + clusters.size() + " 类");

        // 步骤 4
        List<String> reps = new ArrayList<>();
        for (Cluster c : clusters) reps.add(c.representative);
        List<Generalized> generalized = step4Generalize(reps);
        decisions.add("步骤4 提炼 " + generalized.size() + " 条规则");

        // 步骤 5
        List<WikiPage> pages = step5BuildWiki(generalized, null);
        decisions.add("步骤5 建 " + pages.size() + " 个 wiki 页");

        // 步骤 6（对每个候选算重要度）
        for (Candidate c : survivors) {
            ImportanceInput in = new ImportanceInput(nowMs, 1, 1.0, 0, 0);
            double imp = step6Importance(in, nowMs);
            decisions.add("步骤6 " + c + " 重要度 " + String.format(Locale.US, "%.3f", imp)
                    + " → " + step6Decide(imp));
        }

        return new RunResult(candidates.size(), confirmed, corrected, discarded,
                clusters.size(), generalized.size(), pages.size(), decisions);
    }
}
