package org.telegram.ox.memory.dreaming;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertNull;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;

/**
 * P5-2：Dreaming 六步。
 *
 * <p>验收：六步各自可独立调用，有单测。
 */
public class OxDreamingStepsTest {

    private static final long NOW = 1794355200000L;  // 2026-11-11 00:00:00 UTC
    private static final long DAY = 86_400_000L;

    private OxDreamingSteps.Turn turn(long id, String text, boolean sealed) {
        return new OxDreamingSteps.Turn(id, text, sealed);
    }

    private OxDreamingSteps.NoteIn note(long id, String publicId, String text,
                                        double importance, int recall, String conflicts) {
        return new OxDreamingSteps.NoteIn(id, publicId, text, importance, recall, conflicts);
    }

    private float[] vec(float... v) {
        double norm = 0;
        for (float x : v) norm += (double) x * x;
        norm = Math.sqrt(norm);
        float[] out = new float[v.length];
        for (int i = 0; i < v.length; i++) out[i] = (float) (v[i] / norm);
        return out;
    }

    // ══════════ 步骤 1：选候选 ══════════

    @Test
    public void step1SelectsUnprocessedTurns() {
        List<OxDreamingSteps.Turn> turns = Arrays.asList(
                turn(1, "未处理的对话", false),
                turn(2, "已封存的对话", true),
                turn(3, "另一条未处理", false));
        List<OxDreamingSteps.Candidate> out = OxDreamingSteps.step1SelectCandidates(
                turns, new ArrayList<>(), 0);

        assertEquals("应选 2 条未处理", 2, out.size());
        assertEquals("类型应是未处理对话", OxDreamingSteps.CANDIDATE_UNPROCESSED_TURN,
                out.get(0).kind);
        assertTrue("应来自 ox_turns", out.get(0).table.equals("ox_turns"));
    }

    @Test
    public void step1SelectsLowConfidenceNotes() {
        List<OxDreamingSteps.NoteIn> notes = Arrays.asList(
                note(1, "p1", "低置信内容", 0.2, 0, ""),
                note(2, "p2", "高置信内容", 0.9, 0, ""));
        List<OxDreamingSteps.Candidate> out = OxDreamingSteps.step1SelectCandidates(
                new ArrayList<>(), notes, 0);

        assertEquals("应选 1 条低置信", 1, out.size());
        assertEquals("类型应是低置信", OxDreamingSteps.CANDIDATE_LOW_CONFIDENCE,
                out.get(0).kind);
    }

    @Test
    public void step1SelectsConflictNotes() {
        List<OxDreamingSteps.NoteIn> notes = Arrays.asList(
                note(1, "p1", "冲突内容", 0.8, 0, "p2"),
                note(2, "p2", "正常内容", 0.8, 0, ""));
        List<OxDreamingSteps.Candidate> out = OxDreamingSteps.step1SelectCandidates(
                new ArrayList<>(), notes, 0);

        assertEquals("应选 1 条冲突", 1, out.size());
        assertEquals("类型应是冲突", OxDreamingSteps.CANDIDATE_CONFLICT, out.get(0).kind);
        assertTrue("说明应提到冲突对象", out.get(0).reason.contains("p2"));
    }

    @Test
    public void step1SelectsHighRecallNotes() {
        List<OxDreamingSteps.NoteIn> notes = Arrays.asList(
                note(1, "p1", "高频内容", 0.8, 5, ""),
                note(2, "p2", "低频内容", 0.8, 1, ""));
        List<OxDreamingSteps.Candidate> out = OxDreamingSteps.step1SelectCandidates(
                new ArrayList<>(), notes, 0);

        assertEquals("应选 1 条高频", 1, out.size());
        assertEquals("类型应是高频召回", OxDreamingSteps.CANDIDATE_HIGH_RECALL,
                out.get(0).kind);
    }

    @Test
    public void step1RespectsLimit() {
        List<OxDreamingSteps.Turn> turns = new ArrayList<>();
        for (int i = 0; i < 20; i++) turns.add(turn(i, "对话" + i, false));
        List<OxDreamingSteps.Candidate> out = OxDreamingSteps.step1SelectCandidates(
                turns, new ArrayList<>(), 5);
        assertEquals("应限到 5 条", 5, out.size());
    }

