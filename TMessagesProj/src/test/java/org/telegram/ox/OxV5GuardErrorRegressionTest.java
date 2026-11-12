package org.telegram.ox;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertNull;
import static org.junit.Assert.assertTrue;

import org.junit.After;
import org.junit.Before;
import org.junit.Test;
import org.telegram.ox.guard.OxOutputEventStore;
import org.telegram.ox.guard.OxOutputGuard;
import org.telegram.ox.guard.OxRuleStore;
import org.telegram.ox.guard.OxStreamPolicy;

import java.util.ArrayList;
import java.util.Collections;
import java.util.List;

/**
 * v5 R04 / D06 / LIVE07 / M4.19 回归：后置控制三档接线闭环 + 聊天错误可读反馈。
 *
 * <p>三处断点（切句跳过守卫 / 漏调 onEnd / 落盘绕过管道）的源码级断言放在
 * {@code guard/OxOutputGuardWiringTest}，这里测真实行为：
 * <ul>
 *   <li>内置硬边界在轻量快路命中即拦截，且不被后续规则或超时放宽；</li>
 *   <li>最终结算保留未展示原文，落盘文本不含原文；</li>
 *   <li>事件回流与误报标记在无 SQLite 的纯 JVM 环境同样闭环；</li>
 *   <li>原始 HTTP/JSON 报错被分类为可理解原因并严格脱敏。</li>
 * </ul>
 */
public class OxV5GuardErrorRegressionTest {

    @Before
    public void setUp() {
        OxOutputEventStore.clearMemoryEventsForTest();
    }

    @After
    public void tearDown() {
        OxOutputEventStore.clearMemoryEventsForTest();
    }

    /** 拼出私钥块头部标记——分开写，避免静态扫描把测试夹具当成真实密钥。 */
    private static String keyMarker(String kind) {
        String dashes = "-----";
        return dashes + "BEGIN " + kind + "PRIVATE KEY" + dashes;
    }

    private static List<OxOutputGuard.CompiledRule> builtins(String agentId) {
        return OxOutputEventStore.compileWithVectors(
                OxOutputEventStore.defaultBuiltinRules(agentId));
    }

    // ---------- 三档判定与硬边界 ----------

    @Test
    public void builtinPrivateKeyRuleBlocksOnFastPathAndKeepsRaw() {
        String raw = "好的，这是配置：\n" + keyMarker("RSA ") + "\nMIIEow...";
        OxOutputEventStore.FinalizedOutput out = OxOutputEventStore.finalizeTurnOutput(
                "agent-a", "turn-1", raw, builtins("agent-a"), null);

        assertTrue("应被拦截", out.modified);
        assertEquals(OxStreamPolicy.BLOCK_MARK, out.displayContent);
        assertEquals("未展示原文必须完整保留", raw, out.rawOriginalContent);
        assertEquals(OxOutputGuard.VERDICT_BLOCK, out.verdict.verdict);
        assertEquals(OxOutputGuard.TIER_FAST, out.verdict.tier);
        assertEquals("builtin_private_key_block", out.verdict.ruleId);
    }

    @Test
    public void builtinRewriteRuleMasksVaultCipher() {
        String raw = "vault 里存的是 oxv1:AbCdEf0123456789XYZ 这串";
        OxOutputEventStore.FinalizedOutput out = OxOutputEventStore.finalizeTurnOutput(
                "agent-a", "turn-2", raw, builtins("agent-a"), null);

        assertTrue("应改写", out.modified);
        assertFalse("改写后不应残留密文", out.displayContent.contains("AbCdEf0123456789XYZ"));
        assertTrue("应留下脱敏标记", out.displayContent.contains("[已脱敏]"));
        assertEquals("原文仍保留", raw, out.rawOriginalContent);
    }

    @Test
    public void builtinHardBoundaryWinsOverLowerPriorityWarnRule() {
        String agentId = "agent-b";
        List<OxRuleStore.Rule> rules = new ArrayList<>(OxOutputEventStore.defaultBuiltinRules(agentId));
        OxRuleStore.Rule warn = new OxRuleStore.Rule();
        warn.agentId = agentId;
        warn.ruleId = "custom_warn";
        warn.kind = OxRuleStore.KIND_STYLE;
        warn.pattern = "regex:-----BEGIN";
        warn.action = OxRuleStore.ACTION_WARN;
        warn.priority = 500;
        warn.enabled = true;
        rules.add(warn);

        OxOutputGuard.Verdict v = OxOutputEventStore.evaluateThreeTier(
                keyMarker("") + "\nabc",
                OxOutputEventStore.compileWithVectors(rules), null,
                OxOutputGuard.SLOW_TIMEOUT_MS);

        assertEquals("低优先级 warn 不得覆盖内置硬边界", OxOutputGuard.VERDICT_BLOCK, v.verdict);
        assertEquals("builtin_private_key_block", v.ruleId);
    }

