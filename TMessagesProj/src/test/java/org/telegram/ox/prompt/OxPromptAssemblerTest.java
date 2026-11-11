package org.telegram.ox.prompt;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

import java.util.ArrayList;
import java.util.List;

/**
 * P3-3：组装器纯函数 + P3-4：端点能力表。
 *
 * <p>验收（P3-3）：相同输入相同输出；三种端点能力组合下语义顺序一致。
 * <p>验收（P3-4）：单测覆盖三种能力组合。
 */
public class OxPromptAssemblerTest {

    private static final long NOW = 1794355200000L;  // 2026-11-11 00:00:00 UTC

    private OxPromptProfile profile() {
        OxPromptProfile p = new OxPromptProfile("p1", "测试配置");
        p.setBlock("system", "你是 {{char}}。今天是 {{date}}。");
        p.setBlock("persona", "温和、直接。");
        p.setBlock("world", "现代都市。");
        p.setBlock("memory_core", "用户叫小明。");
        p.setBlock("memory_top", "{{memory_top}}");
        p.setBlock("tools", "可用工具：read_file。");
        p.setBlock("examples", "示例：用户问好，你回答。");
        p.setBlock("style", "少用形容词。");
        p.setBlock("guard", "不输出违法内容。");
        p.setBlock("post_world", "补充：{{user}} 是程序员。");
        p.setBlock("user", "{{user}}：你好");
        return p;
    }

    private OxPromptAssembler.Input input(OxEndpointCapability.Capability cap) {
        return new OxPromptAssembler.Input(
                profile(),
                new ArrayList<>(),
                "用户叫小明。",
                "上次聊了天气。",
                "你好",
                "小明",
                "小助手",
                NOW,
                128000,
                cap);
    }

    // ══════════════ P3-3 组装器 ══════════════

    // ── 1. 纯函数：相同输入相同输出 ──

    @Test
    public void sameInputProducesSameOutput() {
        // P3-3 核心验收。
        OxPromptAssembler.Input in = input(OxEndpointCapability.Capability.full());
        OxPromptAssembler.Result a = OxPromptAssembler.assemble(in);
        OxPromptAssembler.Result b = OxPromptAssembler.assemble(in);

        assertEquals("消息数应一致", a.messages.size(), b.messages.size());
        assertEquals("总 token 应一致", a.totalTokens, b.totalTokens);
        for (int i = 0; i < a.messages.size(); i++) {
            assertEquals("第 " + i + " 条 role 应一致",
                    a.messages.get(i).role, b.messages.get(i).role);
            assertEquals("第 " + i + " 条 content 应一致",
                    a.messages.get(i).content, b.messages.get(i).content);
            assertEquals("第 " + i + " 条 block 应一致",
                    a.messages.get(i).block, b.messages.get(i).block);
        }
    }

    @Test
    public void assembleIsDeterministicAcrossCalls() {
        // 调 10 次，结果全一样。
        OxPromptAssembler.Input in = input(OxEndpointCapability.Capability.full());
        String first = OxPromptAssembler.assemble(in).toPreviewText();
        for (int i = 0; i < 10; i++) {
            assertEquals("第 " + i + " 次应一致",
                    first, OxPromptAssembler.assemble(in).toPreviewText());
        }
    }

    // ── 2. 11 个块按固定顺序 ──

    @Test
    public void blocksFollowFixedOrder() {
        OxPromptAssembler.Result r = OxPromptAssembler.assemble(
                input(OxEndpointCapability.Capability.full()));
        List<String> order = OxPromptAssembler.semanticOrder(r);
        // 应按 BLOCK_ORDER 的顺序
        int lastIdx = -1;
        for (String key : order) {
            int idx = OxPromptProfile.BLOCK_ORDER.indexOf(key);
            assertTrue("块 " + key + " 顺序不对", idx > lastIdx);
            lastIdx = idx;
        }
    }

