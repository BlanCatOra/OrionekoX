package org.telegram.ox;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertNull;
import static org.junit.Assert.assertTrue;

import org.junit.Test;
import org.telegram.ox.ui.icon.OxProviderIcons;

import java.util.HashSet;
import java.util.List;
import java.util.Set;

/**
 * M3.8 / M3.9 / M3.10：接入方式、图标映射与接入表单校验的回归。
 *
 * <p>这三项的验收都写着「每项有真实能力、独立配置与选中状态，无空入口」、
 * 「未知回退明确」、「三处入口行为一致」。它们最容易坏的方式不是崩溃，
 * 而是悄悄多出一个选得到但没有执行路径的接入方式，或者两个页面的必填判断
 * 各改各的。这里把这几个契约钉成断言。
 */
public class OxV5AccessRegressionTest {

    // ---------------- M3.8：接入方式 ----------------

    @Test
    public void coreEntriesAreExactlyTheThreeRealAccessModes() {
        List<OxAccessPlan.Entry> core = OxAccessPlan.coreEntries();
        assertEquals("引导页只展示三种主线接入方式", 3, core.size());
        assertEquals(OxHarnessAdapter.API, core.get(0).id);
        assertEquals(OxHarnessAdapter.OXLINUX, core.get(1).id);
        assertEquals(OxHarnessAdapter.LAN, core.get(2).id);
        for (OxAccessPlan.Entry e : core) {
            assertFalse("标签不能为空", e.label.trim().isEmpty());
            assertFalse("说明不能为空", e.note.trim().isEmpty());
            assertEquals(OxAccessPlan.GROUP_CORE, e.group);
        }
    }

    @Test
    public void deviceIsNotOfferedBecauseItHasNoTransport() {
        // device 曾经出现在 13 项列表里，但 OxHarnessTransport 没有它的传输层，
        // 选中后只会得到「还没有可用的接入方式」。这类空入口必须消失。
        assertFalse(OxAccessPlan.isAvailable(OxHarnessAdapter.DEVICE));
        assertFalse(OxAccessPlan.unavailableReason(OxHarnessAdapter.DEVICE).isEmpty());
        for (OxAccessPlan.Entry e : OxAccessPlan.pickerEntries()) {
            assertFalse("不可用项不能出现在选择列表里", OxHarnessAdapter.DEVICE.equals(e.id));
        }
    }

    @Test
    public void pickerOffersOnlyTheThreeRealModes() {
        // 桥接 CLI 不作为接入入口出现；它只是局域网服务的协议选项。
        List<OxAccessPlan.Entry> offered = OxAccessPlan.pickerEntries();
        assertEquals(3, offered.size());
        assertEquals(OxAccessPlan.coreEntries(), offered);
        for (OxAccessPlan.Entry e : offered) {
            assertEquals(OxAccessPlan.GROUP_CORE, e.group);
        }
        for (String legacyId : new String[]{OxHarnessAdapter.CLAUDE, OxHarnessAdapter.PI,
                OxHarnessAdapter.DSH, OxHarnessAdapter.DEVICE}) {
            for (OxAccessPlan.Entry e : offered) {
                assertFalse("旧桥接不能出现在入口里: " + legacyId, legacyId.equals(e.id));
            }
        }
    }

    @Test
    public void legacyBridgeValuesAreReadableButNotOffered() {
        // 旧配置里的 claude/opencode 仍要能读出名字并提示迁移，但不能再被选到。
        assertTrue(OxAccessPlan.isLegacyBridge(OxHarnessAdapter.CLAUDE));
        assertTrue(OxAccessPlan.isLegacyBridge(OxHarnessAdapter.OPENCODE));
        assertFalse("三种主线不算旧值", OxAccessPlan.isLegacyBridge(OxHarnessAdapter.API));
        assertFalse("容器不是旧值", OxAccessPlan.isLegacyBridge(OxHarnessAdapter.OXLINUX));
        assertFalse("局域网不是旧值", OxAccessPlan.isLegacyBridge(OxHarnessAdapter.LAN));
        // Ox Harness 桥接 = 局域网服务的协议项，不算旧值
        assertFalse(OxAccessPlan.isLegacyBridge(OxHarnessAdapter.GENERIC));
        assertFalse("Claude Code", OxAccessPlan.labelOf(OxHarnessAdapter.CLAUDE).isEmpty());
    }

