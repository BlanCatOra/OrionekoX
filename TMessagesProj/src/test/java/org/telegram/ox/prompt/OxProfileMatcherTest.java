package org.telegram.ox.prompt;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertNull;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

import java.util.ArrayList;
import java.util.List;

/**
 * P3-2：四维匹配。
 *
 * <p>验收：四个维度各至少 1 个用例 + 回退用例。
 */
public class OxProfileMatcherTest {

    private OxProfileMatcher.Context ctx(String provider, String model,
                                         String reasoning, String source) {
        return new OxProfileMatcher.Context(provider, model, reasoning, source);
    }

    private OxProfileMatcher.Rule rule(String profileId, String provider,
                                       String model, String reasoning, String source) {
        OxProfileMatcher.Rule r = new OxProfileMatcher.Rule(profileId);
        r.provider = provider;
        r.modelPattern = model;
        r.reasoningLevel = reasoning;
        r.source = source;
        return r;
    }

    // ── 1. 维度一：provider ──

    @Test
    public void providerMatchesExactly() {
        OxProfileMatcher.Rule r = rule("p1", "openai", "*", "*", "*");
        assertTrue("openai 应匹配",
                OxProfileMatcher.matches(r, ctx("openai", "gpt-4", "high", "chat")));
        assertFalse("anthropic 不该匹配",
                OxProfileMatcher.matches(r, ctx("anthropic", "gpt-4", "high", "chat")));
    }

    @Test
    public void providerIsCaseInsensitive() {
        OxProfileMatcher.Rule r = rule("p1", "OpenAI", "*", "*", "*");
        assertTrue("大小写不该影响",
                OxProfileMatcher.matches(r, ctx("openai", "m", "high", "chat")));
    }

    @Test
    public void emptyProviderMatchesAny() {
        OxProfileMatcher.Rule r = rule("p1", "", "*", "*", "*");
        assertTrue("空 provider 应匹配任意",
                OxProfileMatcher.matches(r, ctx("anything", "m", "high", "chat")));
    }

    // ── 2. 维度二：modelPattern ──

    @Test
    public void modelPatternExactMatch() {
        OxProfileMatcher.Rule r = rule("p1", "*", "gpt-4", "*", "*");
        assertTrue("gpt-4 应匹配",
                OxProfileMatcher.matches(r, ctx("openai", "gpt-4", "high", "chat")));
        assertFalse("gpt-4o 不该匹配",
                OxProfileMatcher.matches(r, ctx("openai", "gpt-4o", "high", "chat")));
    }

    @Test
    public void modelPatternWildcardSuffix() {
        OxProfileMatcher.Rule r = rule("p1", "*", "gpt-*", "*", "*");
        assertTrue("gpt-4 应匹配", OxProfileMatcher.matchModel("gpt-*", "gpt-4"));
        assertTrue("gpt-4o 应匹配", OxProfileMatcher.matchModel("gpt-*", "gpt-4o"));
        assertFalse("claude 不该匹配", OxProfileMatcher.matchModel("gpt-*", "claude-3"));
    }

    @Test
    public void modelPatternWildcardPrefix() {
        assertTrue("gpt-3.5-turbo 应匹配 *-turbo",
                OxProfileMatcher.matchModel("*-turbo", "gpt-3.5-turbo"));
        assertFalse("gpt-4 不该匹配 *-turbo",
                OxProfileMatcher.matchModel("*-turbo", "gpt-4"));
    }

    @Test
    public void modelPatternWildcardMiddle() {
        assertTrue("claude-3-opus 应匹配 claude-*-opus",
                OxProfileMatcher.matchModel("claude-*-opus", "claude-3-opus"));
        assertFalse("claude-3-sonnet 不该匹配",
                OxProfileMatcher.matchModel("claude-*-opus", "claude-3-sonnet"));
    }

    @Test
    public void modelPatternIsCaseInsensitive() {
        assertTrue("大小写不该影响",
                OxProfileMatcher.matchModel("GPT-*", "gpt-4"));
    }

    @Test
    public void modelPatternHandlesDotsLiterally() {
        // 点号应转义，不能当正则通配。
        assertTrue("gpt-3.5 应匹配", OxProfileMatcher.matchModel("gpt-3.5", "gpt-3.5"));
        assertFalse("gpt-3x5 不该匹配（点号不是通配）",
                OxProfileMatcher.matchModel("gpt-3.5", "gpt-3x5"));
    }

    // ── 3. 维度三：reasoningLevel ──

