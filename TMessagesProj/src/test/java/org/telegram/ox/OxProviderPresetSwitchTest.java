package org.telegram.ox;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

/**
 * B-05：切换 Provider 后 Base URL 该填什么。
 *
 * <p>原来只在输入框为空时才填，导致「从 DeepSeek 切到 OpenAI，URL 还是
 * deepseek.com」。这组用例把四条规则钉死。
 */
public class OxProviderPresetSwitchTest {

    private static OxProviderPreset preset(String id) {
        return OxProviderPreset.byId(id);
    }

    /** 空输入框 → 填新预设。 */
    @Test
    public void emptyFieldTakesNextPreset() {
        OxProviderPreset openai = preset("openai");
        assertNotNull(openai);
        assertEquals(openai.baseUrl,
                OxProviderPreset.baseUrlAfterSwitch("", "deepseek", openai));
    }

    /** 当前值仍是旧 provider 的预设（用户没改过）→ 换成新预设。 */
    @Test
    public void untouchedPreviousPresetIsReplaced() {
        OxProviderPreset deepseek = preset("deepseek");
        OxProviderPreset openai = preset("openai");
        assertNotNull(deepseek);
        assertNotNull(openai);
        assertEquals(openai.baseUrl,
                OxProviderPreset.baseUrlAfterSwitch(deepseek.baseUrl, "deepseek", openai));
    }

    /** 用户手改过 URL → 保留，不被预设覆盖。 */
    @Test
    public void userEditedUrlSurvivesSwitch() {
        OxProviderPreset openai = preset("openai");
        assertNotNull(openai);
        String mine = "https://my-gateway.example.com/v1";
        assertEquals(mine,
                OxProviderPreset.baseUrlAfterSwitch(mine, "deepseek", openai));
    }

    /** 新 provider 没有预设 URL（自定义）→ 保持原值不动。 */
    @Test
    public void customProviderKeepsCurrentValue() {
        OxProviderPreset custom = preset("custom");
        assertNotNull(custom);
        assertTrue(custom.baseUrl.isEmpty());
        assertEquals("https://whatever.example.com/v1",
                OxProviderPreset.baseUrlAfterSwitch(
                        "https://whatever.example.com/v1", "openai", custom));
    }

    /** 前后空白要 trim 掉再比较，不能因为空格判成「用户改过」。 */
    @Test
    public void whitespaceIsTrimmedBeforeCompare() {
        OxProviderPreset deepseek = preset("deepseek");
        OxProviderPreset openai = preset("openai");
        assertNotNull(deepseek);
        assertNotNull(openai);
        assertEquals(openai.baseUrl,
                OxProviderPreset.baseUrlAfterSwitch(
                        "  " + deepseek.baseUrl + "  ", "deepseek", openai));
    }

    /** null 输入不崩，按空处理。 */
    @Test
    public void nullCurrentIsTreatedAsEmpty() {
        OxProviderPreset openai = preset("openai");
        assertNotNull(openai);
        assertEquals(openai.baseUrl,
                OxProviderPreset.baseUrlAfterSwitch(null, "deepseek", openai));
    }

    /**
     * 未知的 previousId（首次配置）→ byId 回落到 CUSTOM，没有预设 URL。
     * 用户此刻是在「切到某个具体 provider」，要的就是那个 provider 的地址，
     * 所以覆盖掉输入框里的旧值。
     */
    @Test
    public void unknownPreviousIdTakesNextPreset() {
        OxProviderPreset openai = preset("openai");
        assertNotNull(openai);
        assertEquals(openai.baseUrl,
                OxProviderPreset.baseUrlAfterSwitch(
                        "https://first-time.example.com/v1", "no-such-provider", openai));
    }

    /**
     * 从「自定义（BYOK）」切到具体 provider → 覆盖。
     *
     * <p>这是真机实测抓到的：预设显示 OpenAI 了，Base URL 还停在
     * api.deepseek.com，因为旧 provider 是 custom（预设 URL 为空），
     * 被误判成「用户改过」。
     */
    @Test
    public void customToConcreteProviderOverrides() {
        OxProviderPreset openai = preset("openai");
        assertNotNull(openai);
        assertEquals(openai.baseUrl,
                OxProviderPreset.baseUrlAfterSwitch(
                        "https://api.deepseek.com", "custom", openai));
    }

    /** 从具体 provider 切到自定义 → 保持原值（自定义没有预设）。 */
    @Test
    public void concreteToCustomKeepsCurrent() {
        OxProviderPreset custom = preset("custom");
        assertNotNull(custom);
        assertEquals("https://api.deepseek.com",
                OxProviderPreset.baseUrlAfterSwitch(
                        "https://api.deepseek.com", "openai", custom));
    }

    /** 每个预设的 baseUrl 都不能带尾部斜杠——拼接 path 时会出双斜杠。 */
    @Test
    public void noPresetHasTrailingSlash() {
        for (OxProviderPreset p : OxProviderPreset.ALL) {
            if (p.baseUrl == null || p.baseUrl.isEmpty()) continue;
            assertTrue("预设 " + p.id + " 的 baseUrl 带尾部斜杠: " + p.baseUrl,
                    !p.baseUrl.endsWith("/"));
        }
    }

    /** 每个预设的 baseUrl 必须有协议头，否则请求发不出去。 */
    @Test
    public void everyPresetHasScheme() {
        for (OxProviderPreset p : OxProviderPreset.ALL) {
            if (p.baseUrl == null || p.baseUrl.isEmpty()) continue;
            assertTrue("预设 " + p.id + " 的 baseUrl 缺协议: " + p.baseUrl,
                    p.baseUrl.startsWith("http://") || p.baseUrl.startsWith("https://"));
        }
    }

    /** 预设 id 不能重复——byId 只返回第一个。 */
    @Test
    public void presetIdsAreUnique() {
        java.util.Set<String> seen = new java.util.HashSet<>();
        for (OxProviderPreset p : OxProviderPreset.ALL) {
            assertTrue("重复的预设 id: " + p.id, seen.add(p.id));
        }
    }
}
