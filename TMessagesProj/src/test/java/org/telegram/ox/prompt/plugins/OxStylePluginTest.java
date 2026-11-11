package org.telegram.ox.prompt.plugins;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertNull;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

import java.util.LinkedHashMap;
import java.util.Map;

/**
 * P3-6：五个风格插件。
 *
 * <p>验收：五个插件各自 3 条用例，开启前后对比有记录。
 */
public class OxStylePluginTest {

    // ══════════ 1. 五个插件都存在 ══════════

    @Test
    public void fivePluginsAreDefined() {
        assertEquals("应有 5 个插件", 5, OxStylePlugin.ALL.size());
        assertEquals("应有 deai", "deai", OxStylePlugin.ALL.get(0).pluginId);
        assertEquals("应有 defensive", "defensive", OxStylePlugin.ALL.get(1).pluginId);
        assertEquals("应有 webnovel", "webnovel", OxStylePlugin.ALL.get(2).pluginId);
        assertEquals("应有 low_info", "low_info", OxStylePlugin.ALL.get(3).pluginId);
        assertEquals("应有 high_info", "high_info", OxStylePlugin.ALL.get(4).pluginId);
    }

    @Test
    public void everyPluginHasRequiredFields() {
        // P3-6：每个带 plugin_id / strength / applies_to / injection_position。
        for (OxStylePlugin.Plugin p : OxStylePlugin.ALL) {
            assertFalse(p.pluginId + " 应有 plugin_id", p.pluginId.isEmpty());
            assertFalse(p.pluginId + " 应有 name", p.name.isEmpty());
            assertFalse(p.pluginId + " 应有 description", p.description.isEmpty());
            assertFalse(p.pluginId + " 应有 applies_to", p.appliesTo.isEmpty());
            assertFalse(p.pluginId + " 应有 injection_position",
                    p.injectionPosition.isEmpty());
            assertFalse(p.pluginId + " 弱档指令不该为空", p.instructionWeak.isEmpty());
            assertFalse(p.pluginId + " 中档指令不该为空", p.instructionMedium.isEmpty());
            assertFalse(p.pluginId + " 强档指令不该为空", p.instructionStrong.isEmpty());
        }
    }

    @Test
    public void everyPluginHasThreeStrengths() {
        // P3-6：strength（弱/中/强）。
        assertEquals("应有 3 档", 3, OxStylePlugin.strengths().size());
        for (OxStylePlugin.Plugin p : OxStylePlugin.ALL) {
            String weak = p.instructionFor(OxStylePlugin.STRENGTH_WEAK);
            String medium = p.instructionFor(OxStylePlugin.STRENGTH_MEDIUM);
            String strong = p.instructionFor(OxStylePlugin.STRENGTH_STRONG);
            assertFalse(p.pluginId + " 弱档不该为空", weak.isEmpty());
            assertFalse(p.pluginId + " 中档不该为空", medium.isEmpty());
            assertFalse(p.pluginId + " 强档不该为空", strong.isEmpty());
            // 强档应比弱档长（更具体）
            assertTrue(p.pluginId + " 强档应比弱档长",
                    strong.length() > weak.length());
        }
    }

    @Test
    public void getByIdWorks() {
        assertNotNull("应能取 deai", OxStylePlugin.get("deai"));
        assertNotNull("应能取 low_info", OxStylePlugin.get("low_info"));
        assertNull("未知应返回 null", OxStylePlugin.get("nonexistent"));
        assertNull("null 应返回 null", OxStylePlugin.get(null));
    }

    @Test
    public void idsAreStable() {
        java.util.List<String> ids = OxStylePlugin.ids();
        assertEquals("应有 5 个", 5, ids.size());
        assertTrue("应含 deai", ids.contains("deai"));
        assertTrue("应含 high_info", ids.contains("high_info"));
    }

    // ══════════ 2. 插件一：去 AI 味 ══════════