    @Test
    public void allElevenBlocksAreAssembled() {
        OxPromptAssembler.Result r = OxPromptAssembler.assemble(
                input(OxEndpointCapability.Capability.full()));
        assertEquals("应有 11 个块", 11, r.messages.size());
    }

    @Test
    public void emptyBlocksAreSkipped() {
        OxPromptProfile p = new OxPromptProfile("p", "n");
        p.setBlock("system", "S");
        // 其他块不设
        OxPromptAssembler.Input in = new OxPromptAssembler.Input(
                p, new ArrayList<>(), "", "", "U", "u", "c",
                NOW, 128000, OxEndpointCapability.Capability.full());
        OxPromptAssembler.Result r = OxPromptAssembler.assemble(in);
        // system + user（user 来自 userInput）
        assertEquals("应只 2 个块", 2, r.messages.size());
    }

    // ── 3. 模板变量 ──

    @Test
    public void variablesAreReplaced() {
        String out = OxPromptAssembler.applyVariables(
                "{{user}} 和 {{char}} 在 {{date}}",
                "小明", "小助手", "", NOW);
        assertTrue("应替换 user", out.contains("小明"));
        assertTrue("应替换 char", out.contains("小助手"));
        assertTrue("应替换 date", out.contains("2026-11-11"));
        assertFalse("不该留 {{user}}", out.contains("{{user}}"));
        assertFalse("不该留 {{char}}", out.contains("{{char}}"));
        assertFalse("不该留 {{date}}", out.contains("{{date}}"));
    }

    @Test
    public void memoryTopVariableIsReplaced() {
        String out = OxPromptAssembler.applyVariables(
                "记忆：{{memory_top}}", "u", "c", "上次聊了天气", NOW);
        assertTrue("应替换 memory_top", out.contains("上次聊了天气"));
        assertFalse("不该留 {{memory_top}}", out.contains("{{memory_top}}"));
    }

    @Test
    public void missingVariablesUseDefaults() {
        // P3-3：缺值时不留变量名。
        String out = OxPromptAssembler.applyVariables(
                "{{user}} 和 {{char}}", "", "", "", NOW);
        assertFalse("不该留 {{user}}", out.contains("{{user}}"));
        assertFalse("不该留 {{char}}", out.contains("{{char}}"));
        assertTrue("应用默认「用户」", out.contains("用户"));
        assertTrue("应用默认「助手」", out.contains("助手"));
    }

    @Test
    public void unknownVariablesAreStripped() {
        // 任何残留的 {{xxx}} 都清掉。
        String out = OxPromptAssembler.applyVariables(
                "A{{unknown_var}}B", "u", "c", "", NOW);
        assertFalse("不该留未知变量", out.contains("{{unknown_var}}"));
        assertEquals("应只剩 AB", "AB", out);
    }

    @Test
    public void unknownVariablesAreStrippedWithoutRegexError() {
        // 真机抓到的 bug：正则里 } 没转义，Pattern 报 Syntax error。
        // 这条测试锁住它——任何残留的 {{xxx}} 都要能被清掉且不抛异常。
        String[] templates = {
                "A{{unknown}}B",
                "{{a}}{{b}}{{c}}",
                "前缀 {{x_1}} 后缀",
                "{{}}",              // 空变量名
                "{{123}}",           // 数字开头
                "{{a-b}}",           // 含横线
                "正常文本没有变量",
        };
        for (String t : templates) {
            try {
                String out = OxPromptAssembler.applyVariables(t, "u", "c", "", NOW);
                assertNotNull("不该返回 null：" + t, out);
                assertFalse("不该留 {{ 残留：" + t, out.contains("{{"));
            } catch (Throwable e) {
                throw new AssertionError("模板「" + t + "」抛异常：" + e.getMessage(), e);
            }
        }
    }

    @Test
    public void dateIsUtcFormatted() {
        assertEquals("应格式化成 yyyy-MM-dd", "2026-11-11",
                OxPromptAssembler.formatDate(NOW));
        assertEquals("0 应返回空串", "", OxPromptAssembler.formatDate(0));
    }

