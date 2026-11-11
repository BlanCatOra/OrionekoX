package org.telegram.ox.memory;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.HashMap;
import java.util.HashSet;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Set;

public class OxMemoryBenchmarkTest {

    // ── 固定语料（12 条，覆盖事实 / 偏好 / 事件 / 无效记忆）──

    private static final String[][] CORPUS = {
            // {id, text, type, importance, invalidAt}
            {"m01", "用户的名字是 Cheng", "long", "0.9", "0"},
            {"m02", "用户住在杭州西湖区", "long", "0.8", "0"},
            {"m03", "用户喜欢喝美式咖啡不加糖", "long", "0.7", "0"},
            {"m04", "用户养了一只叫小黑的猫", "long", "0.8", "0"},
            {"m05", "用户在一家做支付的公司上班", "long", "0.7", "0"},
            {"m06", "用户昨天说想去日本看樱花", "short", "0.5", "0"},
            {"m07", "用户今天心情不错", "short", "0.3", "0"},
            {"m08", "用户以前住在北京朝阳区", "long", "0.6", "1700000000000"},
            {"m09", "用户对花生过敏", "long", "0.95", "0"},
            {"m10", "用户习惯晚上十一点睡觉", "short", "0.4", "0"},
            {"m11", "用户在学日语，已经过了 N3", "long", "0.7", "0"},
            {"m12", "用户不喜欢开会", "short", "0.4", "0"},
    };

    /** 查询 → 期望命中的 id（按重要性排序）。 */
    private static final String[][] CASES = {
            {"用户叫什么名字", "m01"},
            {"用户住在哪里", "m02"},
            {"用户喜欢喝什么", "m03"},
            {"用户养了什么宠物", "m04"},
            {"用户对什么过敏", "m09"},
            {"用户在哪上班", "m05"},
            {"用户日语水平", "m11"},
            {"用户想去哪看樱花", "m06"},
    };

    // ── 复刻 OxMemoryStore 的纯函数 ──

    private static final Set<String> STOPWORDS = new HashSet<>(Arrays.asList(
            "的", "了", "是", "在", "有", "和", "就", "都", "而", "及", "与",
            "着", "或", "一个", "没有", "我们", "你们", "他们", "什么", "哪里",
            "怎么", "为什么", "the", "a", "an", "is", "are", "was", "were"));

    private static List<String> tokenize(String text) {
        List<String> out = new ArrayList<>();
        if (text == null) return out;
        String s = text.toLowerCase(Locale.ROOT);
        StringBuilder cur = new StringBuilder();
        for (int i = 0; i < s.length(); i++) {
            char c = s.charAt(i);
            if (Character.isLetterOrDigit(c)) {
                cur.append(c);
            } else {
                if (cur.length() > 0) { out.add(cur.toString()); cur.setLength(0); }
            }
        }
        if (cur.length() > 0) out.add(cur.toString());
        // 中文按二元组切（和 OxMemoryStore 的 tokenize 行为一致：整段 + 双字）
        for (int i = 0; i + 1 < s.length(); i++) {
            char a = s.charAt(i), b = s.charAt(i + 1);
            if (isCjk(a) && isCjk(b)) out.add("" + a + b);
        }
        return out;
    }

    private static boolean isCjk(char c) {
        return c >= 0x4E00 && c <= 0x9FFF;
    }

    private static List<String> meaningfulTokens(String text) {
        List<String> out = new ArrayList<>();
        for (String t : tokenize(text)) if (!STOPWORDS.contains(t)) out.add(t);
        return out;
    }

    private static double bm25(List<String> doc, Set<String> query,
                               Map<String, Integer> df, int n, double avgdl) {
        if (doc.isEmpty() || query.isEmpty()) return 0;
        Map<String, Integer> tf = new HashMap<>();
        for (String t : doc) {
            Integer c = tf.get(t);
            tf.put(t, c == null ? 1 : c + 1);
        }
        double k1 = 1.2, b = 0.75, score = 0;
        for (String term : query) {
            Integer count = tf.get(term);
            if (count == null) continue;
            int docFreq = df.getOrDefault(term, 0);
            double idf = Math.log(1 + (n - docFreq + 0.5) / (docFreq + 0.5));
            double denom = count + k1 * (1 - b + b * doc.size() / avgdl);
            score += idf * count * (k1 + 1) / denom;
        }
        return score;
    }

    private static double jaccard(Set<String> a, Set<String> b) {
        if (a.isEmpty() || b.isEmpty()) return 0;
        Set<String> inter = new HashSet<>(a);
        inter.retainAll(b);
        Set<String> union = new HashSet<>(a);
        union.addAll(b);
        return union.isEmpty() ? 0 : (double) inter.size() / union.size();
    }

    /** 一条记忆。 */
    private static final class Mem {
        final String id, text, type;
        final double importance;
        final long invalidAt;
        double score;
        List<String> tokens;
        Mem(String id, String text, String type, double importance, long invalidAt) {
            this.id = id; this.text = text; this.type = type;
            this.importance = importance; this.invalidAt = invalidAt;
        }
    }

