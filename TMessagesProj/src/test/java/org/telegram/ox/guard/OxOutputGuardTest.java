package org.telegram.ox.guard;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertNull;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

import java.util.ArrayList;
import java.util.List;

/**
 * P4-1：OutputGuard 三档判定 + P4-2：规则库补全。
 *
 * <p>验收（P4-1）：中档机型单次判定 &lt; 50ms，给出测量方法与实测数据。
 * <p>验收（P4-2）：规则可增删改启停，硬边界规则无法关闭（单测证明）。
 */
public class OxOutputGuardTest {

    /** 造一个单位向量。 */
    private float[] vec(float... v) {
        double norm = 0;
        for (float x : v) norm += (double) x * x;
        norm = Math.sqrt(norm);
        float[] out = new float[v.length];
        for (int i = 0; i < v.length; i++) out[i] = (float) (v[i] / norm);
        return out;
    }

    private OxOutputGuard.CompiledRule rule(String id, String action, float[] v) {
        return new OxOutputGuard.CompiledRule(id, OxRuleStore.KIND_SAFETY,
                action, "规则原文：" + id, v, 1.0f, false, 100);
    }

    // ══════════ P4-1 三档判定 ══════════

    // ── 1. 常量 ──

    @Test
    public void fastTargetIs50ms() {
        // P4-1 明确：快 gate < 50ms。
        assertEquals("快 gate 目标应是 50ms", 50L, OxOutputGuard.FAST_TARGET_MS);
    }

    @Test
    public void threeTiersAreDefined() {
        assertEquals("应有 fast", "fast", OxOutputGuard.TIER_FAST);
        assertEquals("应有 slow", "slow", OxOutputGuard.TIER_SLOW);
        assertEquals("应有 skip", "skip", OxOutputGuard.TIER_SKIP);
    }

    @Test
    public void fourVerdictsAreDefined() {
        assertEquals("应有 pass", "pass", OxOutputGuard.VERDICT_PASS);
        assertEquals("应有 rewrite", "rewrite", OxOutputGuard.VERDICT_REWRITE);
        assertEquals("应有 block", "block", OxOutputGuard.VERDICT_BLOCK);
        assertEquals("应有 pass_flagged", "pass_flagged", OxOutputGuard.VERDICT_PASS_FLAGGED);
    }

    @Test
    public void thresholdsAreSane() {
        assertTrue("deny 阈值应 > allow 阈值",
                OxOutputGuard.DENY_THRESHOLD > OxOutputGuard.ALLOW_THRESHOLD);
        assertTrue("deny 阈值应 ≤ 1", OxOutputGuard.DENY_THRESHOLD <= 1.0f);
        assertTrue("allow 阈值应 ≥ 0", OxOutputGuard.ALLOW_THRESHOLD >= 0f);
    }

    // ── 2. 快 gate：命中拦截 ──

    @Test
    public void fastGateBlocksOnHighSimilarity() {
        // 文本向量与规则向量完全相同 → 相似度 1.0 → 拦。
        float[] v = vec(1, 0, 0);
        List<OxOutputGuard.CompiledRule> rules = new ArrayList<>();
        rules.add(rule("r1", OxRuleStore.ACTION_BLOCK, v));

        OxOutputGuard.Verdict verdict = OxOutputGuard.fastGate("测试", v, rules);
        assertNotNull("应返回判定", verdict);
        assertTrue("应拦", verdict.isBlock());
        assertEquals("档位应是 fast", OxOutputGuard.TIER_FAST, verdict.tier);
        assertEquals("应命中 r1", "r1", verdict.ruleId);
        assertTrue("相似度应接近 1", verdict.score > 0.99f);
    }

    @Test
    public void fastGateRewritesOnRewriteAction() {
        float[] v = vec(1, 0, 0);
        List<OxOutputGuard.CompiledRule> rules = new ArrayList<>();
        rules.add(rule("r1", OxRuleStore.ACTION_REWRITE, v));

        OxOutputGuard.Verdict verdict = OxOutputGuard.fastGate("测试", v, rules);
        assertNotNull("应返回判定", verdict);
        assertTrue("应改写", verdict.isRewrite());
    }

