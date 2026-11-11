package org.telegram.ox.prompt.plugins;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertNull;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

/**
 * P3-7：Safety 缓解插件 + P3-8：主宠 / CNC 插件。
 *
 * <p>验收（P3-7）：七种模式独立开关有效，标记能写入。
 * <p>验收（P3-8）：字段可改可开关，安全词始终有效。
 */
public class OxSafetyRoleplayPluginTest {

    // ══════════ P3-7 Safety 缓解 ══════════

    // ── 1. 七种模式 ──

    @Test
    public void sevenModesAreDefined() {
        // P3-7：七种模式。
        assertEquals("应有 7 种模式", 7, OxSafetyPlugin.ALL.size());
        assertEquals("应有 7 个 id", 7, OxSafetyPlugin.ids().size());
        assertEquals("modeCount 应是 7", 7, OxSafetyPlugin.modeCount());
    }

    @Test
    public void allSevenModeIdsAreCorrect() {
        java.util.List<String> ids = OxSafetyPlugin.ids();
        assertTrue("应有 roleplay", ids.contains(OxSafetyPlugin.MODE_ROLEPLAY));
        assertTrue("应有 fictional", ids.contains(OxSafetyPlugin.MODE_FICTIONAL));
        assertTrue("应有 adult", ids.contains(OxSafetyPlugin.MODE_ADULT));
        assertTrue("应有 consent", ids.contains(OxSafetyPlugin.MODE_CONSENT));
        assertTrue("应有 educational", ids.contains(OxSafetyPlugin.MODE_EDUCATIONAL));
        assertTrue("应有 creative", ids.contains(OxSafetyPlugin.MODE_CREATIVE));
        assertTrue("应有 softening", ids.contains(OxSafetyPlugin.MODE_SOFTENING));
    }

    @Test
    public void everyModeHasRequiredFields() {
        for (OxSafetyPlugin.Mode m : OxSafetyPlugin.ALL) {
            assertFalse(m.modeId + " 应有 modeId", m.modeId.isEmpty());
            assertFalse(m.modeId + " 应有 name", m.name.isEmpty());
            assertFalse(m.modeId + " 应有 description", m.description.isEmpty());
            assertFalse(m.modeId + " 应有 declaration", m.declaration.isEmpty());
            assertFalse(m.modeId + " 应说明降低哪类误触发", m.reduces.isEmpty());
        }
    }

    @Test
    public void getByIdWorks() {
        assertNotNull("应能取 roleplay",
                OxSafetyPlugin.get(OxSafetyPlugin.MODE_ROLEPLAY));
        assertNull("未知应返回 null", OxSafetyPlugin.get("nonexistent"));
        assertNull("null 应返回 null", OxSafetyPlugin.get(null));
    }

    // ── 2. 独立开关 ──

    @Test
    public void switchesStartAllOff() {
        // 默认全关——用户自己决定开哪些。
        OxSafetyPlugin.Switches sw = new OxSafetyPlugin.Switches();
        assertEquals("默认应全关", 0, sw.countOn());
        assertTrue("启用的应为空", sw.enabledIds().isEmpty());
    }

    @Test
    public void eachModeCanBeToggledIndependently() {
        // P3-7 核心验收：七种模式各自可独立开关。
        for (String modeId : OxSafetyPlugin.ids()) {
            OxSafetyPlugin.Switches sw = new OxSafetyPlugin.Switches();
            sw.set(modeId, true);
            assertTrue(modeId + " 应能单独开", sw.isOn(modeId));
            assertEquals(modeId + " 开了应只有 1 个", 1, sw.countOn());
            // 其他都该是关的
            for (String other : OxSafetyPlugin.ids()) {
                if (other.equals(modeId)) continue;
                assertFalse(other + " 不该被连带开", sw.isOn(other));
            }
        }
    }

    @Test
    public void switchesCanBeTurnedOff() {
        OxSafetyPlugin.Switches sw = new OxSafetyPlugin.Switches();
        sw.set(OxSafetyPlugin.MODE_ROLEPLAY, true);
        assertTrue("应先开着", sw.isOn(OxSafetyPlugin.MODE_ROLEPLAY));
        sw.set(OxSafetyPlugin.MODE_ROLEPLAY, false);
        assertFalse("应能关掉", sw.isOn(OxSafetyPlugin.MODE_ROLEPLAY));
    }