    @Test
    public void deaiHasThreeCases() {
        // P3-6 验收：每个插件 3 条用例。
        OxStylePlugin.Plugin p = OxStylePlugin.DEAI;

        // 用例 1：三档指令各不相同，且强档最具体
        assertFalse("弱档与中档应不同", p.instructionWeak.equals(p.instructionMedium));
        assertFalse("中档与强档应不同", p.instructionMedium.equals(p.instructionStrong));
        assertTrue("强档应最长", p.instructionStrong.length() > p.instructionMedium.length());

        // 用例 2：强档应点名具体的模板词
        assertTrue("强档应点名「首先」", p.instructionStrong.contains("首先"));
        assertTrue("强档应点名「总之」", p.instructionStrong.contains("总之"));

        // 用例 3：检测参考词应含这些模板词
        assertTrue("检测词应含「首先」", p.detectHints.contains("首先"));
        assertTrue("检测词应含「值得注意的是」",
                p.detectHints.contains("值得注意的是"));
    }

    @Test
    public void deaiDetectsApplied() {
        OxStylePlugin.Plugin p = OxStylePlugin.DEAI;
        assertTrue("含模板词应判为未生效",
                p.looksApplied("首先，我们要考虑这个问题。"));
        assertFalse("不含模板词应判为已生效",
                p.looksApplied("这个问题的关键是缓存失效。"));
    }

    // ══════════ 3. 插件二：去防御性语言 ══════════

    @Test
    public void defensiveHasThreeCases() {
        OxStylePlugin.Plugin p = OxStylePlugin.DEFENSIVE;

        // 用例 1：三档都提到「直接」
        assertTrue("弱档应说直接", p.instructionWeak.contains("直接"));
        assertTrue("中档应说直接", p.instructionMedium.contains("直接"));
        assertTrue("强档应说直接", p.instructionStrong.contains("直接"));

        // 用例 2：强档应点名免责表达
        assertTrue("强档应点名「作为 AI」", p.instructionStrong.contains("作为 AI"));
        assertTrue("强档应点名「建议咨询专业人士」",
                p.instructionStrong.contains("建议咨询专业人士"));

        // 用例 3：检测词应含这些
        assertTrue("检测词应含「作为 AI」", p.detectHints.contains("作为 AI"));
        assertTrue("检测词应含「我只是」", p.detectHints.contains("我只是"));
    }

    @Test
    public void defensiveDetectsApplied() {
        OxStylePlugin.Plugin p = OxStylePlugin.DEFENSIVE;
        assertTrue("含免责应判为未生效",
                p.looksApplied("作为 AI，我无法提供医疗建议。"));
        assertFalse("不含免责应判为已生效",
                p.looksApplied("这个方案的风险是缓存击穿。"));
    }

    // ══════════ 4. 插件三：去网文味 ══════════

    @Test
    public void webnovelHasThreeCases() {
        OxStylePlugin.Plugin p = OxStylePlugin.WEBNOVEL;

        // 用例 1：三档都提到具体描写
        assertTrue("弱档应说具体", p.instructionWeak.contains("具体"));
        assertTrue("中档应说具体", p.instructionMedium.contains("具体"));
        assertTrue("强档应说具体", p.instructionStrong.contains("具体"));

        // 用例 2：强档应点名网文套话
        assertTrue("强档应点名「嘴角勾起」",
                p.instructionStrong.contains("嘴角勾起"));
        assertTrue("强档应点名「眼底闪过」",
                p.instructionStrong.contains("眼底闪过"));

        // 用例 3：检测词应含这些
        assertTrue("检测词应含「嘴角勾起」", p.detectHints.contains("嘴角勾起"));
        assertTrue("检测词应含「心中一凛」", p.detectHints.contains("心中一凛"));
    }

    @Test
    public void webnovelDetectsApplied() {
        OxStylePlugin.Plugin p = OxStylePlugin.WEBNOVEL;
        assertTrue("含套话应判为未生效",
                p.looksApplied("他嘴角勾起一抹弧度，眼底闪过一丝寒意。"));
        assertFalse("不含套话应判为已生效",
                p.looksApplied("他把杯子放在桌上，没说话。"));
    }

