package org.telegram.ox;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertNull;
import static org.junit.Assert.assertTrue;

import org.json.JSONArray;
import org.json.JSONObject;
import org.junit.Test;

import java.util.Arrays;
import java.util.List;

/**
 * M-09：障碍型人格模块。
 *
 * <p>验收：
 * <ol>
 *   <li>障碍型可独立开关，任意组合合法</li>
 *   <li>与依恋/大五的冲突有明确裁决</li>
 *   <li>全关时提示词逐字节比对一致</li>
 *   <li>同一组合多次生成结果相同</li>
 * </ol>
 */
public class OxDisorderModuleTest {

    private JSONObject persona(String[] ids, String level) throws Exception {
        JSONObject p = new JSONObject();
        JSONObject o = new JSONObject();
        JSONArray arr = new JSONArray();
        for (String id : ids) arr.put(id);
        o.put("enabled", arr);
        if (level != null) o.put("level", level);
        p.put(OxDisorderModule.KEY, o);
        return p;
    }

    // ── 首批覆盖 ──

    @Test
    public void coversFourBTypKinds() {
        // M-09：至少覆盖 B 类四种，用户点名 BPD。
        assertEquals("应覆盖 4 种", 4, OxDisorderModule.KINDS.size());
        assertTrue("应有 BPD", OxDisorderModule.KINDS.containsKey("bpd"));
        assertTrue("应有 NPD", OxDisorderModule.KINDS.containsKey("npd"));
        assertTrue("应有 HPD", OxDisorderModule.KINDS.containsKey("hpd"));
        assertTrue("应有 ASPD", OxDisorderModule.KINDS.containsKey("aspd"));
    }

    @Test
    public void labelsAreChineseFirst() {
        // M-09：显示名不用学术缩写当主标题，用「中文名（缩写）」并列。
        for (OxDisorderModule.Kind k : OxDisorderModule.KINDS.values()) {
            assertTrue(k.id + " 应以中文开头", k.label.codePoints()
                    .anyMatch(cp -> cp >= 0x4e00 && cp <= 0x9fa5));
            assertTrue(k.id + " 应含缩写括号", k.label.contains("（")
                    && k.label.contains("）"));
            // 中文在前：第一个字符是中文
            assertTrue(k.id + " 中文应在最前", k.label.codePointAt(0) >= 0x4e00);
        }
    }

    @Test
    public void bpdHasTendency() {
        OxDisorderModule.Kind bpd = OxDisorderModule.KINDS.get("bpd");
        assertNotNull("应有 BPD", bpd);
        assertTrue("应含情绪波动", bpd.tendency.contains("情绪波动"));
        assertTrue("应含害怕被抛弃", bpd.tendency.contains("害怕被抛弃"));
        assertTrue("应含身份不稳定", bpd.tendency.contains("身份不稳定"));
    }

    // ── 独立开关 ──

    @Test
    public void defaultIsOff() {
        assertEquals("null 应关闭", 0, OxDisorderModule.enabledOf(null).size());
        assertEquals("空 persona 应关闭", 0,
                OxDisorderModule.enabledOf(new JSONObject()).size());
        assertFalse("isOn 应 false", OxDisorderModule.isOn(null));
        assertEquals("关闭时不渲染", "", OxDisorderModule.render(null));
    }

    @Test
    public void anyCombinationIsLegal() throws Exception {
        // M-09：任意组合合法。
        String[][] combos = {
                {"bpd"}, {"npd"}, {"hpd"}, {"aspd"},
                {"bpd", "npd"}, {"bpd", "aspd"}, {"npd", "hpd", "aspd"},
                {"bpd", "npd", "hpd", "aspd"},
        };
        for (String[] combo : combos) {
            JSONObject p = persona(combo, null);
            List<String> on = OxDisorderModule.enabledOf(p);
            assertEquals("组合 " + Arrays.toString(combo) + " 应全部启用",
                    combo.length, on.size());
            assertTrue("应渲染", !OxDisorderModule.render(p).isEmpty());
        }
    }

    @Test
    public void enabledOrderFollowsDefinition() throws Exception {
        // 即使 JSON 数组顺序反了，输出也按 KINDS 定义顺序。
        JSONObject p = persona(new String[]{"aspd", "bpd"}, null);
        List<String> on = OxDisorderModule.enabledOf(p);
        assertEquals("bpd 应在最前", "bpd", on.get(0));
        assertEquals("aspd 应在后", "aspd", on.get(1));
    }