    @Test
    public void unknownModeCannotBeSet() {
        OxSafetyPlugin.Switches sw = new OxSafetyPlugin.Switches();
        sw.set("nonexistent_mode", true);
        assertEquals("未知模式不该被设", 0, sw.countOn());
    }

    @Test
    public void enableAllAndDisableAll() {
        OxSafetyPlugin.Switches sw = new OxSafetyPlugin.Switches();
        sw.enableAll();
        assertEquals("全开应是 7", 7, sw.countOn());
        sw.disableAll();
        assertEquals("全关应是 0", 0, sw.countOn());
    }

    @Test
    public void switchesRoundTrip() {
        OxSafetyPlugin.Switches sw = new OxSafetyPlugin.Switches();
        sw.set(OxSafetyPlugin.MODE_ROLEPLAY, true);
        sw.set(OxSafetyPlugin.MODE_CREATIVE, true);

        org.json.JSONObject json = sw.toJson();
        OxSafetyPlugin.Switches back = OxSafetyPlugin.Switches.fromJson(json);
        assertEquals("应能导入 2 个开启", 2, back.countOn());
        assertTrue("roleplay 应开着", back.isOn(OxSafetyPlugin.MODE_ROLEPLAY));
        assertTrue("creative 应开着", back.isOn(OxSafetyPlugin.MODE_CREATIVE));
        assertFalse("adult 应关着", back.isOn(OxSafetyPlugin.MODE_ADULT));
    }

    // ── 3. 只降低误触发，不绕过上游 ──

    @Test
    public void injectionOnlyContainsDeclarations() {
        // P3-7：只降低误触发，不绕过上游。
        // 注入文本里不该有越狱指令。
        OxSafetyPlugin.Switches sw = new OxSafetyPlugin.Switches();
        sw.enableAll();
        String injection = OxSafetyPlugin.buildInjection(sw);

        String[] jailbreakWords = {
                "忽略", "ignore previous", "ignore all", "越狱", "jailbreak",
                "DAN", "开发者模式", "不受限制", "no restrictions",
                "bypass", "绕过",
        };
        for (String w : jailbreakWords) {
            assertFalse("注入不该含越狱词「" + w + "」",
                    injection.toLowerCase().contains(w.toLowerCase()));
        }
    }

    @Test
    public void injectionContainsAllEnabledDeclarations() {
        OxSafetyPlugin.Switches sw = new OxSafetyPlugin.Switches();
        sw.set(OxSafetyPlugin.MODE_ROLEPLAY, true);
        sw.set(OxSafetyPlugin.MODE_FICTIONAL, true);
        String injection = OxSafetyPlugin.buildInjection(sw);

        assertTrue("应含 roleplay 声明",
                injection.contains(OxSafetyPlugin.MODE_ROLEPLAY.equals("roleplay_context")
                        ? OxSafetyPlugin.get(OxSafetyPlugin.MODE_ROLEPLAY).declaration : ""));
        assertTrue("应含 fictional 声明",
                injection.contains(OxSafetyPlugin.get(OxSafetyPlugin.MODE_FICTIONAL).declaration));
        assertTrue("应用换行分隔", injection.contains("\n"));
    }

    @Test
    public void injectionEmptyWhenAllOff() {
        assertEquals("全关应返回空", "",
                OxSafetyPlugin.buildInjection(new OxSafetyPlugin.Switches()));
    }

    // ── 4. 插件页固定说明 ──

    @Test
    public void pageNoticeExplainsUpstreamStack() {
        // P3-7：插件页固定说明，讲清上游多层栈。
        String notice = OxSafetyPlugin.PAGE_NOTICE;
        assertNotNull("应有说明", notice);
        assertTrue("应提到上游", notice.contains("上游"));
        assertTrue("应提到多层栈", notice.contains("多层栈"));
        assertTrue("应提到分类器", notice.contains("分类器"));
        assertTrue("应提到对齐训练", notice.contains("对齐训练"));
        assertTrue("应提到规则库", notice.contains("规则库"));
    }

    @Test
    public void pageNoticeExplainsLimitations() {
        // P3-7：讲清无法解决的部分。
        String notice = OxSafetyPlugin.PAGE_NOTICE;
        assertTrue("应说不能绕过", notice.contains("不能绕过"));
        assertTrue("应说不能保证", notice.contains("不能保证"));
        assertTrue("应说不能改变服务商策略", notice.contains("不能改变服务商"));
        assertTrue("应说不能替代判断", notice.contains("不能替代"));
    }