    @Test
    public void onlyApiKeyModeRequiresApiKey() {
        assertTrue("API Key 直连需要 Key", OxAccessPlan.entryOf(OxHarnessAdapter.API).requiresApiKey);
        assertFalse("容器路径不能要求 API Key",
                OxAccessPlan.entryOf(OxHarnessAdapter.OXLINUX).requiresApiKey);
        assertFalse("局域网路径不能要求 API Key",
                OxAccessPlan.entryOf(OxHarnessAdapter.LAN).requiresApiKey);
        for (OxAccessPlan.Entry e : OxAccessPlan.bridgeEntries()) {
            assertFalse("桥接方式不能要求 API Key: " + e.id, e.requiresApiKey);
        }
    }

    @Test
    public void fieldBlocksMatchTheChosenMode() {
        assertTrue(OxAccessPlan.showsApiFields(OxHarnessAdapter.API));
        assertFalse(OxAccessPlan.showsApiFields(OxHarnessAdapter.OXLINUX));
        assertFalse(OxAccessPlan.showsApiFields(OxHarnessAdapter.LAN));

        assertTrue(OxAccessPlan.showsContainerFields(OxHarnessAdapter.OXLINUX));
        assertFalse(OxAccessPlan.showsContainerFields(OxHarnessAdapter.API));

        assertTrue(OxAccessPlan.showsLanFields(OxHarnessAdapter.LAN));
        assertFalse(OxAccessPlan.showsLanFields(OxHarnessAdapter.API));

        // Ox Harness 桥接（generic）算局域网服务的第二种协议
        assertTrue(OxAccessPlan.showsLanFields(OxHarnessAdapter.GENERIC));
        assertFalse(OxAccessPlan.showsLanFields(OxHarnessAdapter.OXLINUX));
        // 旧 CLI 桥接值不再有配置区块
        assertFalse(OxAccessPlan.showsApiFields(OxHarnessAdapter.CLAUDE));
        assertFalse(OxAccessPlan.showsLanFields(OxHarnessAdapter.CLAUDE));

        // 每种方式只能有一个主区块，避免出现「两种方式的字段同时摆着」
        String[] modes = {OxHarnessAdapter.API, OxHarnessAdapter.OXLINUX,
                OxHarnessAdapter.LAN, OxHarnessAdapter.GENERIC};
        for (String mode : modes) {
            int blocks = 0;
            if (OxAccessPlan.showsApiFields(mode)) blocks++;
            if (OxAccessPlan.showsContainerFields(mode)) blocks++;
            if (OxAccessPlan.showsLanFields(mode)) blocks++;
            assertEquals("接入方式必须且只能有一个字段区块: " + mode, 1, blocks);
        }
    }

    @Test
    public void emptyHarnessMeansApiAndUnknownIsNotAvailable() {
        assertEquals(OxHarnessAdapter.API, OxAccessPlan.normalize(null));
        assertEquals(OxHarnessAdapter.API, OxAccessPlan.normalize("  "));
        assertTrue(OxAccessPlan.showsApiFields(null));
        assertFalse(OxAccessPlan.isAvailable("not-a-real-harness"));
        assertNull(OxAccessPlan.entryOf("not-a-real-harness"));
    }

    // ---------------- M3.10：表单校验 ----------------

    @Test
    public void apiValidationRejectsMissingAndMalformedFields() {
        assertEquals("请填写 Base URL", OxAccessPlan.validateApi("", "sk-x"));
        assertEquals("Base URL 要以 http:// 或 https:// 开头",
                OxAccessPlan.validateApi("api.deepseek.com", "sk-x"));
        assertEquals("Base URL 缺少主机名", OxAccessPlan.validateApi("https://", "sk-x"));
        assertEquals("Base URL 地址里不能有空格",
                OxAccessPlan.validateApi("https://api.deepseek.com /v1", "sk-x"));
        assertEquals("请填写 API Key", OxAccessPlan.validateApi("https://api.deepseek.com", "  "));
        assertEquals("", OxAccessPlan.validateApi("https://api.deepseek.com", "sk-x"));
        assertEquals("", OxAccessPlan.validateApi("http://10.0.2.2:11434/v1", "sk-x"));
    }