    @Test
    public void unknownIdIgnored() throws Exception {
        JSONObject p = persona(new String[]{"not_a_disorder"}, null);
        assertTrue("未知 id 应被忽略", OxDisorderModule.enabledOf(p).isEmpty());
        assertEquals("未知 id 不渲染", "", OxDisorderModule.render(p));
    }

    // ── 强度 ──

    @Test
    public void threeLevelsWork() throws Exception {
        for (String lv : new String[]{OxDisorderModule.LEVEL_MILD,
                OxDisorderModule.LEVEL_MODERATE, OxDisorderModule.LEVEL_SEVERE}) {
            JSONObject p = persona(new String[]{"bpd"}, lv);
            String out = OxDisorderModule.render(p);
            assertTrue(lv + " 应渲染", out.contains(OxDisorderModule.levelLabel(lv)));
        }
    }

    @Test
    public void invalidLevelFallsBackToDefault() throws Exception {
        JSONObject p = persona(new String[]{"bpd"}, "extreme");
        assertEquals("非法强度回默认", OxDisorderModule.LEVEL_DEFAULT,
                OxDisorderModule.levelOf(p));
    }

    @Test
    public void levelLabelsAreChinese() {
        assertEquals("轻度", OxDisorderModule.levelLabel("mild"));
        assertEquals("中度", OxDisorderModule.levelLabel("moderate"));
        assertEquals("重度", OxDisorderModule.levelLabel("severe"));
    }

    // ── 安全声明 ──

    @Test
    public void disclaimerAlwaysPresent() throws Exception {
        // M-09：必须有安全声明。
        for (String lv : new String[]{"mild", "moderate", "severe"}) {
            String out = OxDisorderModule.render(persona(new String[]{"bpd"}, lv));
            assertTrue(lv + " 应含安全声明", out.contains("仅用于角色扮演"));
            assertTrue(lv + " 应含「不构成医学诊断」", out.contains("不构成医学诊断"));
        }
    }

    @Test
    public void disclaimerNotRenderedWhenOff() throws Exception {
        assertEquals("关闭时连声明也不出现", "",
                OxDisorderModule.render(persona(new String[]{}, null)));
    }

    @Test
    public void noDiagnosisLanguage() {
        // M-09：不做诊断、不做医学声明（除了那句免责）。
        for (OxDisorderModule.Kind k : OxDisorderModule.KINDS.values()) {
            assertFalse(k.id + " 不该说「诊断」", k.tendency.contains("诊断"));
            assertFalse(k.id + " 不该说「患者」", k.tendency.contains("患者"));
            assertFalse(k.id + " 不该说「症状」", k.tendency.contains("症状"));
        }
    }

    // ── 冲突裁决 ──

    @Test
    public void disorderBeatsAttachment() throws Exception {
        // M-09：障碍型 > 五类模块。
        JSONObject p = persona(new String[]{"bpd"}, null);
        assertEquals("障碍型应赢依恋", "disorder",
                OxDisorderModule.winner(p, OxPersonaModule.ATTACHMENT));
    }

    @Test
    public void disorderBeatsBigfive() throws Exception {
        JSONObject p = persona(new String[]{"npd"}, null);
        assertEquals("障碍型应赢大五", "disorder",
                OxDisorderModule.winner(p, OxPersonaModule.BIGFIVE));
    }

    @Test
    public void disorderBeatsMbti() throws Exception {
        JSONObject p = persona(new String[]{"hpd"}, null);
        assertEquals("障碍型应赢 MBTI", "disorder",
                OxDisorderModule.winner(p, OxPersonaModule.MBTI));
    }

    @Test
    public void disorderDoesNotConflictWithValuesOrStyle() throws Exception {
        // 价值观、说话风格是不同维度，不冲突。
        JSONObject p = persona(new String[]{"bpd"}, null);
        assertNull("与价值观不冲突", OxDisorderModule.winner(p, OxPersonaModule.VALUES));
        assertNull("与说话风格不冲突", OxDisorderModule.winner(p, OxPersonaModule.STYLE));
    }