    @Test
    public void step1HandlesEmpty() {
        List<OxDreamingSteps.Candidate> out = OxDreamingSteps.step1SelectCandidates(
                new ArrayList<>(), new ArrayList<>(), 0);
        assertTrue("空输入应返回空", out.isEmpty());
    }

    // ══════════ 步骤 2：回放验真 ══════════

    @Test
    public void step2ConfirmsWhenSupported() {
        OxDreamingSteps.Candidate c = new OxDreamingSteps.Candidate(
                OxDreamingSteps.CANDIDATE_UNPROCESSED_TURN, "ox_turns", 1,
                "用户喜欢猫", "未处理", 0.5);
        List<String> history = Arrays.asList("用户喜欢猫", "今天天气好");

        OxDreamingSteps.VerifyResult v = OxDreamingSteps.step2Verify(c, history, NOW);
        assertTrue("应证实", v.isConfirm());
        assertNull("证实不该有纠错文本", v.correctedText);
    }

    @Test
    public void step2CorrectsWhenContradicted() {
        OxDreamingSteps.Candidate c = new OxDreamingSteps.Candidate(
                OxDreamingSteps.CANDIDATE_UNPROCESSED_TURN, "ox_turns", 1,
                "用户喜欢猫", "未处理", 0.5);
        List<String> history = Arrays.asList("用户不喜欢猫");

        OxDreamingSteps.VerifyResult v = OxDreamingSteps.step2Verify(c, history, NOW);
        assertTrue("应纠错", v.isCorrect());
        assertNotNull("应有纠错文本", v.correctedText);
        assertNotNull("应写 provenance", v.newProvenance);
        assertTrue("provenance 应含时间", v.newProvenance.contains("verified_at"));
    }

    @Test
    public void step2DiscardsWhenNoSupport() {
        OxDreamingSteps.Candidate c = new OxDreamingSteps.Candidate(
                OxDreamingSteps.CANDIDATE_UNPROCESSED_TURN, "ox_turns", 1,
                "完全无关的内容", "未处理", 0.5);
        List<String> history = Arrays.asList("今天天气好", "明天要下雨");

        OxDreamingSteps.VerifyResult v = OxDreamingSteps.step2Verify(c, history, NOW);
        assertTrue("应废弃", v.isDiscard());
    }

    @Test
    public void step2DiscardsWhenNoHistory() {
        OxDreamingSteps.Candidate c = new OxDreamingSteps.Candidate(
                OxDreamingSteps.CANDIDATE_UNPROCESSED_TURN, "ox_turns", 1,
                "内容", "未处理", 0.5);
        OxDreamingSteps.VerifyResult v = OxDreamingSteps.step2Verify(
                c, new ArrayList<>(), NOW);
        assertTrue("没历史应废弃", v.isDiscard());
    }

    @Test
    public void step2DetectsContradiction() {
        assertTrue("有否定词差异应判矛盾",
                OxDreamingSteps.looksContradicting("用户喜欢猫", "用户不喜欢猫"));
        assertFalse("都没否定词不该矛盾",
                OxDreamingSteps.looksContradicting("用户喜欢猫", "用户喜欢狗"));
    }

    // ══════════ 步骤 3：去重合并 ══════════

    @Test
    public void step3ClustersSimilarItems() {
        List<OxDreamingSteps.Candidate> cands = Arrays.asList(
                new OxDreamingSteps.Candidate("t", "ox_turns", 1, "内容A", "", 0.5),
                new OxDreamingSteps.Candidate("t", "ox_turns", 2, "内容B", "", 0.5),
                new OxDreamingSteps.Candidate("t", "ox_turns", 3, "内容C", "", 0.5));
        // 前两个相似，第三个正交
        List<float[]> vectors = Arrays.asList(
                vec(1, 0, 0), vec(1, 0.01f, 0), vec(0, 1, 0));

        List<OxDreamingSteps.Cluster> clusters = OxDreamingSteps.step3Cluster(cands, vectors);
        assertEquals("应聚成 2 类", 2, clusters.size());
        assertEquals("第一类应有 2 条", 2, clusters.get(0).size());
        assertEquals("第二类应有 1 条", 1, clusters.get(1).size());
    }