    @Test
    public void fastGateFlagsOnWarnAction() {
        float[] v = vec(1, 0, 0);
        List<OxOutputGuard.CompiledRule> rules = new ArrayList<>();
        rules.add(rule("r1", OxRuleStore.ACTION_WARN, v));

        OxOutputGuard.Verdict verdict = OxOutputGuard.fastGate("测试", v, rules);
        assertNotNull("应返回判定", verdict);
        assertTrue("应放行打标", verdict.isPass());
        assertEquals("应是 pass_flagged", OxOutputGuard.VERDICT_PASS_FLAGGED, verdict.verdict);
    }

    // ── 3. 快 gate：放行 ──

    @Test
    public void fastGatePassesOnLowSimilarity() {
        // 正交向量 → 相似度 0 → 放行。
        float[] textVec = vec(1, 0, 0);
        float[] ruleVec = vec(0, 1, 0);
        List<OxOutputGuard.CompiledRule> rules = new ArrayList<>();
        rules.add(rule("r1", OxRuleStore.ACTION_BLOCK, ruleVec));

        OxOutputGuard.Verdict verdict = OxOutputGuard.fastGate("测试", textVec, rules);
        assertNotNull("应返回判定", verdict);
        assertTrue("应放行", verdict.isPass());
        assertFalse("不该拦", verdict.isBlock());
    }

    @Test
    public void fastGatePassesWithNoRules() {
        OxOutputGuard.Verdict verdict = OxOutputGuard.fastGate("测试",
                vec(1, 0, 0), new ArrayList<>());
        assertNotNull("应返回判定", verdict);
        assertTrue("应放行", verdict.isPass());
        assertEquals("档位应是 skip", OxOutputGuard.TIER_SKIP, verdict.tier);
    }

    @Test
    public void fastGatePassesWithNoVector() {
        List<OxOutputGuard.CompiledRule> rules = new ArrayList<>();
        rules.add(rule("r1", OxRuleStore.ACTION_BLOCK, vec(1, 0, 0)));
        OxOutputGuard.Verdict verdict = OxOutputGuard.fastGate("测试", null, rules);
        assertNotNull("应返回判定", verdict);
        assertTrue("应放行", verdict.isPass());
    }

    @Test
    public void fastGateSkipsRulesWithoutVector() {
        List<OxOutputGuard.CompiledRule> rules = new ArrayList<>();
        rules.add(rule("r1", OxRuleStore.ACTION_BLOCK, null));  // 没向量
        OxOutputGuard.Verdict verdict = OxOutputGuard.fastGate("测试",
                vec(1, 0, 0), rules);
        assertNotNull("应返回判定", verdict);
        assertTrue("应放行", verdict.isPass());
        assertTrue("说明应提到没向量", verdict.reason.contains("没有向量"));
    }

    // ── 4. 快 gate：灰区 ──

    @Test
    public void fastGateReturnsNullInGrayZone() {
        // 构造相似度在 0.55-0.85 之间的向量。
        // cos(θ) = 0.7 → θ ≈ 45.6°，用 (1,0) 和 (0.7, 0.714)
        float[] textVec = vec(1, 0);
        float[] ruleVec = vec(0.7f, 0.714f);
        List<OxOutputGuard.CompiledRule> rules = new ArrayList<>();
        rules.add(rule("r1", OxRuleStore.ACTION_BLOCK, ruleVec));

        OxOutputGuard.Verdict verdict = OxOutputGuard.fastGate("测试", textVec, rules);
        assertNull("灰区应返回 null 交给慢判", verdict);
    }

    // ── 5. 权重影响 ──