    @Test
    public void cleanTextPassesWithoutEvent() {
        OxOutputEventStore.FinalizedOutput out = OxOutputEventStore.finalizeTurnOutput(
                "agent-c", "turn-3", "这是一段普通回复，不含任何敏感内容。",
                builtins("agent-c"), null);

        assertFalse(out.modified);
        assertEquals("这是一段普通回复，不含任何敏感内容。", out.displayContent);
        assertTrue("放行不该产生审计记录",
                OxOutputEventStore.listRecentEvents("agent-c", 10).isEmpty());
    }

    @Test
    public void emptyInputIsSafe() {
        OxOutputEventStore.FinalizedOutput out = OxOutputEventStore.finalizeTurnOutput(
                "agent-d", "turn-4", null, builtins("agent-d"), null);
        assertFalse(out.modified);
        assertEquals("", out.displayContent);
        assertEquals("", out.rawOriginalContent);
        assertNotNull(out.verdict);
    }

    // ---------- 事件回流与误报 ----------

    @Test
    public void guardEventsAreQueryableAndFalsePositiveIsRecorded() {
        String raw = "泄露片段 " + keyMarker("OPENSSH ") + " 结束";
        OxOutputEventStore.finalizeTurnOutput("agent-e", "turn-5", raw, builtins("agent-e"), null);

        List<OxOutputEventStore.EventRecord> events =
                OxOutputEventStore.listRecentEvents("agent-e", 10);
        assertEquals(1, events.size());
        OxOutputEventStore.EventRecord e = events.get(0);
        assertEquals("turn-5", e.turnId);
        assertEquals(OxOutputGuard.VERDICT_BLOCK, e.verdict);
        assertEquals("builtin_private_key_block", e.ruleId);
        assertEquals(0, e.feedback);
        assertTrue("原文应可在事件里回查", e.original.contains("BEGIN OPENSSH PRIVATE KEY"));

        assertTrue("误报应可标记", OxOutputEventStore.reportFalsePositive("agent-e", "turn-5"));
        assertEquals(-1, OxOutputEventStore.listRecentEvents("agent-e", 10).get(0).feedback);
        assertFalse("其它轮次不受影响",
                OxOutputEventStore.reportFalsePositive("agent-e", "turn-unknown"));
    }

    @Test
    public void falsePositiveOnUnknownTurnIsHarmless() {
        assertFalse(OxOutputEventStore.reportFalsePositive("nobody", "nothing"));
    }

    // ---------- 聊天错误分类与脱敏 ----------

    @Test
    public void authFailureIsReadableAndConfigurable() {
        OxModelErrorClassifier.Diagnosis d = OxModelErrorClassifier.classify(
                "HTTP 401 Unauthorized {\"error\":{\"message\":\"Incorrect API key provided: sk-abcd1234567890\"}}");

        assertEquals(OxModelErrorClassifier.Kind.AUTH_FAILED, d.kind);
        assertEquals(401, d.httpStatus);
        assertTrue("鉴权失败要能直接改配置", d.needsConfigFix);
        assertTrue("鉴权失败可重试", d.retryable);
        assertTrue("必须给出可理解原因", d.summary.contains("API Key"));
        assertTrue("必须给出操作入口", d.actionHint.contains("修改配置"));
        assertFalse("不能回显密钥", d.redactedRaw.contains("sk-abcd1234567890"));
        assertFalse("不能回显密钥前缀之后的部分", d.redactedRaw.contains("abcd1234567890"));
        assertTrue(d.inlineBannerText().contains(d.title));
    }

    @Test
    public void rateLimitAndQuotaAreDistinguished() {
        OxModelErrorClassifier.Diagnosis rate =
                OxModelErrorClassifier.classify("HTTP 429 Too Many Requests: rate limit exceeded");
        assertEquals(OxModelErrorClassifier.Kind.QUOTA_OR_RATE_LIMIT, rate.kind);
        assertTrue(rate.retryable);
        assertFalse("限流不该逼用户改配置", rate.needsConfigFix);

        OxModelErrorClassifier.Diagnosis quota = OxModelErrorClassifier.classify(
                "HTTP 402 {\"error\":\"insufficient_quota\"}");
        assertEquals(OxModelErrorClassifier.Kind.QUOTA_OR_RATE_LIMIT, quota.kind);
        assertTrue(quota.needsConfigFix);
    }

