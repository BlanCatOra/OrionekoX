package org.telegram.ox;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertSame;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

import java.util.ArrayList;
import java.util.HashSet;
import java.util.List;
import java.util.Locale;
import java.util.Set;

/**
 * B-01：Provider 预设列表的验收。
 *
 * <p>四条硬要求，逐条钉死：
 * <ol>
 *   <li>预设 ≥ 8 个</li>
 *   <li>按名称字母序（toLowerCase）</li>
 *   <li>大小写风格一致（首字母大写，不带中文前缀）</li>
 *   <li>id 唯一、URL 不重复</li>
 * </ol>
 *
 * <p>URL 出处在 {@code OxProviderPreset} 的注释里，逐条对应官方文档。
 */
public class OxProviderPresetListTest {

    @Test
    public void atLeastEightProviders() {
        // CUSTOM 不算「预设」——它是用户自己填的兜底项。
        int real = 0;
        for (OxProviderPreset p : OxProviderPreset.ALL) {
            if (p != OxProviderPreset.CUSTOM) real++;
        }
        assertTrue("预设应该 ≥ 8 个，实际 " + real, real >= 8);
    }

    @Test
    public void sortedByLowercaseName() {
        List<String> names = new ArrayList<>();
        for (OxProviderPreset p : OxProviderPreset.ALL) {
            if (p == OxProviderPreset.CUSTOM) continue;
            names.add(p.name.toLowerCase(Locale.ROOT));
        }
        List<String> sorted = new ArrayList<>(names);
        java.util.Collections.sort(sorted);
        assertEquals("预设没按字母序排", sorted, names);
    }

    @Test
    public void customIsLast() {
        List<OxProviderPreset> all = OxProviderPreset.ALL;
        assertSame("CUSTOM 应该排在最后",
                OxProviderPreset.CUSTOM, all.get(all.size() - 1));
    }

    @Test
    public void namesAreConsistentCase() {
        // B-01：大小写统一。规则是「按官方名称写法」。
        //
        // 能自动判的两条：
        // 1. 不能全大写（"OPENAI" 不行——官方是 "OpenAI"）
        // 2. 不能带中文（"阿里云百炼 Qwen" 不行——说明该放 note）
        //
        // 不判「不能全小写」：opencode serve / vLLM 这类官方名本来就是
        // 小写或驼峰，硬套「首字母大写」反而错。
        for (OxProviderPreset p : OxProviderPreset.ALL) {
            if (p == OxProviderPreset.CUSTOM) continue;
            String n = p.name;
            assertFalse("名称不该全大写：" + n, n.equals(n.toUpperCase(Locale.ROOT)));
            for (int i = 0; i < n.length(); i++) {
                char c = n.charAt(i);
                assertFalse("名称不该带中文：" + n, c >= 0x4E00 && c <= 0x9FFF);
            }
        }
    }

    @Test
    public void idsAreUnique() {
        Set<String> ids = new HashSet<>();
        for (OxProviderPreset p : OxProviderPreset.ALL) {
            assertTrue("id 重复：" + p.id, ids.add(p.id));
        }
    }

    @Test
    public void baseUrlsAreUnique() {
        // B-01 验收时发现 qwen 和 alibaba 两条 URL 完全一样——同一个后端
        // 占两个条目，用户不知道该选哪个。这条用例防止再出现。
        Set<String> urls = new HashSet<>();
        for (OxProviderPreset p : OxProviderPreset.ALL) {
            if (p == OxProviderPreset.CUSTOM) continue;
            if (p.baseUrl == null || p.baseUrl.isEmpty()) continue;
            assertTrue("Base URL 重复：" + p.baseUrl + "（" + p.id + "）",
                    urls.add(p.baseUrl));
        }
    }

    @Test
    public void moonshotUsesCurrentDomain() {
        // B-01：官方文档 platform.kimi.ai/docs/api/overview 给的是
        // api.moonshot.ai/v1。.cn 是旧域名。
        OxProviderPreset p = OxProviderPreset.byId("moonshot");
        assertNotNull(p);
        assertTrue("Moonshot 应该用 api.moonshot.ai，实际 " + p.baseUrl,
                p.baseUrl.contains("api.moonshot.ai"));
    }

    @Test
    public void minimaxUsesCurrentDomain() {
        // B-01：官方文档给的是 api.minimax.io/v1（国际）。
        // api.minimax.chat 已废弃。
        OxProviderPreset p = OxProviderPreset.byId("minimax");
        assertNotNull(p);
        assertTrue("MiniMax 应该用 api.minimax.io，实际 " + p.baseUrl,
                p.baseUrl.contains("api.minimax.io"));
    }

    @Test
    public void everyPresetHasBaseUrlExceptLocalAndCustom() {
        // 本机后端（Ollama / LM Studio / vLLM）和 CUSTOM 允许空 URL，
        // 其余必须有——空 URL 等于选了用不了。
        for (OxProviderPreset p : OxProviderPreset.ALL) {
            if (p == OxProviderPreset.CUSTOM) continue;
            if (p.baseUrl != null && p.baseUrl.contains("127.0.0.1")) continue;
            assertNotNull("预设 " + p.id + " 没有 Base URL", p.baseUrl);
            assertFalse("预设 " + p.id + " 的 Base URL 是空的", p.baseUrl.isEmpty());
        }
    }
}