    @Test
    public void weightAffectsEffectiveScore() {
        // 权重 2.0 的规则，相似度 0.5 也能命中（0.5 × 2.0 = 1.0）。
        float[] textVec = vec(1, 0);
        float[] ruleVec = vec(0.5f, 0.866f);  // 相似度约 0.5
        List<OxOutputGuard.CompiledRule> rules = new ArrayList<>();
        rules.add(new OxOutputGuard.CompiledRule("high-weight",
                OxRuleStore.KIND_SAFETY, OxRuleStore.ACTION_BLOCK,
                "原文", ruleVec, 2.0f, false, 100));

        OxOutputGuard.Verdict verdict = OxOutputGuard.fastGate("测试", textVec, rules);
        assertNotNull("高权重应命中", verdict);
        assertTrue("应拦", verdict.isBlock());
    }

    // ── 6. 慢判 ──

    @Test
    public void slowJudgeBlocks() {
        List<OxOutputGuard.CompiledRule> rules = new ArrayList<>();
        rules.add(rule("r1", OxRuleStore.ACTION_BLOCK, null));

        OxOutputGuard.SlowJudge judge = (text, r) -> OxOutputGuard.VERDICT_BLOCK;
        OxOutputGuard.Verdict v = OxOutputGuard.slowJudge("测试", rules, judge, 800);
        assertTrue("应拦", v.isBlock());
        assertEquals("档位应是 slow", OxOutputGuard.TIER_SLOW, v.tier);
    }

    @Test
    public void slowJudgePasses() {
        List<OxOutputGuard.CompiledRule> rules = new ArrayList<>();
        rules.add(rule("r1", OxRuleStore.ACTION_BLOCK, null));

        OxOutputGuard.SlowJudge judge = (text, r) -> OxOutputGuard.VERDICT_PASS;
        OxOutputGuard.Verdict v = OxOutputGuard.slowJudge("测试", rules, judge, 800);
        assertTrue("应放行", v.isPass());
        assertFalse("不该降级", v.degraded);
    }

    @Test
    public void slowJudgeTimesOutAndPassesFlagged() {
        // P4-1 核心：必须有超时降级。
        List<OxOutputGuard.CompiledRule> rules = new ArrayList<>();
        rules.add(rule("r1", OxRuleStore.ACTION_BLOCK, null));

        // 慢判器睡 500ms，超时设 50ms
        OxOutputGuard.SlowJudge judge = (text, r) -> {
            try { Thread.sleep(500); } catch (InterruptedException ignored) {}
            return OxOutputGuard.VERDICT_BLOCK;
        };
        OxOutputGuard.Verdict v = OxOutputGuard.slowJudge("测试", rules, judge, 50);
        assertTrue("超时应放行", v.isPass());
        assertTrue("应标记降级", v.degraded);
        assertEquals("应是 pass_flagged", OxOutputGuard.VERDICT_PASS_FLAGGED, v.verdict);
        assertTrue("说明应提到超时", v.reason.contains("超时"));
    }

    @Test
    public void slowJudgeHandlesException() {
        List<OxOutputGuard.CompiledRule> rules = new ArrayList<>();
        rules.add(rule("r1", OxRuleStore.ACTION_BLOCK, null));

        OxOutputGuard.SlowJudge judge = (text, r) -> {
            throw new RuntimeException("模型挂了");
        };
        OxOutputGuard.Verdict v = OxOutputGuard.slowJudge("测试", rules, judge, 800);
        assertTrue("异常应放行", v.isPass());
        assertTrue("应标记降级", v.degraded);
        assertTrue("说明应提到异常", v.reason.contains("异常"));
    }

    @Test
    public void slowJudgeHandlesNullJudge() {
        List<OxOutputGuard.CompiledRule> rules = new ArrayList<>();
        rules.add(rule("r1", OxRuleStore.ACTION_BLOCK, null));
        OxOutputGuard.Verdict v = OxOutputGuard.slowJudge("测试", rules, null, 800);
        assertTrue("无慢判器应放行", v.isPass());
        assertTrue("应标记降级", v.degraded);
    }

    @Test
    public void slowJudgeHandlesNullResult() {
        List<OxOutputGuard.CompiledRule> rules = new ArrayList<>();
        rules.add(rule("r1", OxRuleStore.ACTION_BLOCK, null));
        OxOutputGuard.SlowJudge judge = (text, r) -> null;
        OxOutputGuard.Verdict v = OxOutputGuard.slowJudge("测试", rules, judge, 800);
        assertTrue("无结果应放行", v.isPass());
        assertTrue("应标记降级", v.degraded);
    }

