package org.telegram.ox;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertNull;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

/** B-07：模型目录的有效性、deprecated 标记、过期判定。 */
public class OxModelCatalogTest {

    @Test
    public void activeIdsAreNotEmpty() {
        String[] ids = OxModelCatalog.activeIds();
        assertTrue("有效模型列表不能为空", ids.length > 0);
    }

    @Test
    public void activeIdsHaveNoDeprecated() {
        // B-07 验收：预设里每个模型名都不能是 deprecated。
        for (String id : OxModelCatalog.activeIds()) {
            assertFalse("有效列表里不该有已下线模型：" + id,
                    OxModelCatalog.isDeprecated(id));
        }
    }

    @Test
    public void activeIdsAreUnique() {
        String[] ids = OxModelCatalog.activeIds();
        java.util.Set<String> seen = new java.util.HashSet<>();
        for (String id : ids) {
            assertTrue("有效列表里有重复：" + id, seen.add(id));
        }
    }

    @Test
    public void deepseekUsesCurrentModelName() {
        // B-07：官方文档 api-docs.deepseek.com/guides/reasoning_model
        // 明确写 "Use deepseek-flash as the model name"。
        boolean hasFlash = false;
        for (String id : OxModelCatalog.activeIds()) {
            if ("deepseek-flash".equals(id)) { hasFlash = true; break; }
        }
        assertTrue("有效列表里应该有 deepseek-flash", hasFlash);
    }

    @Test
    public void legacyDeepseekNamesAreDeprecated() {
        // 官方明确写 "the corresponding models have been retired"。
        assertTrue(OxModelCatalog.isDeprecated("deepseek-chat"));
        assertTrue(OxModelCatalog.isDeprecated("deepseek-reasoner"));
        assertTrue(OxModelCatalog.isDeprecated("deepseek-v4-flash"));
        assertTrue(OxModelCatalog.isDeprecated("deepseek-v4-flash-vision-exp"));
    }

    @Test
    public void legacyOpenAiAndAnthropicNamesAreDeprecated() {
        assertTrue(OxModelCatalog.isDeprecated("gpt-4o"));
        assertTrue(OxModelCatalog.isDeprecated("gpt-4o-mini"));
        assertTrue(OxModelCatalog.isDeprecated("claude-sonnet-4"));
        assertTrue(OxModelCatalog.isDeprecated("claude-3-5-sonnet"));
    }

    @Test
    public void unknownIdIsNotDeprecated() {
        // 用户自定义的模型不能被误标 deprecated。
        assertFalse(OxModelCatalog.isDeprecated("my-custom-model"));
        assertFalse(OxModelCatalog.isDeprecated(null));
        assertFalse(OxModelCatalog.isDeprecated(""));
    }

    @Test
    public void builtinHasBothActiveAndDeprecated() {
        java.util.List<OxModelCatalog.Entry> all = OxModelCatalog.builtin();
        assertTrue("内置目录不能为空", all.size() > 0);
        int active = 0, deprecated = 0;
        for (OxModelCatalog.Entry e : all) {
            if (e.deprecated) deprecated++; else active++;
        }
        assertTrue("内置目录里应该有有效模型", active > 0);
        assertTrue("内置目录里应该有已下线模型（不删只标）", deprecated > 0);
    }

    @Test
    public void builtinGeneratedAtIsIso8601() {
        String at = OxModelCatalog.builtinGeneratedAt();
        assertNotNull(at);
        // 形如 2026-11-11T00:00:00Z
        assertTrue("generatedAt 应该是 ISO 8601 UTC：" + at,
                at.matches("\\d{4}-\\d{2}-\\d{2}T\\d{2}:\\d{2}:\\d{2}Z"));
    }

    @Test
    public void staleDaysIsThirty() {
        assertEquals(30, OxModelCatalog.STALE_DAYS);
    }

    @Test
    public void everyEntryHasProvider() {
        for (OxModelCatalog.Entry e : OxModelCatalog.builtin()) {
            assertNotNull(e.provider);
            assertFalse("模型 " + e.id + " 没有 provider", e.provider.trim().isEmpty());
        }
    }
}