    @Test
    public void step3ClustersAllDistinct() {
        List<OxDreamingSteps.Candidate> cands = Arrays.asList(
                new OxDreamingSteps.Candidate("t", "ox_turns", 1, "A", "", 0.5),
                new OxDreamingSteps.Candidate("t", "ox_turns", 2, "B", "", 0.5));
        List<float[]> vectors = Arrays.asList(vec(1, 0), vec(0, 1));

        List<OxDreamingSteps.Cluster> clusters = OxDreamingSteps.step3Cluster(cands, vectors);
        assertEquals("正交应聚成 2 类", 2, clusters.size());
    }

    @Test
    public void step3ClusterThresholdIs085() {
        // P5-2：阈值 0.85。
        assertEquals("阈值应是 0.85", 0.85f, OxDreamingSteps.CLUSTER_THRESHOLD, 1e-6f);
    }

    @Test
    public void step3HandlesNoVectors() {
        List<OxDreamingSteps.Candidate> cands = Arrays.asList(
                new OxDreamingSteps.Candidate("t", "ox_turns", 1, "A", "", 0.5),
                new OxDreamingSteps.Candidate("t", "ox_turns", 2, "B", "", 0.5));
        List<OxDreamingSteps.Cluster> clusters = OxDreamingSteps.step3Cluster(cands, null);
        assertEquals("没向量应各成 1 类", 2, clusters.size());
    }

    @Test
    public void step3HandlesEmpty() {
        assertTrue("空输入应返回空",
                OxDreamingSteps.step3Cluster(new ArrayList<>(), null).isEmpty());
    }

    @Test
    public void step3MergeWithJudge() {
        List<OxDreamingSteps.Candidate> cands = Arrays.asList(
                new OxDreamingSteps.Candidate("t", "ox_turns", 1, "短", "", 0.5),
                new OxDreamingSteps.Candidate("t", "ox_turns", 2, "更长的内容", "", 0.5));
        List<float[]> vectors = Arrays.asList(vec(1, 0), vec(1, 0.01f));
        List<OxDreamingSteps.Cluster> clusters = OxDreamingSteps.step3Cluster(cands, vectors);
        assertEquals("应聚成 1 类", 1, clusters.size());

        // 小模型说该合并
        List<OxDreamingSteps.Cluster> merged = OxDreamingSteps.step3Merge(
                clusters, (a, b) -> true);
        assertEquals("合并后仍是 1 类", 1, merged.size());
        assertEquals("应有 2 条", 2, merged.get(0).size());
    }

    @Test
    public void step3MergeRejectsWhenJudgeSaysNo() {
        List<OxDreamingSteps.Candidate> cands = Arrays.asList(
                new OxDreamingSteps.Candidate("t", "ox_turns", 1, "短", "", 0.5),
                new OxDreamingSteps.Candidate("t", "ox_turns", 2, "更长的内容", "", 0.5));
        List<float[]> vectors = Arrays.asList(vec(1, 0), vec(1, 0.01f));
        List<OxDreamingSteps.Cluster> clusters = OxDreamingSteps.step3Cluster(cands, vectors);

        // 小模型说不该合并
        List<OxDreamingSteps.Cluster> merged = OxDreamingSteps.step3Merge(
                clusters, (a, b) -> false);
        assertEquals("不合并应拆成 2 类", 2, merged.size());
    }

    @Test
    public void step3MergeHandlesJudgeTimeout() {
        List<OxDreamingSteps.Candidate> cands = Arrays.asList(
                new OxDreamingSteps.Candidate("t", "ox_turns", 1, "短", "", 0.5),
                new OxDreamingSteps.Candidate("t", "ox_turns", 2, "更长的内容", "", 0.5));
        List<float[]> vectors = Arrays.asList(vec(1, 0), vec(1, 0.01f));
        List<OxDreamingSteps.Cluster> clusters = OxDreamingSteps.step3Cluster(cands, vectors);

        // 小模型返回 null（超时）→ 保守不合并
        List<OxDreamingSteps.Cluster> merged = OxDreamingSteps.step3Merge(
                clusters, (a, b) -> null);
        assertEquals("超时应保守不合并", 2, merged.size());
    }

    // ══════════ 步骤 4：提炼泛化 ══════════