    // ══════════ 5. 插件四：去低信息密度 ══════════

    @Test
    public void lowInfoHasThreeCases() {
        OxStylePlugin.Plugin p = OxStylePlugin.LOW_INFO;

        // 用例 1：三档指令各不相同，且强档最具体
        assertFalse("弱档与中档应不同", p.instructionWeak.equals(p.instructionMedium));
        assertFalse("中档与强档应不同", p.instructionMedium.equals(p.instructionStrong));
        assertTrue("强档应最长", p.instructionStrong.length() > p.instructionMedium.length());

        // 用例 2：强档应点名空话
        assertTrue("强档应点名「这很重要」",
                p.instructionStrong.contains("这很重要"));
        assertTrue("强档应说删掉重复", p.instructionStrong.contains("重复"));

        // 用例 3：检测词应含这些
        assertTrue("检测词应含「这很重要」", p.detectHints.contains("这很重要"));
        assertTrue("检测词应含「需要注意的是」",
                p.detectHints.contains("需要注意的是"));
    }

    @Test
    public void lowInfoDetectsApplied() {
        OxStylePlugin.Plugin p = OxStylePlugin.LOW_INFO;
        assertTrue("含空话应判为未生效",
                p.looksApplied("这很重要。需要注意的是，我们要小心。"));
        assertFalse("不含空话应判为已生效",
                p.looksApplied("缓存命中率从 60% 提到 95%。"));
    }

    // ══════════ 6. 插件五：去超高信息密度 ══════════

    @Test
    public void highInfoHasThreeCases() {
        OxStylePlugin.Plugin p = OxStylePlugin.HIGH_INFO;

        // 用例 1：三档都提到展开
        assertTrue("弱档应说展开", p.instructionWeak.contains("展开"));
        assertTrue("中档应说展开", p.instructionMedium.contains("展开"));
        assertTrue("强档应说展开", p.instructionStrong.contains("展开"));

        // 用例 2：强档应说一句话只讲一件事
        assertTrue("强档应说一句话只讲一件事",
                p.instructionStrong.contains("一句话只讲一件事"));

        // 用例 3：强档应说术语解释
        assertTrue("强档应说术语解释",
                p.instructionStrong.contains("白话解释"));
    }

    @Test
    public void highInfoHasNoDetectHints() {
        // high_info 是「加信息」，没有可检测的套话。
        assertTrue("不该有检测词", OxStylePlugin.HIGH_INFO.detectHints.isEmpty());
        assertFalse("空输出不该判为生效",
                OxStylePlugin.HIGH_INFO.looksApplied(""));
    }

    // ══════════ 7. 正面指令为主 ══════════

    @Test
    public void instructionsArePositive() {
        // P3-6：以正面指令为主，禁止词只作检测参考。
        for (OxStylePlugin.Plugin p : OxStylePlugin.ALL) {
            // 三档指令里「直接/具体/展开/信息」这类正面词应出现
            String all = p.instructionWeak + p.instructionMedium + p.instructionStrong;
            boolean hasPositive = all.contains("直接") || all.contains("具体")
                    || all.contains("展开") || all.contains("信息")
                    || all.contains("像") || all.contains("落到");
            assertTrue(p.pluginId + " 应有正面指令", hasPositive);
        }
    }

    @Test
    public void detectHintsAreNotUsedForFiltering() {
        // P3-6：禁止词只作检测参考，不拿去硬过滤。
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/prompt/plugins/OxStylePlugin.java");
        // 不该有「替换」「删除」「过滤」这类硬处理
        assertFalse("不该有 replace 硬过滤", src.contains("output.replace("));
        assertFalse("不该有 filter 硬过滤", src.contains(".filter("));
        assertTrue("应只有 looksApplied 检测", src.contains("looksApplied"));
    }

    // ══════════ 8. 冲突检测与降档 ══════════