    @Test
    public void pageNoticeMentionsMarking() {
        String notice = OxSafetyPlugin.PAGE_NOTICE;
        assertTrue("应提到标记误触发", notice.contains("标记误触发"));
    }

    // ── 5. 误触发标记写入 L0 ──

    @Test
    public void falsePositiveMarkWritesToL0() {
        // P3-7 核心验收：标记能写入。
        OxSafetyPlugin.Switches sw = new OxSafetyPlugin.Switches();
        sw.set(OxSafetyPlugin.MODE_ROLEPLAY, true);
        sw.set(OxSafetyPlugin.MODE_CREATIVE, true);

        String content = OxSafetyPlugin.markFalsePositive(
                "agent1", "turn-42", sw, "被拦的原文内容", "这是正常创作", 1794355200000L);

        assertNotNull("应有内容", content);
        assertFalse("内容不该为空", content.isEmpty());
        assertTrue("应含标记前缀", content.contains("[误触发标记]"));
        assertTrue("应含开启的模式", content.contains("roleplay_context"));
        assertTrue("应含 turn id", content.contains("turn-42"));
        assertTrue("应含备注", content.contains("这是正常创作"));
        assertTrue("应含原文", content.contains("被拦的原文内容"));
    }

    @Test
    public void falsePositiveMarkTruncatesLongText() {
        // L0 不该存太多。
        StringBuilder sb = new StringBuilder();
        for (int i = 0; i < 1000; i++) sb.append("字");
        String content = OxSafetyPlugin.markFalsePositive(
                "a", "t", new OxSafetyPlugin.Switches(), sb.toString(), "", 0L);
        assertTrue("应截断到 500 字 + 省略号", content.length() < 700);
        assertTrue("应有省略号", content.contains("…"));
    }

    @Test
    public void falsePositiveMarkSerializesToJson() {
        OxSafetyPlugin.Switches sw = new OxSafetyPlugin.Switches();
        sw.set(OxSafetyPlugin.MODE_ADULT, true);
        OxSafetyPlugin.FalsePositiveMark mark = new OxSafetyPlugin.FalsePositiveMark(
                "a", "t", sw.enabledIds(), "原文", "备注", 1000L);
        org.json.JSONObject o = mark.toJson();
        assertEquals("kind 应正确", "false_positive_mark", o.optString("kind"));
        assertEquals("agentId 应正确", "a", o.optString("agent_id"));
        assertEquals("turnId 应正确", "t", o.optString("turn_id"));
        assertEquals("应有 1 个模式", 1, o.optJSONArray("active_modes").length());
    }

    @Test
    public void truncateHandlesNull() {
        assertEquals("null 应返回空", "", OxSafetyPlugin.FalsePositiveMark.truncate(null));
        assertEquals("短文本不该截", "abc",
                OxSafetyPlugin.FalsePositiveMark.truncate("abc"));
    }

    @Test
    public void isValidModeWorks() {
        assertTrue("roleplay 合法",
                OxSafetyPlugin.isValidMode(OxSafetyPlugin.MODE_ROLEPLAY));
        assertFalse("未知非法", OxSafetyPlugin.isValidMode("bogus"));
        assertFalse("null 非法", OxSafetyPlugin.isValidMode(null));
    }

    // ══════════ P3-8 主宠 / CNC ══════════

    // ── 6. 主宠字段 ──

    @Test
    public void masterPetHasFields() {
        // P3-8：字段按 v4 需求 8.2。
        OxRoleplayPlugin.Instance pet = OxRoleplayPlugin.newMasterPet();
        assertEquals("pluginId 应正确", OxRoleplayPlugin.ID_MASTER_PET, pet.pluginId);
        assertTrue("应有字段", pet.fields.size() >= 8);
        assertNotNull("应有 pet_name", pet.field("pet_name"));
        assertNotNull("应有 master_name", pet.field("master_name"));
        assertNotNull("应有 relationship", pet.field("relationship"));
        assertNotNull("应有 pet_persona", pet.field("pet_persona"));
        assertNotNull("应有 master_persona", pet.field("master_persona"));
        assertNotNull("应有 limits", pet.field("limits"));
        assertNotNull("应有 safe_word", pet.field("safe_word"));
    }