    // ── 4. token 估算 ──

    @Test
    public void estimateTokensForChinese() {
        assertEquals("5 汉字 ≈ 5 token", 5,
                OxPromptAssembler.estimateTokens("你好世界啊"));
    }

    @Test
    public void estimateTokensForEnglish() {
        assertEquals("8 字符 ≈ 2 token", 2,
                OxPromptAssembler.estimateTokens("abcdefgh"));
    }

    @Test
    public void estimateTokensHandlesEmpty() {
        assertEquals("null 应是 0", 0, OxPromptAssembler.estimateTokens(null));
        assertEquals("空串应是 0", 0, OxPromptAssembler.estimateTokens(""));
    }

    // ── 5. 截断优先级 ──

    @Test
    public void examplesAreTruncatedFirst() {
        // P3-3：先截示例。
        OxPromptProfile p = new OxPromptProfile("p", "n");
        p.setBlock("system", "系统提示");
        p.setBlock("examples", repeat("示例内容", 200));
        p.setBlock("post_world", repeat("世界信息", 200));

        OxPromptAssembler.Input in = new OxPromptAssembler.Input(
                p, new ArrayList<>(), "", "", "U", "u", "c",
                NOW, 100, OxEndpointCapability.Capability.full());
        OxPromptAssembler.Result r = OxPromptAssembler.assemble(in);

        assertTrue("examples 应被截", r.truncatedBlocks.contains("examples"));
        assertFalse("system 不该被截", r.truncatedBlocks.contains("system"));
    }

    @Test
    public void postWorldIsTruncatedSecond() {
        OxPromptProfile p = new OxPromptProfile("p", "n");
        p.setBlock("system", "系统提示");
        p.setBlock("examples", repeat("示例内容", 100));
        p.setBlock("post_world", repeat("世界信息", 300));

        OxPromptAssembler.Input in = new OxPromptAssembler.Input(
                p, new ArrayList<>(), "", "", "U", "u", "c",
                NOW, 100, OxEndpointCapability.Capability.full());
        OxPromptAssembler.Result r = OxPromptAssembler.assemble(in);

        assertTrue("examples 应被截", r.truncatedBlocks.contains("examples"));
        assertTrue("post_world 也应被截", r.truncatedBlocks.contains("post_world"));
    }

    @Test
    public void systemIsNeverTruncated() {
        // P3-3：永不截主系统提示。
        OxPromptProfile p = new OxPromptProfile("p", "n");
        p.setBlock("system", repeat("系统提示", 500));

        OxPromptAssembler.Input in = new OxPromptAssembler.Input(
                p, new ArrayList<>(), "", "", "U", "u", "c",
                NOW, 50, OxEndpointCapability.Capability.full());
        OxPromptAssembler.Result r = OxPromptAssembler.assemble(in);

        assertFalse("system 不该被截", r.truncatedBlocks.contains("system"));
        assertTrue("应标记超限", r.overLimit);
    }

    @Test
    public void memoryCoreIsNeverTruncated() {
        OxPromptProfile p = new OxPromptProfile("p", "n");
        p.setBlock("system", "S");
        OxPromptAssembler.Input in = new OxPromptAssembler.Input(
                p, new ArrayList<>(), repeat("记忆核心", 500), "", "U", "u", "c",
                NOW, 50, OxEndpointCapability.Capability.full());
        OxPromptAssembler.Result r = OxPromptAssembler.assemble(in);
        assertFalse("memory_core 不该被截",
                r.truncatedBlocks.contains("memory_core"));
    }

    @Test
    public void userInputIsNeverTruncated() {
        OxPromptProfile p = new OxPromptProfile("p", "n");
        p.setBlock("system", "S");
        OxPromptAssembler.Input in = new OxPromptAssembler.Input(
                p, new ArrayList<>(), "", "", repeat("用户输入", 500), "u", "c",
                NOW, 50, OxEndpointCapability.Capability.full());
        OxPromptAssembler.Result r = OxPromptAssembler.assemble(in);
        assertFalse("user 不该被截", r.truncatedBlocks.contains("user"));
    }