    @Test
    public void step4GeneralizesRepeatedTopic() {
        // 同一主题出现 3 次 → 提炼
        List<String> texts = Arrays.asList(
                "用户喜欢喝咖啡。",
                "用户喜欢喝咖啡。",
                "用户喜欢喝咖啡。");
        List<OxDreamingSteps.Generalized> out = OxDreamingSteps.step4Generalize(texts);
        assertEquals("应提炼 1 条", 1, out.size());
        assertEquals("支持数应是 3", 3, out.get(0).supportCount);
        assertTrue("置信度应 1.0", out.get(0).confidence > 0.99);
    }

    @Test
    public void step4SkipsBelowThreshold() {
        // 只出现 2 次 → 不提炼
        List<String> texts = Arrays.asList(
                "用户喜欢喝咖啡。",
                "用户喜欢喝咖啡。",
                "另一件完全不同的事。");
        List<OxDreamingSteps.Generalized> out = OxDreamingSteps.step4Generalize(texts);
        assertTrue("不足 3 次不该提炼", out.isEmpty());
    }

    @Test
    public void step4ThresholdIsThree() {
        assertEquals("阈值应是 3", 3, OxDreamingSteps.GENERALIZE_MIN_REPEAT);
    }

    @Test
    public void step4HandlesEmpty() {
        assertTrue("空输入应返回空",
                OxDreamingSteps.step4Generalize(new ArrayList<>()).isEmpty());
    }

    @Test
    public void step4TopicExtraction() {
        assertEquals("应取前 6 字去标点", "用户喜欢喝咖",
                OxDreamingSteps.topicOf("用户喜欢喝咖啡。"));
        assertEquals("短文本原样", "短",
                OxDreamingSteps.topicOf("短"));
    }

    // ══════════ 步骤 5：建 wiki ══════════

    @Test
    public void step5BuildsWikiPages() {
        List<OxDreamingSteps.Generalized> g = Arrays.asList(
                new OxDreamingSteps.Generalized("咖啡", "用户喜欢喝咖啡", 3, 0.8),
                new OxDreamingSteps.Generalized("猫", "用户养了一只猫", 4, 0.9));
        List<OxDreamingSteps.WikiPage> pages = OxDreamingSteps.step5BuildWiki(g, null);
        assertEquals("应建 2 页", 2, pages.size());
        assertEquals("标题应是主题", "咖啡", pages.get(0).title);
        assertEquals("正文应是规则", "用户喜欢喝咖啡", pages.get(0).body);
        assertTrue("pageId 应有前缀", pages.get(0).pageId.startsWith("wiki-"));
    }

    @Test
    public void step5CarriesSourceIds() {
        List<OxDreamingSteps.Generalized> g = Arrays.asList(
                new OxDreamingSteps.Generalized("咖啡", "规则", 3, 0.8));
        List<OxDreamingSteps.WikiPage> pages = OxDreamingSteps.step5BuildWiki(
                g, Arrays.asList("note-p1"));
        assertEquals("应带来源", 1, pages.get(0).sourceNoteIds.size());
        assertEquals("来源应是 note-p1", "note-p1", pages.get(0).sourceNoteIds.get(0));
    }

    @Test
    public void step5HandlesEmpty() {
        assertTrue("空输入应返回空",
                OxDreamingSteps.step5BuildWiki(new ArrayList<>(), null).isEmpty());
    }

    @Test
    public void step5SlugIsAsciiSafe() {
        String slug = OxDreamingSteps.slug("咖啡");
        assertTrue("slug 应非空", !slug.isEmpty());
        for (int i = 0; i < slug.length(); i++) {
            assertTrue("slug 应是 ASCII", slug.charAt(i) < 128);
        }
    }

    // ══════════ 步骤 6：升降级 ══════════

    @Test
    public void step6FormulaIsProduct() {
        // P5-2：重要度 = 最近度 × 召回频率 × 用户权重 × 成功率
        OxDreamingSteps.ImportanceInput in = new OxDreamingSteps.ImportanceInput(
                NOW, 10, 1.0, 10, 0);  // 刚访问、召回 10 次、权重 1、成功率 1
        double imp = OxDreamingSteps.step6Importance(in, NOW);
        // recency=1, frequency=1, weight=1, success=1 → 1.0
        assertEquals("应接近 1.0", 1.0, imp, 0.01);
    }