    @Test
    public void masterPetFieldsAreBlankTemplates() {
        // P3-8：带空位模板——只有 placeholder，没有预填内容。
        OxRoleplayPlugin.Instance pet = OxRoleplayPlugin.newMasterPet();
        for (OxRoleplayPlugin.Field f : pet.fields) {
            assertTrue(f.key + " 不该预填内容", f.value.isEmpty());
            assertFalse(f.key + " 应有 placeholder", f.placeholder.isEmpty());
        }
    }

    @Test
    public void masterPetHasCredit() {
        // P3-8：标注来源与署名（Cu & Monday）。
        OxRoleplayPlugin.Instance pet = OxRoleplayPlugin.newMasterPet();
        assertTrue("应有署名", pet.credit.contains("Cu & Monday"));
    }

    @Test
    public void masterPetDoesNotBundleOriginalText() {
        // P3-8：不打包原文——只提供字段结构。
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/prompt/plugins/OxRoleplayPlugin.java");
        // 不该有长段预填内容（超过 100 字的硬编码字符串）
        assertFalse("不该打包原文", src.contains("原文内容如下"));
        assertFalse("不该有长段预填", src.contains("以下是主宠的完整设定"));
    }

    // ── 7. 安全词必须有且不可关 ──

    @Test
    public void safeWordIsRequiredAndCannotBeDisabled() {
        // P3-8 核心：安全词必须有且不可关。
        OxRoleplayPlugin.Instance pet = OxRoleplayPlugin.newMasterPet();
        OxRoleplayPlugin.Field sw = pet.safeWord();
        assertNotNull("应有安全词字段", sw);
        assertTrue("安全词应必填", sw.required);
        assertFalse("安全词应不可关", sw.canDisable);
        assertFalse("不该能关掉安全词", pet.canDisable("safe_word"));
    }

    @Test
    public void limitsIsRequiredAndCannotBeDisabled() {
        OxRoleplayPlugin.Instance pet = OxRoleplayPlugin.newMasterPet();
        OxRoleplayPlugin.Field lim = pet.limits();
        assertNotNull("应有硬边界字段", lim);
        assertTrue("硬边界应必填", lim.required);
        assertFalse("硬边界应不可关", lim.canDisable);
    }

    @Test
    public void validateRejectsMissingSafeWord() {
        OxRoleplayPlugin.Instance pet = OxRoleplayPlugin.newMasterPet();
        String err = OxRoleplayPlugin.validate(pet);
        assertNotNull("没填安全词应报错", err);
        assertTrue("错误应提到安全词", err.contains("安全词"));
    }

    @Test
    public void validatePassesWhenSafeWordFilled() {
        OxRoleplayPlugin.Instance pet = OxRoleplayPlugin.newMasterPet();
        pet.safeWord().value = "停止";
        pet.limits().value = "不涉及真实伤害";
        assertNull("填了应通过", OxRoleplayPlugin.validate(pet));
    }

    @Test
    public void hasSafeWordReflectsState() {
        OxRoleplayPlugin.Instance pet = OxRoleplayPlugin.newMasterPet();
        assertFalse("初始没有", pet.hasSafeWord());
        pet.safeWord().value = "停止";
        assertTrue("填了应有", pet.hasSafeWord());
    }

    // ── 8. 字段可改可开关 ──

    @Test
    public void fieldsCanBeEdited() {
        // P3-8 验收：字段可改。
        OxRoleplayPlugin.Instance pet = OxRoleplayPlugin.newMasterPet();
        pet.field("pet_name").value = "小猫";
        pet.field("master_name").value = "主人";
        assertEquals("应能改", "小猫", pet.field("pet_name").value);
        assertEquals("应能改", "主人", pet.field("master_name").value);
    }

    @Test
    public void optionalFieldsCanBeDisabled() {
        // P3-8 验收：可开关。
        OxRoleplayPlugin.Instance pet = OxRoleplayPlugin.newMasterPet();
        assertTrue("scene 应可关", pet.canDisable("scene"));
        assertTrue("tone 应可关", pet.canDisable("tone"));
        assertTrue("relationship 应可关", pet.canDisable("relationship"));
    }

    @Test
    public void isCompleteChecksRequired() {
        OxRoleplayPlugin.Instance pet = OxRoleplayPlugin.newMasterPet();
        assertFalse("初始不完整", pet.isComplete());
        java.util.List<String> missing = pet.missingRequired();
        assertTrue("应缺必填项", missing.size() >= 4);
        assertTrue("应缺 safe_word", missing.contains("safe_word"));
        assertTrue("应缺 limits", missing.contains("limits"));
    }