    @Test
    public void reasoningLevelMatches() {
        OxProfileMatcher.Rule r = rule("p1", "*", "*", "high", "*");
        assertTrue("high 应匹配",
                OxProfileMatcher.matches(r, ctx("openai", "m", "high", "chat")));
        assertFalse("low 不该匹配",
                OxProfileMatcher.matches(r, ctx("openai", "m", "low", "chat")));
    }

    @Test
    public void reasoningLevelIsCaseInsensitive() {
        OxProfileMatcher.Rule r = rule("p1", "*", "*", "HIGH", "*");
        assertTrue("大小写不该影响",
                OxProfileMatcher.matches(r, ctx("openai", "m", "high", "chat")));
    }

    // ── 4. 维度四：source ──

    @Test
    public void sourceMatches() {
        OxProfileMatcher.Rule r = rule("p1", "*", "*", "*", "voice");
        assertTrue("voice 应匹配",
                OxProfileMatcher.matches(r, ctx("openai", "m", "high", "voice")));
        assertFalse("chat 不该匹配",
                OxProfileMatcher.matches(r, ctx("openai", "m", "high", "chat")));
    }

    @Test
    public void allSourcesAreDefined() {
        assertEquals("应有 chat", "chat", OxProfileMatcher.SOURCE_CHAT);
        assertEquals("应有 workflow", "workflow", OxProfileMatcher.SOURCE_WORKFLOW);
        assertEquals("应有 voice", "voice", OxProfileMatcher.SOURCE_VOICE);
        assertEquals("应有 tool", "tool", OxProfileMatcher.SOURCE_TOOL);
    }

    // ── 5. 四维全命中 ──

    @Test
    public void allFourDimensionsMustMatch() {
        OxProfileMatcher.Rule r = rule("p1", "openai", "gpt-*", "high", "chat");
        assertTrue("四维全命中应匹配",
                OxProfileMatcher.matches(r, ctx("openai", "gpt-4", "high", "chat")));
        assertFalse("provider 不符不该匹配",
                OxProfileMatcher.matches(r, ctx("anthropic", "gpt-4", "high", "chat")));
        assertFalse("model 不符不该匹配",
                OxProfileMatcher.matches(r, ctx("openai", "claude-3", "high", "chat")));
        assertFalse("reasoning 不符不该匹配",
                OxProfileMatcher.matches(r, ctx("openai", "gpt-4", "low", "chat")));
        assertFalse("source 不符不该匹配",
                OxProfileMatcher.matches(r, ctx("openai", "gpt-4", "high", "voice")));
    }

    // ── 6. 回退链 ──

    @Test
    public void exactMatchWins() {
        List<OxProfileMatcher.Rule> rules = new ArrayList<>();
        rules.add(rule("exact", "openai", "gpt-4", "high", "chat"));
        OxProfileMatcher.Rule providerDefault = rule("provider-def", "openai", "*", "*", "*");
        providerDefault.isProviderDefault = true;
        rules.add(providerDefault);
        rules.add(rule("global", "*", "*", "*", "*"));

        OxProfileMatcher.Match m = OxProfileMatcher.find(rules,
                ctx("openai", "gpt-4", "high", "chat"));
        assertTrue("应匹配", m.isMatched());
        assertEquals("应命中 exact", "exact", m.profileId);
        assertTrue("应是精确匹配", m.isExact());
        assertFalse("不该是回退", m.isFallback());
    }

    @Test
    public void fallsBackToProviderDefault() {
        // P3-2 回退链第一级：服务商默认。
        List<OxProfileMatcher.Rule> rules = new ArrayList<>();
        rules.add(rule("exact", "openai", "gpt-4", "high", "chat"));
        OxProfileMatcher.Rule providerDefault = rule("provider-def", "openai", "*", "*", "*");
        providerDefault.isProviderDefault = true;
        rules.add(providerDefault);
        rules.add(rule("global", "*", "*", "*", "*"));

        // 上下文是 anthropic，exact 不匹配，provider-default 也不匹配（provider 不符）
        OxProfileMatcher.Match m = OxProfileMatcher.find(rules,
                ctx("anthropic", "claude-3", "high", "chat"));
        assertTrue("应匹配", m.isMatched());
        assertEquals("应回退到全局默认", "global", m.profileId);
        assertEquals("层级应是 global_default", "global_default", m.level);
    }

    @Test
    public void providerDefaultUsedWhenSameProvider() {
        List<OxProfileMatcher.Rule> rules = new ArrayList<>();
        rules.add(rule("exact", "openai", "gpt-4", "high", "chat"));
        OxProfileMatcher.Rule providerDefault = rule("provider-def", "openai", "*", "*", "*");
        providerDefault.isProviderDefault = true;
        rules.add(providerDefault);

        // 同服务商但模型不同 → 走服务商默认
        OxProfileMatcher.Match m = OxProfileMatcher.find(rules,
                ctx("openai", "gpt-4o", "high", "chat"));
        assertTrue("应匹配", m.isMatched());
        assertEquals("应命中服务商默认", "provider-def", m.profileId);
        assertEquals("层级应是 provider_default", "provider_default", m.level);
        assertTrue("应标记为回退", m.isFallback());
    }

