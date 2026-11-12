package org.telegram.ox;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import org.json.JSONObject;
import org.junit.After;
import org.junit.Before;
import org.junit.Test;
import org.telegram.ox.ui.chat.OxChatSpec;
import org.telegram.ox.ui.skin.ScopeKey;
import org.telegram.ox.ui.skin.SkinDocument;
import org.telegram.ox.ui.skin.SkinEngine;

import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.Paths;

/**
 * v5 首批真机缺陷与崩溃守卫回归测试（LIVE01 / LIVE02 / LIVE03 / LIVE06 / LIVE08 / LIVE09 / M5.10）。
 */
public class OxV5Batch1RegressionTest {

    @Before
    public void setUp() {
        OxMode.saveGlobalProvider("deepseek", "", "", "");
        OxMode.setActiveAgentId("");
        OxMode.setReasoningEffort("auto");
        OxMode.setBodyScale(1.0f);
    }

    @After
    public void tearDown() {
        OxMode.saveGlobalProvider("deepseek", "", "", "");
        OxMode.setActiveAgentId("");
        OxMode.setReasoningEffort("auto");
        OxMode.setBodyScale(1.0f);
    }

    @Test
    public void globalProviderInheritsWithoutOverwritingDedicatedAgent() {
        OxMode.saveGlobalProvider(
                "deepseek",
                "https://relay.example.invalid/v1",
                "sk-global-test-only",
                "deepseek-v4.1-flash");
        OxMode.setReasoningEffort("xhigh");

        // 内置未单独配 Key 的 Agent 继承全局 Provider 与 xhigh
        OxAgent ox = new OxAgent();
        ox.id = OxAgentStore.DEFAULT_AGENT_ID;
        ox.builtIn = true;
        ox.baseUrl = "";
        ox.apiKey = "";
        ox.model = "";
        assertFalse(ox.isEchoMode());
        assertEquals("https://relay.example.invalid/v1", ox.effectiveBaseUrl());
        assertEquals("sk-global-test-only", ox.effectiveApiKey());
        assertEquals("deepseek-v4.1-flash", ox.effectiveModel());
        assertEquals("xhigh", ox.effectiveReasoningEffort());

        // 内置 echo 保持离线回显语义，不被全局 URL 误污染
        OxAgent echo = new OxAgent();
        echo.id = "echo";
        echo.builtIn = true;
        echo.baseUrl = "";
        echo.apiKey = "";
        assertTrue(echo.isEchoMode());
        assertEquals("", echo.effectiveBaseUrl());
        assertEquals("", echo.effectiveApiKey());

        // 已有专属配置与专属思考档位的 Agent 不被全局覆盖
        OxAgent custom = new OxAgent();
        custom.id = "agent_custom";
        custom.builtIn = false;
        custom.baseUrl = "https://dedicated.example.invalid/v1";
        custom.apiKey = "sk-dedicated-only";
        custom.model = "claude-sonnet-5";
        custom.reasoningEffort = "medium";
        assertEquals("https://dedicated.example.invalid/v1", custom.effectiveBaseUrl());
        assertEquals("sk-dedicated-only", custom.effectiveApiKey());
        assertEquals("claude-sonnet-5", custom.effectiveModel());
        assertEquals("medium", custom.effectiveReasoningEffort());
    }

    @Test
    public void invalidReasoningEffortGuardRejectsGarbageInput() {
        // 故意注入非法思考档位，验证守卫降级回 auto 而不原样写入脏值
        OxMode.setReasoningEffort("xhigh");
        assertEquals("xhigh", OxMode.getReasoningEffort());

        OxMode.setReasoningEffort("ultra-invalid-injection");
        assertEquals("auto", OxMode.getReasoningEffort());
    }

    @Test
    public void fineTuneBodySizeScopesAndRollbackConsumeConsistently() throws Exception {
        SkinDocument doc = new SkinDocument();
        doc.meta.put("mode", "dark");
        JSONObject type = new JSONObject();
        type.put("body", new JSONObject().put("size", 16).put("lineHeight", 1.7));
        doc.tokens.put("type", type);
        SkinEngine.setDocument(doc, doc.tokens, true);

        // 初始 16sp
        assertEquals(16f, OxChatSpec.bodySp(ScopeKey.GLOBAL), 0.01f);

        // 全局微调 16 -> 18sp（LIVE09）
        doc.tokens.put("bodySize", 18);
        doc.tokens.getJSONObject("type").getJSONObject("body").put("size", 18);
        doc.components.put("chat", new JSONObject().put("bodySize", 18).put("lineHeight", 1.9));
        SkinEngine.invalidateCache();
        assertEquals(18f, OxChatSpec.bodySp(ScopeKey.GLOBAL), 0.01f);
        assertEquals(1.9f, OxChatSpec.bodyLineMult(ScopeKey.GLOBAL), 0.01f);

        // 会话级覆盖 20sp 与 Agent 级覆盖 21sp 独立继承，不污染全局
        doc.putDialogScope("ox", new JSONObject()
                .put("chat", new JSONObject().put("bodySize", 20)));
        doc.putAgentScope("translator", new JSONObject()
                .put("chat", new JSONObject().put("bodySize", 21)));
        SkinEngine.invalidateCache();

        assertEquals(18f, OxChatSpec.bodySp(ScopeKey.GLOBAL), 0.01f);
        assertEquals(20f, OxChatSpec.bodySp(ScopeKey.ofDialog("ox")), 0.01f);
        assertEquals(21f, OxChatSpec.bodySp(ScopeKey.ofAgent("ox", "translator")), 0.01f);

        // 清除作用域覆盖后立即恢复继承全局 18sp
        doc.putDialogScope("ox", null);
        SkinEngine.invalidateCache();
        assertEquals(18f, OxChatSpec.bodySp(ScopeKey.ofDialog("ox")), 0.01f);

        // 故意注入越界坏字号（如 999sp 或 -5sp），守卫应忽略越界值并回退合法范围
        doc.putDialogScope("bad", new JSONObject()
                .put("chat", new JSONObject().put("bodySize", 999)));
        SkinEngine.invalidateCache();
        assertEquals(18f, OxChatSpec.bodySp(ScopeKey.ofDialog("bad")), 0.01f);
    }

    @Test
    public void noNullClickStatusRowsRemainInSettingsPages() throws Exception {
        Path srcRoot = Paths.get("src/main/java/org/telegram/ox/ui/settings");
        for (String name : new String[]{
                "OxBackupPage.java", "OxToolsPage.java",
                "OxSkillsPage.java", "OxSettingsSubActivity.java"}) {
            String src = new String(Files.readAllBytes(srcRoot.resolve(name)), StandardCharsets.UTF_8);
            assertFalse(name + " 不得再向 OxRows.row 传 null onClick 导致点击崩溃",
                    src.contains("OxRows.row(this,") && src.contains(", null)"));
        }
    }
}