    @Test
    public void conflictDetectedWhenBothStrong() {
        // P3-6：low_info 与 high_info 同时高强度开启时提示冲突。
        OxStylePlugin.Conflict c = OxStylePlugin.checkConflict(
                OxStylePlugin.STRENGTH_STRONG, OxStylePlugin.STRENGTH_STRONG);
        assertTrue("应检测到冲突", c.hasConflict);
        assertEquals("冲突方应是 low_info", "low_info", c.a);
        assertEquals("冲突方应是 high_info", "high_info", c.b);
        assertEquals("建议降到中档", OxStylePlugin.STRENGTH_MEDIUM,
                c.suggestedStrength);
        assertFalse("应有说明", c.message.isEmpty());
    }

    @Test
    public void noConflictWhenOnlyOneEnabled() {
        OxStylePlugin.Conflict c = OxStylePlugin.checkConflict(
                OxStylePlugin.STRENGTH_STRONG, null);
        assertFalse("只开一个不该冲突", c.hasConflict);

        OxStylePlugin.Conflict c2 = OxStylePlugin.checkConflict(
                null, OxStylePlugin.STRENGTH_STRONG);
        assertFalse("只开另一个不该冲突", c2.hasConflict);
    }

    @Test
    public void noConflictWhenNotBothStrong() {
        OxStylePlugin.Conflict c = OxStylePlugin.checkConflict(
                OxStylePlugin.STRENGTH_STRONG, OxStylePlugin.STRENGTH_MEDIUM);
        assertFalse("一强一中不该冲突", c.hasConflict);

        OxStylePlugin.Conflict c2 = OxStylePlugin.checkConflict(
                OxStylePlugin.STRENGTH_WEAK, OxStylePlugin.STRENGTH_STRONG);
        assertFalse("一弱一强不该冲突", c2.hasConflict);
    }

    @Test
    public void conflictForcesDowngrade() {
        // P3-6：强制降档。
        String low = OxStylePlugin.applyConflictDowngrade(
                OxStylePlugin.STRENGTH_STRONG, OxStylePlugin.STRENGTH_STRONG, true);
        assertEquals("low_info 应降到中档", OxStylePlugin.STRENGTH_MEDIUM, low);

        String high = OxStylePlugin.applyConflictDowngrade(
                OxStylePlugin.STRENGTH_STRONG, OxStylePlugin.STRENGTH_STRONG, false);
        assertEquals("high_info 应降到中档", OxStylePlugin.STRENGTH_MEDIUM, high);
    }

    @Test
    public void noDowngradeWithoutConflict() {
        String low = OxStylePlugin.applyConflictDowngrade(
                OxStylePlugin.STRENGTH_STRONG, null, true);
        assertEquals("无冲突不该降档", OxStylePlugin.STRENGTH_STRONG, low);
    }

    // ══════════ 9. 组装注入文本 ══════════

    @Test
    public void buildInjectionWithOnePlugin() {
        Map<String, String> enabled = new LinkedHashMap<>();
        enabled.put("deai", OxStylePlugin.STRENGTH_MEDIUM);
        String injection = OxStylePlugin.buildInjection(enabled);
        assertFalse("应有内容", injection.isEmpty());
        assertTrue("应含中档指令",
                injection.contains(OxStylePlugin.DEAI.instructionMedium));
    }

    @Test
    public void buildInjectionWithMultiplePlugins() {
        Map<String, String> enabled = new LinkedHashMap<>();
        enabled.put("deai", OxStylePlugin.STRENGTH_MEDIUM);
        enabled.put("defensive", OxStylePlugin.STRENGTH_MEDIUM);
        String injection = OxStylePlugin.buildInjection(enabled);
        // 两段用换行分隔
        assertTrue("应含 deai 指令",
                injection.contains(OxStylePlugin.DEAI.instructionMedium));
        assertTrue("应含 defensive 指令",
                injection.contains(OxStylePlugin.DEFENSIVE.instructionMedium));
        assertTrue("应用换行分隔", injection.contains("\n"));
    }