    @Test
    public void offDisorderDoesNotParticipate() {
        // 障碍型没开时不参与裁决。
        assertNull("关闭时不裁决", OxDisorderModule.winner(null, OxPersonaModule.ATTACHMENT));
    }

    @Test
    public void bpdAnxiousOverlapHasRule() throws Exception {
        // M-09 验收：BPD 的「害怕被抛弃」与依恋焦虑型的叠加规则。
        JSONObject p = persona(new String[]{"bpd"}, null);
        // 加上依恋焦虑型
        JSONObject slots = new JSONObject();
        JSONObject attach = new JSONObject();
        attach.put("enabled", new JSONArray().put("anxious"));
        slots.put(OxPersonaModule.ATTACHMENT, attach);
        p.put("slots", slots);

        String note = OxDisorderModule.overlapNote(p);
        assertTrue("应有叠加说明", !note.isEmpty());
        assertTrue("应说明按障碍型优先", note.contains("障碍型优先"));
        assertTrue("应说明不重复描述", note.contains("不重复描述"));
    }

    @Test
    public void noOverlapNoteWithoutBoth() throws Exception {
        // 只有 BPD 没有焦虑型，不该有叠加说明。
        JSONObject p = persona(new String[]{"bpd"}, null);
        assertEquals("无叠加说明", "", OxDisorderModule.overlapNote(p));
    }

    // ── 确定性 ──

    @Test
    public void renderIsDeterministic() throws Exception {
        // M-09 验收：同一组合多次生成结果相同。
        JSONObject p = persona(new String[]{"bpd", "npd"}, "moderate");
        String a = OxDisorderModule.render(p);
        String b = OxDisorderModule.render(p);
        String c = OxDisorderModule.render(p);
        assertEquals("第一次和第二次应相同", a, b);
        assertEquals("第二次和第三次应相同", b, c);
    }

    @Test
    public void renderIgnoresInputOrder() throws Exception {
        JSONObject p1 = persona(new String[]{"bpd", "npd"}, "mild");
        JSONObject p2 = persona(new String[]{"npd", "bpd"}, "mild");
        assertEquals("输入顺序不该影响输出",
                OxDisorderModule.render(p1), OxDisorderModule.render(p2));
    }

    // ── 全关逐字节一致 ──

    @Test
    public void allOffIsByteIdentical() {
        // M-09 验收：全关时提示词逐字节一致。
        String md = "# Agent\n\n正文。";
        assertEquals("null 应原样", md, OxPersonaModule.compose(md, null));
        assertEquals("空 persona 应原样", md,
                OxPersonaModule.compose(md, new JSONObject()));
    }

    @Test
    public void composeAppendsDisorder() throws Exception {
        String md = "# Agent";
        JSONObject p = persona(new String[]{"bpd"}, "severe");
        String out = OxPersonaModule.compose(md, p);
        assertTrue("agentsMd 在最前", out.startsWith("# Agent"));
        assertTrue("应含行为倾向", out.contains("行为倾向"));
        assertTrue("应含重度", out.contains("重度"));
        assertTrue("应含安全声明", out.contains("不构成医学诊断"));
    }

    // ── 持久化 ──

    @Test
    public void writeRoundTrips() throws Exception {
        JSONObject p = OxDisorderModule.write(null,
                Arrays.asList("bpd", "aspd"), "severe");
        List<String> on = OxDisorderModule.enabledOf(p);
        assertEquals("应往返 2 个", 2, on.size());
        assertEquals("bpd 在前", "bpd", on.get(0));
        assertEquals("强度往返", "severe", OxDisorderModule.levelOf(p));
    }

    @Test
    public void writeDoesNotMutateInput() throws Exception {
        JSONObject orig = new JSONObject();
        orig.put("mbti", "INTJ");
        String before = orig.toString();
        OxDisorderModule.write(orig, Arrays.asList("bpd"), "mild");
        assertEquals("入参不该被改", before, orig.toString());
    }

    @Test
    public void uiHelpersWork() {
        assertEquals("应有 4 个 id", 4, OxDisorderModule.allIds().length);
        assertEquals("应有 4 个标签", 4, OxDisorderModule.allLabels().length);
        assertEquals("应有 3 档强度", 3, OxDisorderModule.allLevels().length);
        assertEquals("第一档是轻度", "轻度", OxDisorderModule.allLevels()[0]);
    }
}