    @Test
    public void fallsBackToGlobalDefault() {
        List<OxProfileMatcher.Rule> rules = new ArrayList<>();
        rules.add(rule("exact", "openai", "gpt-4", "high", "chat"));
        rules.add(rule("global", "*", "*", "*", "*"));

        OxProfileMatcher.Match m = OxProfileMatcher.find(rules,
                ctx("anthropic", "claude-3", "low", "voice"));
        assertTrue("应匹配", m.isMatched());
        assertEquals("应回退到全局", "global", m.profileId);
        assertEquals("层级应是 global_default", "global_default", m.level);
    }

    @Test
    public void returnsNoneWhenNothingMatches() {
        List<OxProfileMatcher.Rule> rules = new ArrayList<>();
        rules.add(rule("exact", "openai", "gpt-4", "high", "chat"));

        OxProfileMatcher.Match m = OxProfileMatcher.find(rules,
                ctx("anthropic", "claude-3", "low", "voice"));
        assertFalse("不该匹配", m.isMatched());
        assertEquals("层级应是 none", "none", m.level);
        assertNull("profileId 应是 null", m.profileId);
    }

    @Test
    public void emptyRulesReturnsNone() {
        OxProfileMatcher.Match m = OxProfileMatcher.find(new ArrayList<>(),
                ctx("openai", "gpt-4", "high", "chat"));
        assertFalse("空规则不该匹配", m.isMatched());
        assertEquals("层级应是 none", "none", m.level);
    }

    // ── 7. 优先级 ──

    @Test
    public void lowerPriorityWins() {
        List<OxProfileMatcher.Rule> rules = new ArrayList<>();
        OxProfileMatcher.Rule a = rule("a", "openai", "gpt-*", "*", "*");
        a.priority = 200;
        OxProfileMatcher.Rule b = rule("b", "openai", "gpt-*", "*", "*");
        b.priority = 50;
        rules.add(a);
        rules.add(b);

        OxProfileMatcher.Match m = OxProfileMatcher.find(rules,
                ctx("openai", "gpt-4", "high", "chat"));
        assertEquals("小 priority 应赢", "b", m.profileId);
    }

    @Test
    public void priorityTieKeepsFirst() {
        List<OxProfileMatcher.Rule> rules = new ArrayList<>();
        OxProfileMatcher.Rule a = rule("a", "openai", "gpt-*", "*", "*");
        a.priority = 100;
        OxProfileMatcher.Rule b = rule("b", "openai", "gpt-*", "*", "*");
        b.priority = 100;
        rules.add(a);
        rules.add(b);

        OxProfileMatcher.Match m = OxProfileMatcher.find(rules,
                ctx("openai", "gpt-4", "high", "chat"));
        assertNotNull("应匹配", m.profileId);
        // 稳定排序，第一个赢
        assertEquals("同优先级第一个赢", "a", m.profileId);
    }

    // ── 8. 通配判定 ──

    @Test
    public void isAnyDetectsWildcards() {
        assertTrue("null 是任意", OxProfileMatcher.isAny(null));
        assertTrue("空串是任意", OxProfileMatcher.isAny(""));
        assertTrue("空白是任意", OxProfileMatcher.isAny("   "));
        assertTrue("* 是任意", OxProfileMatcher.isAny("*"));
        assertFalse("具体值是具体", OxProfileMatcher.isAny("openai"));
    }

    @Test
    public void globalDefaultIsDetected() {
        OxProfileMatcher.Rule r = rule("g", "*", "*", "*", "*");
        assertTrue("四维全任意应是全局默认", r.isGlobalDefault());

        OxProfileMatcher.Rule r2 = rule("g", "openai", "*", "*", "*");
        assertFalse("有具体值不是全局默认", r2.isGlobalDefault());
    }

    // ── 9. 规则集序列化 ──

    @Test
    public void ruleSetRoundTrips() {
        OxProfileMatcher.RuleSet set = new OxProfileMatcher.RuleSet();
        set.add(rule("p1", "openai", "gpt-*", "high", "chat"));
        set.add(rule("p2", "anthropic", "*", "*", "voice"));

        org.json.JSONArray arr = set.toJson();
        assertEquals("应有 2 条", 2, arr.length());

        OxProfileMatcher.RuleSet back = OxProfileMatcher.RuleSet.fromJson(arr);
        assertEquals("应能导入 2 条", 2, back.size());
        assertNotNull("应能找到 p1", back.findByProfileId("p1"));
        assertEquals("p1 的 provider 应一致", "openai",
                back.findByProfileId("p1").provider);
    }