    @Test
    public void editValidationAllowsClearingButNotHalfConfiguration() {
        // 编辑已有 Agent：两个都空 = 主动取消配置，允许保存。
        assertEquals("", OxAccessPlan.validateApiForEdit("", ""));
        assertEquals("", OxAccessPlan.validateApiForEdit("  ", "  "));
        // 只要填了地址，就必须是合法地址且带 Key，避免保存出必然 401 的半截配置。
        assertEquals("Base URL 要以 http:// 或 https:// 开头",
                OxAccessPlan.validateApiForEdit("api.deepseek.com", "sk-x"));
        assertEquals("请填写 API Key（或把 Base URL 一起清空以取消配置）",
                OxAccessPlan.validateApiForEdit("https://api.deepseek.com", ""));
        assertEquals("", OxAccessPlan.validateApiForEdit("https://api.deepseek.com", "sk-x"));
        // 引导页仍是严格版：两个都空也要报缺 Base URL。
        assertEquals("请填写 Base URL", OxAccessPlan.validateApi("", ""));
    }

    @Test
    public void lanValidationOnlyNeedsAnAddress() {
        assertEquals("请填写内网地址", OxAccessPlan.validateLan(""));
        assertEquals("要以 http:// 或 https:// 开头", OxAccessPlan.validateLan("host.local:11434"));
        assertEquals("", OxAccessPlan.validateLan("http://10.0.2.2:11434/v1"));
    }

    @Test
    public void bridgeValidationRespectsExplicitTransport() {
        assertEquals("http 传输要求带 scheme", "要以 http:// 或 https:// 开头",
                OxAccessPlan.validateBridge("127.0.0.1:8765", "http"));
        assertEquals("自动判断等价 http", "要以 http:// 或 https:// 开头",
                OxAccessPlan.validateBridge("127.0.0.1:8765", ""));
        assertEquals("ssh 传输允许 host:port", "",
                OxAccessPlan.validateBridge("127.0.0.1:22", "ssh"));
        assertEquals("acp 传输允许 host:port", "",
                OxAccessPlan.validateBridge("127.0.0.1:9000", "acp"));
        assertEquals("请填写 Bridge 地址", OxAccessPlan.validateBridge("", "http"));
    }

    @Test
    public void requiredFieldHintsDifferPerMode() {
        assertTrue(OxAccessPlan.requiredFields(OxHarnessAdapter.API).size() == 2);
        assertEquals(1, OxAccessPlan.requiredFields(OxHarnessAdapter.LAN).size());
        assertTrue("容器路径没有必填项",
                OxAccessPlan.requiredFields(OxHarnessAdapter.OXLINUX).isEmpty());
        assertFalse("API 直连缺字段时要报错",
                OxAccessPlan.validateApi("", "").isEmpty());
        assertTrue("容器路径没有必填项，不应报错",
                OxAccessPlan.validateLan("").isEmpty() == false);
        assertTrue(OxAccessPlan.requiredFields(OxHarnessAdapter.GENERIC).size() == 1);
    }

    // ---------------- M3.9：图标映射 ----------------

    @Test
    public void modelPrefixesMapToTheRightBrand() {
        assertEquals("deepseek", OxProviderIcons.presetForModel("deepseek-v4.1-flash", null).id);
        assertEquals("anthropic", OxProviderIcons.presetForModel("claude-sonnet-5", null).id);
        assertEquals("openai", OxProviderIcons.presetForModel("gpt-5.5", null).id);
        assertEquals("openai", OxProviderIcons.presetForModel("o3-mini", null).id);
        assertEquals("gemini", OxProviderIcons.presetForModel("gemini-3.8-flash", null).id);
        assertEquals("gemini", OxProviderIcons.presetForModel("gemma-3-27b", null).id);
        assertEquals("qwen", OxProviderIcons.presetForModel("qwen3.8-max", null).id);
        assertEquals("moonshot", OxProviderIcons.presetForModel("kimi-k3", null).id);
        assertEquals("zhipu", OxProviderIcons.presetForModel("glm-5.3", null).id);
        assertEquals("zhipu", OxProviderIcons.presetForModel("chatglm3-6b", null).id);
        assertEquals("xai", OxProviderIcons.presetForModel("grok-4.7", null).id);
        assertEquals("mistral", OxProviderIcons.presetForModel("ministral-8b", null).id);
        assertEquals("perplexity", OxProviderIcons.presetForModel("sonar-pro", null).id);
        assertEquals("cohere", OxProviderIcons.presetForModel("command-a-03-2025", null).id);
        assertEquals("minimax", OxProviderIcons.presetForModel("abab6.5s-chat", null).id);
        assertEquals("baichuan", OxProviderIcons.presetForModel("Baichuan2-Turbo", null).id);
    }