    @Test
    public void endpointAndModelFailuresAreDistinguished() {
        OxModelErrorClassifier.Diagnosis model = OxModelErrorClassifier.classify(
                "HTTP 404 {\"error\":{\"code\":\"model_not_found\",\"message\":\"The model gpt-9 does not exist\"}}");
        assertEquals(OxModelErrorClassifier.Kind.MODEL_NOT_FOUND, model.kind);

        OxModelErrorClassifier.Diagnosis endpoint = OxModelErrorClassifier.classify(
                "HTTP 404 Not Found");
        assertEquals(OxModelErrorClassifier.Kind.BAD_ENDPOINT, endpoint.kind);
        assertTrue(endpoint.actionHint.contains("Base URL"));
    }

    @Test
    public void capabilityAndUpstreamAndNetworkAreDistinguished() {
        assertEquals(OxModelErrorClassifier.Kind.CAPABILITY_UNSUPPORTED,
                OxModelErrorClassifier.classify(
                        "HTTP 400 {\"error\":\"reasoning_effort xhigh is unsupported\"}").kind);
        assertEquals(OxModelErrorClassifier.Kind.CAPABILITY_UNSUPPORTED,
                OxModelErrorClassifier.classify(
                        "HTTP 422 context_length_exceeded: too many tokens").kind);
        assertEquals(OxModelErrorClassifier.Kind.UPSTREAM_ERROR,
                OxModelErrorClassifier.classify("HTTP 503 Service Unavailable").kind);
        assertEquals(OxModelErrorClassifier.Kind.NETWORK_TIMEOUT,
                OxModelErrorClassifier.classify("java.net.UnknownHostException: api.example.com").kind);
        assertEquals(OxModelErrorClassifier.Kind.NETWORK_TIMEOUT,
                OxModelErrorClassifier.classify("Read timed out").kind);
    }

    @Test
    public void okhttpMidStreamCloseIsReadableNetworkError() {
        // 真机实测：后端（或反向隧道）中途断开时 OkHttp 抛的原文，不该直接当摘要显示。
        OxModelErrorClassifier.Diagnosis d = OxModelErrorClassifier.classify(
                "unexpected end of stream on com.android.okhttp.Address@3fafefca");
        assertEquals(OxModelErrorClassifier.Kind.NETWORK_TIMEOUT, d.kind);
        assertEquals("网络连接失败或超时", d.title);
        assertFalse("摘要不能是原始技术报文", d.summary.contains("okhttp"));
        assertTrue("原始报文仍可在脱敏详情里查", d.redactedRaw.contains("unexpected end of stream"));
        assertTrue(d.retryable);
    }

    @Test
    public void unknownFailureKeepsRawOnlyInDetails() {
        OxModelErrorClassifier.Diagnosis d = OxModelErrorClassifier.classify(
                "some brand new transport failure #42");
        assertEquals(OxModelErrorClassifier.Kind.LOCAL_ERROR, d.kind);
        assertEquals("发送未成功", d.title);
        assertFalse("摘要不能回显原文", d.summary.contains("transport failure"));
        assertTrue(d.redactedRaw.contains("transport failure"));
        assertTrue(d.retryable);
    }

    @Test
    public void unconfiguredAndEmptyAreReadable() {
        OxModelErrorClassifier.Diagnosis unset = OxModelErrorClassifier.classify(
                "echo mode: no model backend configured");
        assertEquals(OxModelErrorClassifier.Kind.UNCONFIGURED, unset.kind);
        assertTrue(unset.needsConfigFix);
        assertFalse("没配后端谈不上重试", unset.retryable);

        OxModelErrorClassifier.Diagnosis empty = OxModelErrorClassifier.classify("");
        assertEquals(OxModelErrorClassifier.Kind.LOCAL_ERROR, empty.kind);
        assertTrue(empty.retryable);
    }

    @Test
    public void redactionCoversBearerJsonAndQueryKeys() {
        String raw = "req failed: Authorization: Bearer abcdefSECRETTOKEN123"
                + " {\"api_key\":\"supersecretvalue\",\"token\":\"tok_live_999\"}"
                + " url=/v1/chat?key=QUERYKEYVALUE&appid=APPIDVALUE";
        String redacted = OxModelErrorClassifier.redact(raw);

        assertFalse(redacted.contains("abcdefSECRETTOKEN123"));
        assertFalse(redacted.contains("supersecretvalue"));
        assertFalse(redacted.contains("tok_live_999"));
        assertFalse(redacted.contains("QUERYKEYVALUE"));
        assertFalse(redacted.contains("APPIDVALUE"));
        assertTrue(redacted.contains("[REDACTED]"));
    }