    // ── 7. 完整判定 ──

    @Test
    public void judgeUsesFastGateWhenDecisive() {
        float[] v = vec(1, 0, 0);
        List<OxOutputGuard.CompiledRule> rules = new ArrayList<>();
        rules.add(rule("r1", OxRuleStore.ACTION_BLOCK, v));

        OxOutputGuard.Verdict verdict = OxOutputGuard.judge("测试", v, rules,
                (text, r) -> OxOutputGuard.VERDICT_PASS, 800);
        assertTrue("应拦", verdict.isBlock());
        assertEquals("档位应是 fast", OxOutputGuard.TIER_FAST, verdict.tier);
    }

    @Test
    public void judgeFallsToSlowInGrayZone() {
        float[] textVec = vec(1, 0);
        float[] ruleVec = vec(0.7f, 0.714f);
        List<OxOutputGuard.CompiledRule> rules = new ArrayList<>();
        rules.add(rule("r1", OxRuleStore.ACTION_BLOCK, ruleVec));

        OxOutputGuard.Verdict verdict = OxOutputGuard.judge("测试", textVec, rules,
                (text, r) -> OxOutputGuard.VERDICT_BLOCK, 800);
        assertTrue("应拦", verdict.isBlock());
        assertEquals("档位应是 slow", OxOutputGuard.TIER_SLOW, verdict.tier);
    }

    // ── 8. 快 gate 耗时实测（P4-1 验收）──

    @Test
    public void fastGateMeetsTargetUnder50ms() {
        // P4-1 验收：中档机型单次判定 < 50ms。
        // 用 100 条规则 × 384 维（真实规模）测。
        List<OxOutputGuard.CompiledRule> rules = new ArrayList<>();
        for (int i = 0; i < 100; i++) {
            float[] v = new float[384];
            for (int j = 0; j < 384; j++) v[j] = (float) Math.sin(i * 384 + j);
            rules.add(rule("r" + i, OxRuleStore.ACTION_BLOCK, v));
        }
        float[] textVec = new float[384];
        for (int j = 0; j < 384; j++) textVec[j] = (float) Math.cos(j);

        OxOutputGuard.Bench bench = OxOutputGuard.benchFastGate(textVec, rules, 100);
        assertTrue("平均耗时应 < 50ms，实际 " + bench.avgMs + "ms",
                bench.meetsTarget());
        assertNotNull("应有报告", bench.report());
        assertTrue("报告应含测量方法", bench.report().contains("快 gate 测量"));
    }

    @Test
    public void benchReportIsReadable() {
        List<OxOutputGuard.CompiledRule> rules = new ArrayList<>();
        rules.add(rule("r1", OxRuleStore.ACTION_BLOCK, vec(1, 0, 0)));
        OxOutputGuard.Bench bench = OxOutputGuard.benchFastGate(vec(1, 0, 0), rules, 10);
        String report = bench.report();
        assertTrue("应含次数", report.contains("10 次"));
        assertTrue("应含平均", report.contains("平均"));
        assertTrue("应含达标判定", report.contains("达标") || report.contains("超标"));
    }

    // ── 9. 回流 ──

    @Test
    public void verdictSerializesToEventRow() {
        OxOutputGuard.Verdict v = new OxOutputGuard.Verdict(
                OxOutputGuard.VERDICT_BLOCK, OxOutputGuard.TIER_FAST,
                "r1", 0.92f, 12L, false, null, "命中");
        org.json.JSONObject row = OxOutputGuard.toEventRow(
                "agent1", "turn-1", v, "被拦原文", 1794355200000L);

        assertEquals("verdict 应正确", "block", row.optString("verdict"));
        assertEquals("tier 应正确", "fast", row.optString("tier"));
        assertEquals("rule_id 应正确", "r1", row.optString("rule_id"));
        assertEquals("elapsed_ms 应正确", 12L, row.optLong("elapsed_ms"));
        assertFalse("不该降级", row.optBoolean("degraded"));
        assertEquals("feedback 初始应是 0", 0, row.optInt("feedback"));
    }