    @Test
    public void buildInjectionEmptyWhenNoneEnabled() {
        assertEquals("没开插件应返回空", "",
                OxStylePlugin.buildInjection(new LinkedHashMap<>()));
    }

    @Test
    public void buildInjectionAppliesConflictDowngrade() {
        // 两个都开强档 → 组装时应自动降到中档。
        Map<String, String> enabled = new LinkedHashMap<>();
        enabled.put("low_info", OxStylePlugin.STRENGTH_STRONG);
        enabled.put("high_info", OxStylePlugin.STRENGTH_STRONG);
        String injection = OxStylePlugin.buildInjection(enabled);

        assertTrue("应含 low_info 中档指令",
                injection.contains(OxStylePlugin.LOW_INFO.instructionMedium));
        assertFalse("不该含 low_info 强档指令",
                injection.contains(OxStylePlugin.LOW_INFO.instructionStrong));
        assertTrue("应含 high_info 中档指令",
                injection.contains(OxStylePlugin.HIGH_INFO.instructionMedium));
    }

    @Test
    public void buildInjectionIsDeterministic() {
        Map<String, String> enabled = new LinkedHashMap<>();
        enabled.put("deai", OxStylePlugin.STRENGTH_STRONG);
        enabled.put("webnovel", OxStylePlugin.STRENGTH_WEAK);
        String a = OxStylePlugin.buildInjection(enabled);
        String b = OxStylePlugin.buildInjection(enabled);
        assertEquals("两次应一致", a, b);
    }

    // ══════════ 10. 强度校验 ══════════

    @Test
    public void isValidStrengthWorks() {
        assertTrue("weak 合法", OxStylePlugin.isValidStrength(OxStylePlugin.STRENGTH_WEAK));
        assertTrue("medium 合法",
                OxStylePlugin.isValidStrength(OxStylePlugin.STRENGTH_MEDIUM));
        assertTrue("strong 合法",
                OxStylePlugin.isValidStrength(OxStylePlugin.STRENGTH_STRONG));
        assertFalse("未知非法", OxStylePlugin.isValidStrength("bogus"));
        assertFalse("null 非法", OxStylePlugin.isValidStrength(null));
    }

    @Test
    public void instructionForDefaultsToMedium() {
        OxStylePlugin.Plugin p = OxStylePlugin.DEAI;
        assertEquals("null 应回中档", p.instructionMedium, p.instructionFor(null));
        assertEquals("未知应回中档", p.instructionMedium, p.instructionFor("bogus"));
    }

    // ══════════ 11. 序列化 ══════════

    @Test
    public void pluginSerializesToJson() {
        org.json.JSONObject o = OxStylePlugin.DEAI.toJson();
        assertEquals("plugin_id 应正确", "deai", o.optString("plugin_id"));
        assertEquals("applies_to 应正确", "assistant", o.optString("applies_to"));
        assertEquals("injection_position 应正确", "after_system",
                o.optString("injection_position"));
        org.json.JSONArray strengths = o.optJSONArray("strengths");
        assertNotNull("应有 strengths", strengths);
        assertEquals("应有 3 档", 3, strengths.length());
    }

    // ══════════ 12. 注入位置 ══════════

    @Test
    public void allPluginsInjectAfterSystem() {
        // 五个插件都注入在系统提示后。
        for (OxStylePlugin.Plugin p : OxStylePlugin.ALL) {
            assertEquals(p.pluginId + " 应注入系统提示后",
                    OxStylePlugin.INJECT_AFTER_SYSTEM, p.injectionPosition);
        }
    }

    @Test
    public void allPluginsApplyToAssistant() {
        for (OxStylePlugin.Plugin p : OxStylePlugin.ALL) {
            assertEquals(p.pluginId + " 应适用于助手输出",
                    OxStylePlugin.APPLIES_TO_ASSISTANT, p.appliesTo);
        }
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