    @Test
    public void overLimitNamesTheBlock() {
        // P3-5：超限时指出是哪一块超了。
        OxPromptProfile p = new OxPromptProfile("p", "n");
        p.setBlock("system", repeat("系统", 1000));
        OxPromptAssembler.Input in = new OxPromptAssembler.Input(
                p, new ArrayList<>(), "", "", "U", "u", "c",
                NOW, 10, OxEndpointCapability.Capability.full());
        OxPromptAssembler.Result r = OxPromptAssembler.assemble(in);
        assertTrue("应超限", r.overLimit);
        assertFalse("应指出哪一块", r.overLimitBlock.isEmpty());
    }

    @Test
    public void noTruncationWhenUnderLimit() {
        OxPromptAssembler.Result r = OxPromptAssembler.assemble(
                input(OxEndpointCapability.Capability.full()));
        assertFalse("不该超限", r.overLimit);
        assertTrue("不该有截断", r.truncatedBlocks.isEmpty());
    }

    // ── 6. 截断工具 ──

    @Test
    public void truncateToCutsProportionally() {
        String text = repeat("字", 100);
        String cut = OxPromptAssembler.truncateTo(text, 50);
        assertTrue("应截到约 50 token", OxPromptAssembler.estimateTokens(cut) <= 50);
        assertTrue("不该截太多", OxPromptAssembler.estimateTokens(cut) >= 40);
    }

    @Test
    public void truncateToKeepsShortText() {
        String text = "短文本";
        assertEquals("短文本不该截", text,
                OxPromptAssembler.truncateTo(text, 100));
    }

    @Test
    public void truncateToZeroReturnsEmpty() {
        assertEquals("目标 0 应返回空", "",
                OxPromptAssembler.truncateTo("abc", 0));
    }

    @Test
    public void truncateDoesNotSplitSurrogatePairs() {
        // emoji 不能被切成半个代理对。
        String text = repeat("🐈", 100);
        String cut = OxPromptAssembler.truncateTo(text, 50);
        for (int i = 0; i < cut.length(); i++) {
            if (Character.isHighSurrogate(cut.charAt(i))) {
                assertTrue("高位代理后必须跟低位代理",
                        i + 1 < cut.length()
                                && Character.isLowSurrogate(cut.charAt(i + 1)));
            }
        }
    }

    // ── 7. 历史插入 ──

    @Test
    public void historyIsInsertedBeforeUser() {
        List<OxPromptAssembler.Message> history = new ArrayList<>();
        history.add(new OxPromptAssembler.Message("user", "上一句", "history", 3, false));
        history.add(new OxPromptAssembler.Message("assistant", "上一答", "history", 3, false));

        OxPromptAssembler.Input in = new OxPromptAssembler.Input(
                profile(), history, "记忆", "摘要", "你好", "小明", "小助手",
                NOW, 128000, OxEndpointCapability.Capability.full());
        OxPromptAssembler.Result r = OxPromptAssembler.assemble(in);

        // 历史应在 user 块之前
        int historyIdx = -1, userIdx = -1;
        for (int i = 0; i < r.messages.size(); i++) {
            if ("history".equals(r.messages.get(i).block) && historyIdx < 0) historyIdx = i;
            if ("user".equals(r.messages.get(i).block)) userIdx = i;
        }
        assertTrue("应有历史", historyIdx >= 0);
        assertTrue("历史应在 user 之前", historyIdx < userIdx);
    }

    // ══════════════ P3-4 端点能力表 ══════════════

    // ── 8. 三种能力组合 ──