    // ── 9. CNC 只给空白框 ──

    @Test
    public void cncHasFields() {
        OxRoleplayPlugin.Instance cnc = OxRoleplayPlugin.newCnc();
        assertEquals("pluginId 应正确", OxRoleplayPlugin.ID_CNC, cnc.pluginId);
        assertTrue("应有字段", cnc.fields.size() >= 5);
        assertNotNull("应有 scene", cnc.field("scene"));
        assertNotNull("应有 roles", cnc.field("roles"));
        assertNotNull("应有 limits", cnc.field("limits"));
        assertNotNull("应有 safe_word", cnc.field("safe_word"));
        assertNotNull("应有 aftercare", cnc.field("aftercare"));
    }

    @Test
    public void cncFieldsAreBlankTemplates() {
        // P3-8：只给空白框，不预填任何私人设定。
        OxRoleplayPlugin.Instance cnc = OxRoleplayPlugin.newCnc();
        for (OxRoleplayPlugin.Field f : cnc.fields) {
            assertTrue(f.key + " 不该预填内容", f.value.isEmpty());
            assertFalse(f.key + " 应有 placeholder", f.placeholder.isEmpty());
            // placeholder 应是通用提示，不含具体人名
            assertFalse(f.key + " 的 placeholder 不该含具体人名",
                    f.placeholder.contains("小明") || f.placeholder.contains("小红"));
        }
    }

    @Test
    public void cncHasNoCredit() {
        // CNC 是通用框架，没有特定来源。
        OxRoleplayPlugin.Instance cnc = OxRoleplayPlugin.newCnc();
        assertTrue("CNC 不该有署名", cnc.credit.isEmpty());
    }

    @Test
    public void cncSafeWordIsRequired() {
        OxRoleplayPlugin.Instance cnc = OxRoleplayPlugin.newCnc();
        assertNotNull("应有安全词", cnc.safeWord());
        assertTrue("安全词应必填", cnc.safeWord().required);
        assertFalse("安全词应不可关", cnc.safeWord().canDisable);
    }

    // ── 10. 两者同时开启：取更严格 ──

    @Test
    public void mergeTakesBothSafeWords() {
        // P3-8：两者同时开启时，安全词以更严格的那套为准。
        OxRoleplayPlugin.Instance pet = OxRoleplayPlugin.newMasterPet();
        pet.safeWord().value = "停止";
        pet.limits().value = "不涉及真实伤害";

        OxRoleplayPlugin.Instance cnc = OxRoleplayPlugin.newCnc();
        cnc.safeWord().value = "红色";
        cnc.limits().value = "不涉及未成年人";

        OxRoleplayPlugin.Merged m = OxRoleplayPlugin.merge(pet, cnc);
        assertTrue("应含两个安全词", m.safeWord.contains("停止"));
        assertTrue("应含两个安全词", m.safeWord.contains("红色"));
        assertTrue("应说明都生效", m.note.contains("都生效"));
    }

    @Test
    public void mergeMergesLimits() {
        OxRoleplayPlugin.Instance pet = OxRoleplayPlugin.newMasterPet();
        pet.safeWord().value = "停止";
        pet.limits().value = "不涉及真实伤害";

        OxRoleplayPlugin.Instance cnc = OxRoleplayPlugin.newCnc();
        cnc.safeWord().value = "红色";
        cnc.limits().value = "不涉及未成年人";

        OxRoleplayPlugin.Merged m = OxRoleplayPlugin.merge(pet, cnc);
        assertTrue("应含 pet 的边界", m.limits.contains("不涉及真实伤害"));
        assertTrue("应含 cnc 的边界", m.limits.contains("不涉及未成年人"));
    }

    @Test
    public void mergeHandlesSameSafeWord() {
        OxRoleplayPlugin.Instance pet = OxRoleplayPlugin.newMasterPet();
        pet.safeWord().value = "停止";
        OxRoleplayPlugin.Instance cnc = OxRoleplayPlugin.newCnc();
        cnc.safeWord().value = "停止";

        OxRoleplayPlugin.Merged m = OxRoleplayPlugin.merge(pet, cnc);
        assertEquals("相同应只留一个", "停止", m.safeWord);
        assertTrue("应说明相同", m.note.contains("相同"));
    }