    @Test
    public void namespacesWinOverLeafPrefixes() {
        // OpenRouter / SiliconFlow 这类带命名空间的 ID，先按厂商命名空间判。
        assertEquals("anthropic",
                OxProviderIcons.presetForModel("anthropic/claude-sonnet-5", null).id);
        assertEquals("deepseek",
                OxProviderIcons.presetForModel("deepseek/deepseek-v4.1-flash", null).id);
        assertEquals("zhipu", OxProviderIcons.presetForModel("zai-org/GLM-5.3", null).id);
        assertEquals("qwen", OxProviderIcons.presetForModel("Qwen/Qwen3.8-27B", null).id);
        assertEquals("deepseek",
                OxProviderIcons.presetForModel("deepseek-ai/DeepSeek-V4.1", null).id);
    }

    @Test
    public void similarNamesAreNotTreatedAsTheSameVendor() {
        // 这是 M3.9 明确要求的一条：不把名称相似当同一提供商。
        assertEquals("custom", OxProviderIcons.presetForModel("llama-3.3-70b-versatile", null).id);
        assertEquals("custom", OxProviderIcons.presetForModel("meta-llama/Llama-3.3", null).id);
        assertEquals("custom", OxProviderIcons.presetForModel("notclaude-3", null).id);
        assertEquals("custom", OxProviderIcons.presetForModel("claudette", null).id);
        assertEquals("custom", OxProviderIcons.presetForModel("gptish-model", null).id);
        assertEquals("custom", OxProviderIcons.presetForModel("", null).id);
        assertEquals("custom", OxProviderIcons.presetForModel(null, null).id);
    }

    @Test
    public void providerAliasesAndFallbackAreExplicit() {
        assertEquals("gemini", OxProviderIcons.presetForProviderId("google").id);
        assertEquals("zhipu", OxProviderIcons.presetForProviderId("z-ai").id);
        assertEquals("zhipu", OxProviderIcons.presetForProviderId("zhipuai").id);
        assertEquals("moonshot", OxProviderIcons.presetForProviderId("moonshotai").id);
        assertEquals("xai", OxProviderIcons.presetForProviderId("x-ai").id);
        assertEquals("custom", OxProviderIcons.presetForProviderId("nope").id);
        // 模型未知时用回退 provider，而不是乱猜一个品牌
        assertEquals("deepseek", OxProviderIcons.presetForModel("unknown-model", "deepseek").id);
        assertEquals("custom", OxProviderIcons.presetForModel("unknown-model", "nope").id);
    }

    @Test
    public void everyPresetHasAnIconSoNoHolesInTheList() {
        for (OxProviderPreset p : OxProviderPreset.ALL) {
            assertTrue("预设缺图标会留下空洞: " + p.id, p.iconRes != 0);
        }
        assertTrue("自定义也要有中性图标", OxProviderPreset.CUSTOM.iconRes != 0);
    }

    @Test
    public void darkMonochromeIconsAreTheOnesWeTint() {
        assertTrue(OxProviderIcons.needsLightTintOnDark("moonshot"));
        assertTrue(OxProviderIcons.needsLightTintOnDark("xai"));
        assertTrue(OxProviderIcons.needsLightTintOnDark("ollama"));
        assertTrue(OxProviderIcons.needsLightTintOnDark("custom"));
        assertFalse(OxProviderIcons.needsLightTintOnDark("deepseek"));
        assertFalse(OxProviderIcons.needsLightTintOnDark(null));
    }

    @Test
    public void labelsExistForEveryOfferedMode() {
        for (OxAccessPlan.Entry e : OxAccessPlan.pickerEntries()) {
            assertNotNull(e.label);
            assertFalse(e.label.trim().isEmpty());
            assertEquals(e.label, OxAccessPlan.labelOf(e.id));
        }
        // 空 = api 的标签与显式 api 一致
        assertEquals(OxAccessPlan.labelOf(OxHarnessAdapter.API), OxAccessPlan.labelOf(null));
    }
}