    @Test
    public void threeCombinationsAreDefined() {
        // P3-4 验收：三种能力组合。
        OxEndpointCapability.Capability[] combos =
                OxEndpointCapability.threeCombinations();
        assertEquals("应有 3 种", 3, combos.length);
        assertEquals("第一种是 full", "full",
                OxEndpointCapability.nameOf(combos[0]));
        assertEquals("第二种是 userOnly", "userOnly",
                OxEndpointCapability.nameOf(combos[1]));
        assertEquals("第三种是 conservative", "conservative",
                OxEndpointCapability.nameOf(combos[2]));
    }

    @Test
    public void fullCapabilitySupportsEverything() {
        OxEndpointCapability.Capability c = OxEndpointCapability.Capability.full();
        assertTrue("应支持 system", c.supportsSystem);
        assertTrue("应支持 tools", c.supportsTools);
        assertTrue("应支持流式", c.supportsStreaming);
        assertEquals("system role 应是 system", "system", c.effectiveSystemRole());
        assertTrue("应已探测", c.probed);
    }

    @Test
    public void userOnlyCapabilityDegrades() {
        OxEndpointCapability.Capability c = OxEndpointCapability.Capability.userOnly();
        assertFalse("不该支持 system", c.supportsSystem);
        assertEquals("system role 应降级为 user", "user", c.effectiveSystemRole());
        assertTrue("降级说明不该为空", !c.degradeNote().isEmpty());
    }

    @Test
    public void conservativeCapabilityIsSafest() {
        // P3-4：能力未知时用最保守组合。
        OxEndpointCapability.Capability c = OxEndpointCapability.Capability.conservative();
        assertFalse("不该支持 system", c.supportsSystem);
        assertFalse("不该支持 developer", c.supportsDeveloper);
        assertFalse("不该支持 tools", c.supportsTools);
        assertFalse("不该支持流式", c.supportsStreaming);
        assertEquals("上下文应是保守值", OxEndpointCapability.CONSERVATIVE_CONTEXT,
                c.maxContext);
        assertFalse("应标记未探测", c.probed);
        assertTrue("降级说明应提到未探测", c.degradeNote().contains("未探测"));
    }

    @Test
    public void developerCapabilityPrefersDeveloperRole() {
        OxEndpointCapability.Capability c = OxEndpointCapability.Capability.developer();
        assertTrue("应支持 developer", c.supportsDeveloper);
        assertEquals("system role 应是 system（优先）", "system",
                c.effectiveSystemRole());
    }

    // ── 9. 三种组合下语义顺序一致 ──

    @Test
    public void semanticOrderIsConsistentAcrossCapabilities() {
        // P3-3 核心验收：三种端点能力组合下语义顺序一致。
        List<List<String>> orders = new ArrayList<>();
        for (OxEndpointCapability.Capability cap :
                OxEndpointCapability.threeCombinations()) {
            OxPromptAssembler.Result r = OxPromptAssembler.assemble(input(cap));
            orders.add(OxPromptAssembler.semanticOrder(r));
        }
        assertEquals("三种组合都应有 11 个块", 11, orders.get(0).size());
        assertEquals("full 和 userOnly 顺序应一致", orders.get(0), orders.get(1));
        assertEquals("full 和 conservative 顺序应一致", orders.get(0), orders.get(2));
    }

    @Test
    public void roleDiffersButOrderSame() {
        // role 会降级，但块的语义顺序不变。
        OxPromptAssembler.Result full = OxPromptAssembler.assemble(
                input(OxEndpointCapability.Capability.full()));
        OxPromptAssembler.Result userOnly = OxPromptAssembler.assemble(
                input(OxEndpointCapability.Capability.userOnly()));

        // full 的第一个块是 system role
        assertEquals("full 首块应是 system role", "system", full.messages.get(0).role);
        // userOnly 的第一个块降级成 user
        assertEquals("userOnly 首块应降级为 user", "user", userOnly.messages.get(0).role);
        // 但块名一样
        assertEquals("块名应一致", full.messages.get(0).block,
                userOnly.messages.get(0).block);
    }