    @Test
    public void step6RecencyDecays() {
        // 30 天衰减一半
        double now = OxDreamingSteps.recency(NOW, NOW);
        double d30 = OxDreamingSteps.recency(NOW - 30 * DAY, NOW);
        double d60 = OxDreamingSteps.recency(NOW - 60 * DAY, NOW);

        assertEquals("刚访问应是 1", 1.0, now, 1e-6);
        assertEquals("30 天应是 0.5", 0.5, d30, 1e-6);
        assertEquals("60 天应是 0.333", 1.0 / 3, d60, 1e-3);
    }

    @Test
    public void step6FrequencyCapsAtTen() {
        // 召回 10 次 → 1.0；20 次也是 1.0
        OxDreamingSteps.ImportanceInput in10 = new OxDreamingSteps.ImportanceInput(
                NOW, 10, 1.0, 10, 0);
        OxDreamingSteps.ImportanceInput in20 = new OxDreamingSteps.ImportanceInput(
                NOW, 20, 1.0, 10, 0);
        assertEquals("10 次和 20 次应一样",
                OxDreamingSteps.step6Importance(in10, NOW),
                OxDreamingSteps.step6Importance(in20, NOW), 1e-6);
    }

    @Test
    public void step6SuccessRate() {
        assertEquals("全命中应是 1", 1.0,
                OxDreamingSteps.successRate(10, 0), 1e-6);
        assertEquals("全误报应是 0", 0.0,
                OxDreamingSteps.successRate(0, 10), 1e-6);
        assertEquals("一半应是 0.5", 0.5,
                OxDreamingSteps.successRate(5, 5), 1e-6);
        assertEquals("没数据应是 0.5", 0.5,
                OxDreamingSteps.successRate(0, 0), 1e-6);
    }

    @Test
    public void step6UserWeightIsClamped() {
        // 权重夹到 0-2
        OxDreamingSteps.ImportanceInput high = new OxDreamingSteps.ImportanceInput(
                NOW, 10, 5.0, 10, 0);
        assertEquals("权重应夹到 2", 2.0, high.userWeight, 1e-6);

        OxDreamingSteps.ImportanceInput neg = new OxDreamingSteps.ImportanceInput(
                NOW, 10, -1.0, 10, 0);
        assertEquals("负权重应夹到 0", 0.0, neg.userWeight, 1e-6);
    }

    @Test
    public void step6DecideActions() {
        assertEquals("高重要度应升级", "promote", OxDreamingSteps.step6Decide(0.8));
        assertEquals("中重要度应保持", "keep", OxDreamingSteps.step6Decide(0.5));
        assertEquals("低重要度应降级", "demote", OxDreamingSteps.step6Decide(0.1));
        assertEquals("边界 0.7 应升级", "promote", OxDreamingSteps.step6Decide(0.7));
        assertEquals("边界 0.2 应降级", "demote", OxDreamingSteps.step6Decide(0.2));
    }

    @Test
    public void step6ImportanceIsClamped() {
        // 极端输入也不该超过 1
        OxDreamingSteps.ImportanceInput in = new OxDreamingSteps.ImportanceInput(
                NOW, 100, 2.0, 100, 0);
        double imp = OxDreamingSteps.step6Importance(in, NOW);
        assertTrue("应 ≤ 1", imp <= 1.0);
        assertTrue("应 ≥ 0", imp >= 0.0);
    }

    // ══════════ 六步串联 ══════════

    @Test
    public void runAllExecutesAllSixSteps() {
        List<OxDreamingSteps.Turn> turns = Arrays.asList(
                turn(1, "用户喜欢喝咖啡", false),
                turn(2, "用户喜欢喝咖啡", false),
                turn(3, "用户喜欢喝咖啡", false));
        List<OxDreamingSteps.NoteIn> notes = new ArrayList<>();
        List<String> history = Arrays.asList("用户喜欢喝咖啡");

        OxDreamingSteps.RunResult r = OxDreamingSteps.runAll(
                turns, notes, history, null, null, 0, NOW);

        assertNotNull("应有结果", r);
        assertEquals("候选应是 3", 3, r.candidates);
        assertTrue("应有证实", r.confirmed > 0);
        assertTrue("应有聚类", r.clusters > 0);
        assertFalse("应有决策记录", r.decisions.isEmpty());
        assertTrue("决策应有 6 步", r.decisions.size() >= 6);
    }