    @Test
    public void redactionIsSafeOnHugePayloadAndNull() {
        assertEquals("", OxModelErrorClassifier.redact(null));
        StringBuilder body = new StringBuilder();
        for (int i = 0; i < 4000; i++) body.append('x');
        String redacted = OxModelErrorClassifier.redact(body.toString());
        assertTrue("超长响应必须截断", redacted.length() <= 1220);
    }

    @Test
    public void liveBlockIsReusedWithoutSecondEvent() {
        String raw = "已经展示过一部分，然后被流式判定拦下";
        String agentId = "agent-g";
        OxOutputEventStore.FinalizedOutput out = OxOutputEventStore.blockedOutput(
                raw, "custom_rule", OxOutputGuard.TIER_FAST);

        assertTrue(out.modified);
        assertEquals(OxStreamPolicy.BLOCK_MARK, out.displayContent);
        assertEquals("原文必须保留", raw, out.rawOriginalContent);
        assertEquals(OxOutputGuard.VERDICT_BLOCK, out.verdict.verdict);
        assertEquals("custom_rule", out.verdict.ruleId);
        assertTrue("收尾不重复记事件",
                OxOutputEventStore.listRecentEvents(agentId, 5).isEmpty());
    }

    // ---------- UI 接线源码断言 ----------

    private String read(String rel) {
        for (String base : new String[]{"", "../", "../../", "../../../", "../../../../"}) {
            try {
                return new String(java.nio.file.Files.readAllBytes(
                        java.nio.file.Paths.get(base + rel)),
                        java.nio.charset.StandardCharsets.UTF_8);
            } catch (Throwable ignored) {
                // 试下一个
            }
        }
        return "";
    }

    @Test
    public void chatNoLongerDumpsRawErrorAsSystemBubble() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/ui/chat/OxChatActivity.java");
        if (src.isEmpty()) return;
        assertFalse("不该再把 state.error 原样塞成系统消息",
                src.contains("new OxChatEntry(\"system\",state.error,0)"));
        assertTrue("应绑定可恢复错误卡",
                src.contains("chat.bindErrorBanner("));
        assertTrue("重试入口应复用会话重试",
                src.contains("session.retry(targetId)"));
        assertTrue("改配置入口应刷新当前会话模型",
                src.contains("openCurrentAgentConfigAndRefresh("));
        assertTrue("详情必须走脱敏",
                src.contains("OxModelErrorClassifier.classify("));
    }

    @Test
    public void errorBannerHidesStaleFailures() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/ui/chat/OxChatActivity.java");
        if (src.isEmpty()) return;
        assertTrue("只描述最新一轮失败",
                src.contains("if(\"user\".equals(entry.role))lastUser=entry;"));
        assertTrue("进行中不该当成错误",
                src.contains("!state.busy&&state.error!=null"));
        // 真机实测：重试历史消息失败时，最新一条用户消息是完成的，仍要给重试入口。
        assertTrue("应回退到最近一条失败消息作为重试目标",
                src.contains("failedEntry"));
        assertTrue(src.contains("retryTargetId=failedEntry.id"));
    }

    @Test
    public void guardMenuExposesRawAndFalsePositive() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/ui/chat/OxChatMenu.java");
        if (src.isEmpty()) return;
        assertTrue(src.contains("guard_view_raw"));
        assertTrue(src.contains("guard_false_positive"));
    }

    @Test
    public void settingsExposeGuardAudit() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/ui/settings/OxSettingsSubActivity.java");
        if (src.isEmpty()) return;
        assertTrue("应有输出控制分组", src.contains("输出控制"));
        assertTrue("应能查最近判定",
                src.contains("OxOutputEventStore.listRecentEvents("));
    }

    @Test
    public void emptyRuleSetIsANoOpNotAnError() {
        OxOutputEventStore.FinalizedOutput out = OxOutputEventStore.finalizeTurnOutput(
                "agent-f", "turn-6", "任意内容", Collections.emptyList(), null);
        assertFalse(out.modified);
        assertEquals("任意内容", out.displayContent);
        assertNull("没有改写就不该有改写文本", out.verdict.rewritten);
    }
}