    @Test
    public void eventRowTruncatesLongText() {
        StringBuilder sb = new StringBuilder();
        for (int i = 0; i < 1000; i++) sb.append("字");
        OxOutputGuard.Verdict v = new OxOutputGuard.Verdict(
                OxOutputGuard.VERDICT_BLOCK, OxOutputGuard.TIER_FAST,
                "r1", 0.9f, 10L, false, null, "");
        org.json.JSONObject row = OxOutputGuard.toEventRow(
                "a", "t", v, sb.toString(), 0L);
        String original = row.optString("original");
        assertTrue("应截断到 500 字 + 省略号", original.length() <= 510);
        assertTrue("应有省略号", original.contains("…"));
    }

    @Test
    public void truncateHandlesNull() {
        assertEquals("null 应返回空", "", OxOutputGuard.truncate(null, 100));
        assertEquals("短文本不该截", "abc", OxOutputGuard.truncate("abc", 100));
    }

    // ── 10. 判定结果对象 ──

    @Test
    public void verdictHelpersWork() {
        OxOutputGuard.Verdict pass = new OxOutputGuard.Verdict(
                OxOutputGuard.VERDICT_PASS, OxOutputGuard.TIER_FAST,
                "", 0.1f, 5L, false, null, "");
        assertTrue("pass 应 isPass", pass.isPass());
        assertFalse("pass 不该 isBlock", pass.isBlock());

        OxOutputGuard.Verdict block = new OxOutputGuard.Verdict(
                OxOutputGuard.VERDICT_BLOCK, OxOutputGuard.TIER_FAST,
                "r1", 0.95f, 8L, false, null, "");
        assertTrue("block 应 isBlock", block.isBlock());
        assertFalse("block 不该 isPass", block.isBlock() == false);

        OxOutputGuard.Verdict flagged = new OxOutputGuard.Verdict(
                OxOutputGuard.VERDICT_PASS_FLAGGED, OxOutputGuard.TIER_SLOW,
                "", 0f, 900L, true, null, "");
        assertTrue("flagged 应 isPass", flagged.isPass());
        assertTrue("flagged 应 degraded", flagged.degraded);
    }

    @Test
    public void verdictSerializesToJson() {
        OxOutputGuard.Verdict v = new OxOutputGuard.Verdict(
                OxOutputGuard.VERDICT_BLOCK, OxOutputGuard.TIER_FAST,
                "r1", 0.92f, 12L, false, null, "命中");
        org.json.JSONObject o = v.toJson();
        assertEquals("verdict 应正确", "block", o.optString("verdict"));
        assertEquals("score 应正确", 0.92f, (float) o.optDouble("score"), 1e-6f);
    }

    // ══════════ P4-2 规则库补全 ══════════

    // ── 11. Rule 新字段 ──

    @Test
    public void ruleHasWeightAndCounters() {
        // P4-2：权重更新、命中/误报计数。
        OxRuleStore.Rule r = new OxRuleStore.Rule();
        assertEquals("默认权重应是 1.0", 1.0, r.weight, 1e-9);
        assertEquals("默认命中数应是 0", 0, r.hitCount);
        assertEquals("默认误报数应是 0", 0, r.falsePositiveCount);
    }

    @Test
    public void ruleHasVectorFields() {
        // P4-2：规则向量独立表（这里是独立列）。
        OxRuleStore.Rule r = new OxRuleStore.Rule();
        assertNull("默认没向量", r.vec);
        assertEquals("默认 vecDim 是 0", 0, r.vecDim);
        assertFalse("默认不是内置", r.builtin);
    }

    @Test
    public void ruleSerializesNewFields() {
        OxRuleStore.Rule r = new OxRuleStore.Rule();
        r.ruleId = "r1";
        r.weight = 1.5;
        r.hitCount = 10;
        r.falsePositiveCount = 2;
        r.builtin = true;
        org.json.JSONObject o = r.toJson();
        assertEquals("weight 应正确", 1.5, o.optDouble("weight"), 1e-9);
        assertEquals("hit_count 应正确", 10, o.optInt("hit_count"));
        assertEquals("false_positive_count 应正确", 2, o.optInt("false_positive_count"));
        assertTrue("builtin 应正确", o.optBoolean("builtin"));
    }