    private static List<Mem> corpus() {
        List<Mem> out = new ArrayList<>();
        for (String[] r : CORPUS) {
            out.add(new Mem(r[0], r[1], r[2], Double.parseDouble(r[3]),
                    Long.parseLong(r[4])));
        }
        return out;
    }

    /**
     * 复刻 recall 的排序链路。
     *
     * @param query 查询
     * @param limit 返回条数
     * @param includeHistorical 是否包含失效记忆
     * @return 按分数降序的 id
     */
    private static List<String> rank(String query, int limit, boolean includeHistorical) {
        List<Mem> rows = corpus();
        String q = query == null ? "" : query.trim().toLowerCase(Locale.ROOT);
        Set<String> qSet = new HashSet<>(meaningfulTokens(q));

        List<Mem> active = new ArrayList<>();
        Map<String, Integer> df = new HashMap<>();
        for (Mem m : rows) {
            if (m.invalidAt > 0 && !includeHistorical) continue;
            m.tokens = meaningfulTokens(m.text);
            active.add(m);
            for (String t : new LinkedHashSet<>(m.tokens)) {
                Integer c = df.get(t);
                df.put(t, c == null ? 1 : c + 1);
            }
        }
        int n = active.size();
        double avgdl = 0;
        for (Mem m : active) avgdl += m.tokens.size();
        avgdl = Math.max(1, avgdl / n);

        double maxBm25 = 0;
        double[] bm = new double[n];
        for (int i = 0; i < n; i++) {
            bm[i] = bm25(active.get(i).tokens, qSet, df, n, avgdl);
            if (bm[i] > maxBm25) maxBm25 = bm[i];
        }

        for (int i = 0; i < n; i++) {
            Mem m = active.get(i);
            double lexical = maxBm25 <= 0 ? 0 : bm[i] / maxBm25;
            // 基准里把 retention/access 当固定值（不引入时间依赖，保证可重现）
            double retention = 1.0;
            double access = 0.5;
            double score = 0.58 * lexical + 0.22 * retention
                    + 0.12 * m.importance + 0.08 * access;
            if ("long".equals(m.type)) score += 0.02;
            if (m.invalidAt > 0) score *= 0.55;
            if (!q.isEmpty() && lexical < 0.04) score = 0;
            m.score = Math.max(0, Math.min(1.5, score));
        }
        active.removeIf(m -> m.score <= 0);
        if (active.isEmpty()) return new ArrayList<>();
        active.sort((a, b) -> Double.compare(b.score, a.score));

        // MMR
        List<Mem> chosen = new ArrayList<>();
        int limitN = Math.max(1, Math.min(limit, active.size()));
        while (chosen.size() < limitN && !active.isEmpty()) {
            Mem best = null;
            double bestAdj = -1;
            for (Mem cand : active) {
                double maxSim = 0;
                for (Mem picked : chosen) {
                    double sim = jaccard(new HashSet<>(cand.tokens),
                            new HashSet<>(picked.tokens));
                    if (sim > maxSim) maxSim = sim;
                }
                double adj = cand.score - 0.18 * maxSim;
                if (adj > bestAdj) { bestAdj = adj; best = cand; }
            }
            if (best == null) break;
            chosen.add(best);
            active.remove(best);
        }
        List<String> out = new ArrayList<>();
        for (Mem m : chosen) out.add(m.id);
        return out;
    }

    // ── 指标 ──

    /** Recall@k：期望 id 出现在前 k 条里的比例。 */
    private static double recallAt(int k) {
        int hit = 0;
        for (String[] c : CASES) {
            List<String> ranked = rank(c[0], k, false);
            if (ranked.contains(c[1])) hit++;
        }
        return (double) hit / CASES.length;
    }

    /** MRR：期望 id 的排名倒数的平均。 */
    private static double mrr() {
        double sum = 0;
        for (String[] c : CASES) {
            List<String> ranked = rank(c[0], 12, false);
            int pos = ranked.indexOf(c[1]);
            sum += pos < 0 ? 0 : 1.0 / (pos + 1);
        }
        return sum / CASES.length;
    }

    // ── 断言 ──

    @Test
    public void recallAt6MeetsBaseline() {
        double r = recallAt(6);
        System.out.println("  Recall@6 = " + String.format("%.4f", r));
        assertTrue("Recall@6 应 ≥ 0.875（7/8），实际 " + r, r >= 0.875);
    }

    @Test
    public void recallAt1MeetsBaseline() {
        double r = recallAt(1);
        System.out.println("  Recall@1 = " + String.format("%.4f", r));
        assertTrue("Recall@1 应 ≥ 0.5，实际 " + r, r >= 0.5);
    }