    // ── 10. 能力猜测 ──

    @Test
    public void guessForKnownProviders() {
        OxEndpointCapability.Capability openai =
                OxEndpointCapability.guessFor("openai");
        assertTrue("openai 应支持 system", openai.supportsSystem);
        assertFalse("猜的结果应标记未探测", openai.probed);

        OxEndpointCapability.Capability anthropic =
                OxEndpointCapability.guessFor("anthropic");
        assertTrue("anthropic 应支持 system", anthropic.supportsSystem);
        assertEquals("anthropic 上下文应 200k", 200000, anthropic.maxContext);

        OxEndpointCapability.Capability gemini =
                OxEndpointCapability.guessFor("gemini");
        assertEquals("gemini 上下文应 1M", 1000000, gemini.maxContext);
    }

    @Test
    public void guessForUnknownProviderIsConservative() {
        OxEndpointCapability.Capability c = OxEndpointCapability.guessFor("unknown-provider");
        assertFalse("未知应不支持 system", c.supportsSystem);
        assertEquals("未知应用保守上下文", OxEndpointCapability.CONSERVATIVE_CONTEXT,
                c.maxContext);
    }

    @Test
    public void guessForNullIsConservative() {
        OxEndpointCapability.Capability c = OxEndpointCapability.guessFor(null);
        assertFalse("null 应保守", c.supportsSystem);
    }

    // ── 11. 能力序列化 ──

    @Test
    public void capabilityRoundTrips() {
        OxEndpointCapability.Capability c = OxEndpointCapability.Capability.full();
        org.json.JSONObject o = c.toJson();
        OxEndpointCapability.Capability back = OxEndpointCapability.Capability.fromJson(o);
        assertNotNull("应能导入", back);
        assertEquals("system 应一致", c.supportsSystem, back.supportsSystem);
        assertEquals("tools 应一致", c.supportsTools, back.supportsTools);
        assertEquals("maxContext 应一致", c.maxContext, back.maxContext);
        assertEquals("probed 应一致", c.probed, back.probed);
    }

    // ── 12. 预览 ──

    @Test
    public void previewTextHasAllBlocks() {
        OxPromptAssembler.Result r = OxPromptAssembler.assemble(
                input(OxEndpointCapability.Capability.full()));
        String preview = r.toPreviewText();
        assertTrue("应含 system", preview.contains("[system]"));
        assertTrue("应含 user", preview.contains("[user]"));
        assertTrue("应含总 token", preview.contains("总 token"));
    }

    @Test
    public void previewShowsTruncation() {
        OxPromptProfile p = new OxPromptProfile("p", "n");
        p.setBlock("system", "S");
        p.setBlock("examples", repeat("示例", 300));
        OxPromptAssembler.Input in = new OxPromptAssembler.Input(
                p, new ArrayList<>(), "", "", "U", "u", "c",
                NOW, 50, OxEndpointCapability.Capability.full());
        OxPromptAssembler.Result r = OxPromptAssembler.assemble(in);
        assertTrue("预览应标出截断", r.toPreviewText().contains("已截断"));
    }

    // ── 13. OpenAI 格式 ──

    @Test
    public void toOpenAiMessagesHasRoleAndContent() {
        OxPromptAssembler.Result r = OxPromptAssembler.assemble(
                input(OxEndpointCapability.Capability.full()));
        org.json.JSONArray arr = r.toOpenAiMessages();
        assertEquals("应有 11 条", 11, arr.length());
        org.json.JSONObject first = arr.optJSONObject(0);
        assertEquals("首条 role 应是 system", "system", first.optString("role"));
        assertFalse("首条 content 不该为空", first.optString("content").isEmpty());
    }

    // ── 辅助 ──

    private String repeat(String s, int n) {
        StringBuilder sb = new StringBuilder();
        for (int i = 0; i < n; i++) sb.append(s);
        return sb.toString();
    }
}