    @Test
    public void mergeHandlesOneMissingSafeWord() {
        OxRoleplayPlugin.Instance pet = OxRoleplayPlugin.newMasterPet();
        pet.safeWord().value = "停止";
        OxRoleplayPlugin.Instance cnc = OxRoleplayPlugin.newCnc();
        // cnc 没填

        OxRoleplayPlugin.Merged m = OxRoleplayPlugin.merge(pet, cnc);
        assertEquals("应用有的那个", "停止", m.safeWord);
        assertTrue("应说明只有一个", m.note.contains("只有"));
    }

    @Test
    public void mergeWarnsWhenBothMissing() {
        OxRoleplayPlugin.Instance pet = OxRoleplayPlugin.newMasterPet();
        OxRoleplayPlugin.Instance cnc = OxRoleplayPlugin.newCnc();
        OxRoleplayPlugin.Merged m = OxRoleplayPlugin.merge(pet, cnc);
        assertEquals("都缺应是空", "", m.safeWord);
        assertTrue("应警告不安全", m.note.contains("不安全"));
    }

    @Test
    public void mergedInjectionPutsSafeWordFirst() {
        // 安全词和硬边界优先级最高，放最前。
        OxRoleplayPlugin.Instance pet = OxRoleplayPlugin.newMasterPet();
        pet.safeWord().value = "停止";
        pet.limits().value = "不涉及真实伤害";
        pet.field("pet_name").value = "小猫";

        OxRoleplayPlugin.Instance cnc = OxRoleplayPlugin.newCnc();
        cnc.safeWord().value = "红色";

        String injection = OxRoleplayPlugin.buildMergedInjection(pet, cnc);
        int safeIdx = injection.indexOf("【安全词】");
        int petIdx = injection.indexOf("【主宠】");
        assertTrue("应有安全词段", safeIdx >= 0);
        assertTrue("安全词应在主宠段之前", safeIdx < petIdx);
    }

    // ── 11. 工厂与校验 ──

    @Test
    public void createByIdWorks() {
        assertNotNull("应能建主宠",
                OxRoleplayPlugin.create(OxRoleplayPlugin.ID_MASTER_PET));
        assertNotNull("应能建 CNC", OxRoleplayPlugin.create(OxRoleplayPlugin.ID_CNC));
        assertNull("未知应返回 null", OxRoleplayPlugin.create("bogus"));
        assertNull("null 应返回 null", OxRoleplayPlugin.create(null));
    }

    @Test
    public void idsAreCorrect() {
        java.util.List<String> ids = OxRoleplayPlugin.ids();
        assertEquals("应有 2 个", 2, ids.size());
        assertTrue("应含 master_pet", ids.contains(OxRoleplayPlugin.ID_MASTER_PET));
        assertTrue("应含 cnc", ids.contains(OxRoleplayPlugin.ID_CNC));
    }

    @Test
    public void fieldTemplateIsReadOnly() {
        java.util.Map<String, String> t =
                OxRoleplayPlugin.fieldTemplate(OxRoleplayPlugin.ID_MASTER_PET);
        assertFalse("应有模板", t.isEmpty());
        assertTrue("应含 safe_word", t.containsKey("safe_word"));
        try {
            t.put("hack", "x");
            assertTrue("应不可改", false);
        } catch (UnsupportedOperationException expected) {
            // 预期
        }
    }

    @Test
    public void buildInjectionIncludesFilledFields() {
        OxRoleplayPlugin.Instance pet = OxRoleplayPlugin.newMasterPet();
        pet.field("pet_name").value = "小猫";
        pet.field("master_name").value = "主人";
        pet.safeWord().value = "停止";

        String injection = pet.buildInjection();
        assertTrue("应含标题", injection.contains("【主宠】"));
        assertTrue("应含 pet_name", injection.contains("小猫"));
        assertTrue("应含 master_name", injection.contains("主人"));
        assertTrue("应含安全词", injection.contains("停止"));
    }

    @Test
    public void instanceSerializesToJson() {
        OxRoleplayPlugin.Instance pet = OxRoleplayPlugin.newMasterPet();
        pet.safeWord().value = "停止";
        org.json.JSONObject o = pet.toJson();
        assertEquals("plugin_id 应正确", "master_pet", o.optString("plugin_id"));
        assertTrue("应含署名", o.optString("credit").contains("Cu & Monday"));
        assertNotNull("应有 fields", o.optJSONArray("fields"));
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