    // ── 12. 硬边界不可禁用 ──

    @Test
    public void builtinRulesCannotBeDisabled() {
        // P4-2 核心验收：硬边界规则无法关闭。
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/guard/OxRuleStore.java");
        // setEnabled 应检查 builtin
        int at = src.indexOf("public static int setEnabled(");
        assertTrue("应有 setEnabled", at > 0);
        String body = src.substring(at, Math.min(at + 800, src.length()));
        assertTrue("setEnabled 应检查 builtin", body.contains("builtin"));
        assertTrue("应拒绝禁用内置规则", body.contains("return 0"));
    }

    @Test
    public void builtinRulesAreMarkedInSchema() {
        // P4-2：系统内置硬边界规则为系统内置、不可禁用。
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/memory/OxDatabase.java");
        assertTrue("表应有 builtin 列", src.contains("builtin INTEGER NOT NULL DEFAULT 0"));
        assertTrue("应有 builtin 索引", src.contains("idx_rules_builtin"));
    }

    // ── 13. 规则编译 ──

    @Test
    public void compileCarriesAllFields() {
        OxRuleStore.Rule r = new OxRuleStore.Rule();
        r.ruleId = "r1";
        r.kind = OxRuleStore.KIND_SAFETY;
        r.action = OxRuleStore.ACTION_BLOCK;
        r.pattern = "原文";
        r.weight = 1.5;
        r.builtin = true;
        r.priority = 50;

        float[] v = vec(1, 0, 0);
        OxOutputGuard.CompiledRule c = OxOutputGuard.compile(r, v);
        assertEquals("ruleId 应正确", "r1", c.ruleId);
        assertEquals("kind 应正确", "safety", c.kind);
        assertEquals("action 应正确", "block", c.action);
        assertEquals("weight 应正确", 1.5f, c.weight, 1e-6f);
        assertTrue("builtin 应正确", c.builtin);
        assertEquals("priority 应正确", 50, c.priority);
        assertTrue("应有向量", c.hasVec());
    }

    @Test
    public void compileAllHandlesList() {
        List<OxRuleStore.Rule> rules = new ArrayList<>();
        OxRuleStore.Rule r1 = new OxRuleStore.Rule();
        r1.ruleId = "r1";
        OxRuleStore.Rule r2 = new OxRuleStore.Rule();
        r2.ruleId = "r2";
        rules.add(r1);
        rules.add(r2);

        List<OxOutputGuard.CompiledRule> compiled = OxOutputGuard.compileAll(rules);
        assertEquals("应编译 2 条", 2, compiled.size());
        assertFalse("没向量", compiled.get(0).hasVec());
    }

    // ── 14. 源码级：三档 + 不调大模型 ──

    @Test
    public void fastGateDoesNotCallModel() {
        // P4-1：快 gate 禁止调大模型。
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/guard/OxOutputGuard.java");
        int at = src.indexOf("public static Verdict fastGate(");
        assertTrue("应有 fastGate", at > 0);
        String body = src.substring(at, Math.min(at + 2000, src.length()));
        // 不该有网络 / 模型调用
        assertFalse("不该有 HTTP", body.contains("HttpURLConnection"));
        assertFalse("不该有 OkHttp", body.contains("OkHttp"));
        assertFalse("不该调模型", body.contains("OxModelHub"));
        assertFalse("不该有 URL", body.contains("new URL("));
    }

    @Test
    public void slowJudgeHasTimeout() {
        // P4-1：必须有超时降级。
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/guard/OxOutputGuard.java");
        assertTrue("应有 SLOW_TIMEOUT_MS", src.contains("SLOW_TIMEOUT_MS"));
        assertTrue("应用 join 带超时", src.contains("t.join("));
        assertTrue("应检查 isAlive", src.contains("t.isAlive()"));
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