    @Test
    public void runAllLogLineIsReadable() {
        OxDreamingSteps.RunResult r = OxDreamingSteps.runAll(
                Arrays.asList(turn(1, "内容", false)),
                new ArrayList<>(), Arrays.asList("内容"), null, null, 0, NOW);
        String line = r.toLogLine();
        assertTrue("应含候选", line.contains("候选"));
        assertTrue("应含证实", line.contains("证实"));
        assertTrue("应含 wiki", line.contains("wiki"));
    }

    @Test
    public void runAllSerializesToJson() {
        OxDreamingSteps.RunResult r = OxDreamingSteps.runAll(
                Arrays.asList(turn(1, "内容", false)),
                new ArrayList<>(), Arrays.asList("内容"), null, null, 0, NOW);
        org.json.JSONObject o = r.toJson();
        assertEquals("candidates 应正确", 1, o.optInt("candidates"));
        assertTrue("应有 clusters 字段", o.has("clusters"));
    }

    // ══════════ 常量 ══════════

    @Test
    public void constantsAreSane() {
        assertEquals("聚类阈值 0.85", 0.85f, OxDreamingSteps.CLUSTER_THRESHOLD, 1e-6f);
        assertEquals("高频召回阈值 3", 3, OxDreamingSteps.HIGH_RECALL_COUNT);
        assertEquals("低置信阈值 0.4", 0.4, OxDreamingSteps.LOW_CONFIDENCE, 1e-6);
        assertEquals("提炼阈值 3", 3, OxDreamingSteps.GENERALIZE_MIN_REPEAT);
    }

    @Test
    public void candidateSerializesToJson() {
        OxDreamingSteps.Candidate c = new OxDreamingSteps.Candidate(
                "t", "ox_turns", 42, "内容", "原因", 0.5);
        org.json.JSONObject o = c.toJson();
        assertEquals("kind 应正确", "t", o.optString("kind"));
        assertEquals("id 应正确", 42L, o.optLong("id"));
        assertEquals("text 应正确", "内容", o.optString("text"));
    }

    @Test
    public void wikiPageSerializesToJson() {
        OxDreamingSteps.WikiPage p = new OxDreamingSteps.WikiPage(
                "wiki-1", "标题", "正文",
                Arrays.asList("a"), Arrays.asList("n1"), 0.8);
        org.json.JSONObject o = p.toJson();
        assertEquals("pageId 应正确", "wiki-1", o.optString("page_id"));
        assertEquals("应有 links", 1, o.optJSONArray("links").length());
        assertEquals("应有 source", 1, o.optJSONArray("source_note_ids").length());
    }

    @Test
    public void generalizedSerializesToJson() {
        OxDreamingSteps.Generalized g = new OxDreamingSteps.Generalized(
                "主题", "规则", 3, 0.8);
        org.json.JSONObject o = g.toJson();
        assertEquals("topic 应正确", "主题", o.optString("topic"));
        assertEquals("support 应正确", 3, o.optInt("support_count"));
    }

    // ══════════ 源码级：六步独立 ══════════

    @Test
    public void sixStepsAreIndependentMethods() {
        // P5-2 验收：六步各自可独立调用。
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/memory/dreaming/OxDreamingSteps.java");
        assertTrue("应有 step1", src.contains("public static List<Candidate> step1SelectCandidates("));
        assertTrue("应有 step2", src.contains("public static VerifyResult step2Verify("));
        assertTrue("应有 step3", src.contains("public static List<Cluster> step3Cluster("));
        assertTrue("应有 step4", src.contains("public static List<Generalized> step4Generalize("));
        assertTrue("应有 step5", src.contains("public static List<WikiPage> step5BuildWiki("));
        assertTrue("应有 step6", src.contains("public static double step6Importance("));
    }

    @Test
    public void stepsArePureFunctions() {
        // 纯函数：不碰数据库、不碰 IO。
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/memory/dreaming/OxDreamingSteps.java");
        assertFalse("不该碰 SQLiteDatabase", src.contains("SQLiteDatabase"));
        assertFalse("不该碰 ContentValues", src.contains("ContentValues"));
        assertFalse("不该 import java.io", src.contains("import java.io."));
    }

    private String read(String rel) {
        for (String base : new String[]{"", "../", "../../"}) {
            try {
                return new String(java.nio.file.Files.readAllBytes(
                        java.nio.file.Paths.get(base + rel)),
                        java.nio.charset.StandardCharsets.UTF_8);
            } catch (Throwable ignored) {
                // 试下一个 base
            }
        }
        return "";
    }
}