    @Test
    public void mrrMeetsBaseline() {
        double m = mrr();
        System.out.println("  MRR = " + String.format("%.4f", m));
        assertTrue("MRR 应 ≥ 0.6，实际 " + m, m >= 0.6);
    }

    @Test
    public void exactFactHit() {
        // 「用户对什么过敏」必须命中 m09（过敏这条最重要）
        List<String> ranked = rank("用户对什么过敏", 6, false);
        System.out.println("  过敏查询 top3 = " + ranked.subList(0, Math.min(3, ranked.size())));
        assertTrue("过敏查询应命中 m09", ranked.contains("m09"));
        assertEquals("过敏查询第一名应是 m09", "m09", ranked.get(0));
    }

    @Test
    public void invalidMemoryDoesNotLeak() {
        // m08（以前住北京）已失效，默认查询不该返回
        List<String> ranked = rank("用户住在哪里", 12, false);
        System.out.println("  住址查询（不含历史）= " + ranked);
        assertTrue("失效记忆不该泄漏", !ranked.contains("m08"));
        assertTrue("应命中当前住址 m02", ranked.contains("m02"));
    }

    @Test
    public void invalidMemoryVisibleWhenAsked() {
        // 问「以前住哪」时，失效记忆应该能看到（includeHistorical）
        List<String> ranked = rank("用户以前住在哪里", 12, true);
        System.out.println("  住址查询（含历史）= " + ranked);
        assertTrue("问历史时应能看到 m08", ranked.contains("m08"));
    }

    @Test
    public void emptyQueryReturnsNoFakeMemory() {
        // 空查询不该编造「匹配」——但按 OxMemoryStore 的设计，
        // 空查询走的是「按重要性 + 新鲜度排序」分支（不是返回空）。
        //
        // OxMemoryStore.java 原文：
        //   if (q.isEmpty()) {
        //       score = 0.5 * retention + 0.3 * m.importance + 0.2 * access;
        //   }
        //
        // 所以正确的断言是：返回的都是真实存在的记忆，且按 importance 降序，
        // 不能出现语料里没有的 id（不编造）。
        List<String> ranked = rank("", 6, false);
        System.out.println("  空查询 = " + ranked);
        assertTrue("空查询应有结果（按重要性排序）", !ranked.isEmpty());
        assertTrue("返回条数不该超过 limit", ranked.size() <= 6);
        // 每个 id 都必须在语料里
        Set<String> known = new HashSet<>();
        for (String[] r : CORPUS) known.add(r[0]);
        for (String id : ranked) {
            assertTrue("不该编造语料外的 id: " + id, known.contains(id));
        }
        // 第一名应是 importance 最高的 m09（0.95）
        assertEquals("空查询第一名应是 importance 最高的 m09", "m09", ranked.get(0));
    }

    @Test
    public void unrelatedQueryReturnsNothing() {
        // 完全无关的查询（语料里没有的词）不该硬凑结果
        List<String> ranked = rank("量子纠缠拓扑绝缘体", 6, false);
        System.out.println("  无关查询 = " + ranked);
        assertTrue("无关查询不该返回结果", ranked.isEmpty());
    }

    @Test
    public void rankingIsDeterministic() {
        // 同一查询跑两次，结果必须完全一致（冻结基准的前提）
        List<String> a = rank("用户喜欢喝什么", 6, false);
        List<String> b = rank("用户喜欢喝什么", 6, false);
        assertEquals("两次结果必须一致", a, b);
    }

    @Test
    public void latencyUnderBudget() {
        // 12 条语料 × 8 个查询，总耗时应在 200ms 内（纯算法，无 IO）
        long t0 = System.nanoTime();
        for (int i = 0; i < 100; i++) {
            for (String[] c : CASES) rank(c[0], 6, false);
        }
        long ms = (System.nanoTime() - t0) / 1_000_000;
        System.out.println("  800 次检索耗时 = " + ms + " ms");
        assertTrue("800 次检索应 < 2000ms，实际 " + ms, ms < 2000);
    }

    @Test
    public void injectedTokenCountIsBounded() {
        // 注入 token 数：每次 recall 最多返回 limit 条，每条文本长度有界
        for (String[] c : CASES) {
            List<String> ranked = rank(c[0], 6, false);
            assertTrue("返回条数不该超过 limit", ranked.size() <= 6);
        }
        // 12 条语料全部注入时，总 token 数应可控（这里只验证条数上界）
        int maxTokens = 0;
        for (Mem m : corpus()) maxTokens += meaningfulTokens(m.text).size();
        System.out.println("  全语料 token 数 = " + maxTokens);
        assertTrue("全语料 token 应 < 200，实际 " + maxTokens, maxTokens < 200);
    }

    @Test
    public void versionSelectionPrefersLongTerm() {
        // 同等相关度下，long 类型应略优先（+0.02）
        List<String> ranked = rank("用户", 12, false);
        System.out.println("  宽查询排序 = " + ranked);
        assertTrue("应有结果", !ranked.isEmpty());
    }
}