    @Test
    public void ruleSetRemoveWorks() {
        OxProfileMatcher.RuleSet set = new OxProfileMatcher.RuleSet();
        set.add(rule("p1", "*", "*", "*", "*"));
        set.add(rule("p2", "*", "*", "*", "*"));
        assertTrue("应能删", set.remove("p1"));
        assertEquals("应剩 1 条", 1, set.size());
        assertNull("p1 应找不到", set.findByProfileId("p1"));
    }

    @Test
    public void ruleSetSortedByPriority() {
        OxProfileMatcher.RuleSet set = new OxProfileMatcher.RuleSet();
        OxProfileMatcher.Rule a = rule("a", "*", "*", "*", "*");
        a.priority = 300;
        OxProfileMatcher.Rule b = rule("b", "*", "*", "*", "*");
        b.priority = 100;
        set.add(a);
        set.add(b);
        List<OxProfileMatcher.Rule> sorted = set.sorted();
        assertEquals("小 priority 应在前", "b", sorted.get(0).profileId);
    }

    // ── 10. 结果对象 ──

    @Test
    public void matchCarriesReason() {
        List<OxProfileMatcher.Rule> rules = new ArrayList<>();
        rules.add(rule("exact", "openai", "gpt-4", "high", "chat"));
        OxProfileMatcher.Match m = OxProfileMatcher.find(rules,
                ctx("openai", "gpt-4", "high", "chat"));
        assertNotNull("应有说明", m.reason);
        assertFalse("说明不该为空", m.reason.isEmpty());
        assertTrue("说明应含 provider", m.reason.contains("provider"));
    }

    @Test
    public void matchSerializesToJson() {
        List<OxProfileMatcher.Rule> rules = new ArrayList<>();
        rules.add(rule("exact", "openai", "gpt-4", "high", "chat"));
        OxProfileMatcher.Match m = OxProfileMatcher.find(rules,
                ctx("openai", "gpt-4", "high", "chat"));
        org.json.JSONObject o = m.toJson();
        assertEquals("profileId 应正确", "exact", o.optString("profile_id"));
        assertEquals("level 应正确", "exact", o.optString("level"));
    }

    @Test
    public void describeIsReadable() {
        OxProfileMatcher.Rule r = rule("p", "openai", "gpt-*", "high", "chat");
        String d = OxProfileMatcher.describe(r);
        assertTrue("应含 provider", d.contains("provider=openai"));
        assertTrue("应含 model", d.contains("model=gpt-*"));
        assertTrue("应含 reasoning", d.contains("reasoning=high"));
        assertTrue("应含 source", d.contains("source=chat"));
    }

    @Test
    public void describeShowsAnyForWildcards() {
        OxProfileMatcher.Rule r = rule("p", "*", "*", "*", "*");
        String d = OxProfileMatcher.describe(r);
        assertTrue("通配应显示「任意」", d.contains("任意"));
    }

    // ── 11. 上下文 ──

    @Test
    public void contextSerializesToJson() {
        OxProfileMatcher.Context c = ctx("openai", "gpt-4", "high", "chat");
        org.json.JSONObject o = c.toJson();
        assertEquals("provider 应正确", "openai", o.optString("provider"));
        assertEquals("model 应正确", "gpt-4", o.optString("model"));
        assertEquals("reasoning 应正确", "high", o.optString("reasoning_level"));
        assertEquals("source 应正确", "chat", o.optString("source"));
    }

    // ── 12. 源码级：四维 + 回退 ──

    @Test
    public void matcherImplementsFourDimensions() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/prompt/OxProfileMatcher.java");
        assertTrue("应有 provider 维度", src.contains("rule.provider"));
        assertTrue("应有 modelPattern 维度", src.contains("rule.modelPattern"));
        assertTrue("应有 reasoningLevel 维度", src.contains("rule.reasoningLevel"));
        assertTrue("应有 source 维度", src.contains("rule.source"));
    }

    @Test
    public void matcherImplementsFallbackChain() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/prompt/OxProfileMatcher.java");
        assertTrue("应有 exact 层级", src.contains("\"exact\""));
        assertTrue("应有 provider_default 层级", src.contains("\"provider_default\""));
        assertTrue("应有 global_default 层级", src.contains("\"global_default\""));
        assertTrue("应有 none 层级", src.contains("\"none\""));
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
