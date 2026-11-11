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
 * B-04：高级设置（完整参数集）。
 *
 * <p>验收：
 * <ol>
 *   <li>每个参数有输入控件 + 说明</li>
 *   <li>思考等级支持「勾选可用集 → 快速选择只显示子集」</li>
 * </ol>
 */
public class OxParamSpecTest {

    // ── 1. 十个参数全覆盖 ──

    @Test
    public void coversAllTenParameters() {
        // B-04 明确要求至少覆盖这 10 个。
        String[] required = {
                "temperature", "top_p", "top_k", "max_tokens", "context_window",
                "reasoning_effort", "reasoning_budget",
                "frequency_penalty", "presence_penalty", "stop"
        };
        for (String key : required) {
            assertNotNull("应有参数 " + key, OxParamSpec.get(key));
        }
        assertEquals("应正好 10 个", 10, OxParamSpec.ALL.size());
    }

    @Test
    public void everyParameterHasLabelAndHint() {
        // B-04 验收：每个参数有输入控件 + 说明。
        for (OxParamSpec.Spec s : OxParamSpec.ALL.values()) {
            assertNotNull(s.key + " 应有 label", s.label);
            assertFalse(s.key + " 的 label 不该为空", s.label.trim().isEmpty());
            assertNotNull(s.key + " 应有 hint", s.hint);
            assertFalse(s.key + " 的 hint 不该为空", s.hint.trim().isEmpty());
            assertTrue(s.key + " 的 hint 应有实质内容（≥8 字）", s.hint.length() >= 8);
        }
    }

    @Test
    public void everyParameterHasAControlType() {
        // B-04：UI 按 type 渲染控件。
        for (OxParamSpec.Spec s : OxParamSpec.ALL.values()) {
            assertNotNull(s.key + " 应有 type", s.type);
            assertTrue(s.key + " 的 type 应是四种之一",
                    OxParamSpec.TYPE_TOGGLE.equals(s.type)
                            || OxParamSpec.TYPE_EFFORT.equals(s.type)
                            || OxParamSpec.TYPE_BUDGET.equals(s.type)
                            || OxParamSpec.TYPE_SLIDER.equals(s.type));
        }
    }

    @Test
    public void controlTypesAreAssignedCorrectly() {
        // 按 B-04 的映射规则。
        assertEquals("temperature 应是滑块", OxParamSpec.TYPE_SLIDER,
                OxParamSpec.get("temperature").type);
        assertEquals("top_p 应是滑块", OxParamSpec.TYPE_SLIDER,
                OxParamSpec.get("top_p").type);
        assertEquals("top_k 应是滑块", OxParamSpec.TYPE_SLIDER,
                OxParamSpec.get("top_k").type);
        assertEquals("max_tokens 应是滑块", OxParamSpec.TYPE_SLIDER,
                OxParamSpec.get("max_tokens").type);
        assertEquals("context_window 应是滑块", OxParamSpec.TYPE_SLIDER,
                OxParamSpec.get("context_window").type);
        assertEquals("reasoning_effort 应是分段控件", OxParamSpec.TYPE_EFFORT,
                OxParamSpec.get("reasoning_effort").type);
        assertEquals("reasoning_budget 应是预算控件", OxParamSpec.TYPE_BUDGET,
                OxParamSpec.get("reasoning_budget").type);
        assertEquals("stop 应是开关", OxParamSpec.TYPE_TOGGLE,
                OxParamSpec.get("stop").type);
    }

    // ── 2. 数值范围与默认值 ──

    @Test
    public void numericRangesAreSane() {
        // temperature 0-2
        OxParamSpec.Spec temp = OxParamSpec.get("temperature");
        assertEquals("temperature 下界", 0.0, temp.min, 1e-9);
        assertEquals("temperature 上界", 2.0, temp.max, 1e-9);
        assertEquals("temperature 默认", 0.7, temp.defaultValue, 1e-9);

        // top_p 0-1
        OxParamSpec.Spec topP = OxParamSpec.get("top_p");
        assertEquals("top_p 下界", 0.0, topP.min, 1e-9);
        assertEquals("top_p 上界", 1.0, topP.max, 1e-9);
        assertEquals("top_p 默认", 1.0, topP.defaultValue, 1e-9);

        // frequency_penalty -2..2
        OxParamSpec.Spec freq = OxParamSpec.get("frequency_penalty");
        assertEquals("频率惩罚下界", -2.0, freq.min, 1e-9);
        assertEquals("频率惩罚上界", 2.0, freq.max, 1e-9);
        assertEquals("频率惩罚默认", 0.0, freq.defaultValue, 1e-9);

        // presence_penalty -2..2
        OxParamSpec.Spec pres = OxParamSpec.get("presence_penalty");
        assertEquals("存在惩罚下界", -2.0, pres.min, 1e-9);
        assertEquals("存在惩罚上界", 2.0, pres.max, 1e-9);
    }

    @Test
    public void clampWorks() {
        OxParamSpec.Spec temp = OxParamSpec.get("temperature");
        assertEquals("低于下界夹回", 0.0, temp.clamp(-5), 1e-9);
        assertEquals("高于上界夹回", 2.0, temp.clamp(99), 1e-9);
        assertEquals("范围内不变", 1.2, temp.clamp(1.2), 1e-9);
    }

    @Test
    public void isModifiedDetectsChanges() {
        OxParamSpec.Spec temp = OxParamSpec.get("temperature");
        assertFalse("默认值不算改过", temp.isModified(0.7));
        assertTrue("改了应检测到", temp.isModified(1.0));
        assertTrue("改小了也检测到", temp.isModified(0.3));
    }

    // ── 3. 思考等级：勾选可用集 ──

    @Test
    public void effortValuesAreComplete() {
        // B-04 要求 low / medium / high / xhigh，加了 max。
        assertEquals("应有 5 个等级", 5, OxParamSpec.EFFORT_VALUES.size());
        assertTrue("应有 low", OxParamSpec.EFFORT_VALUES.contains("low"));
        assertTrue("应有 medium", OxParamSpec.EFFORT_VALUES.contains("medium"));
        assertTrue("应有 high", OxParamSpec.EFFORT_VALUES.contains("high"));
        assertTrue("应有 xhigh", OxParamSpec.EFFORT_VALUES.contains("xhigh"));
        assertTrue("应有 max", OxParamSpec.EFFORT_VALUES.contains("max"));
    }

    @Test
    public void defaultEnabledEffortsIsThree() {
        // 默认勾选 low / medium / high。
        assertEquals("默认应勾 3 个", 3, OxParamSpec.DEFAULT_ENABLED_EFFORTS.size());
        assertTrue(OxParamSpec.DEFAULT_ENABLED_EFFORTS.contains("low"));
        assertTrue(OxParamSpec.DEFAULT_ENABLED_EFFORTS.contains("medium"));
        assertTrue(OxParamSpec.DEFAULT_ENABLED_EFFORTS.contains("high"));
        assertFalse("默认不勾 xhigh", OxParamSpec.DEFAULT_ENABLED_EFFORTS.contains("xhigh"));
    }

    @Test
    public void emptyStorageUsesDefaults() {
        assertEquals("null 用默认", 3, OxParamSpec.enabledEfforts(null).size());
        assertEquals("空串用默认", 3, OxParamSpec.enabledEfforts("").size());
        assertEquals("空白用默认", 3, OxParamSpec.enabledEfforts("   ").size());
    }

    @Test
    public void customSelectionIsRespected() {
        // B-04：用户勾了哪些就只显示哪些。
        List<String> got = OxParamSpec.enabledEfforts("low,high");
        assertEquals("应只 2 个", 2, got.size());
        assertEquals("第一个是 low", "low", got.get(0));
        assertEquals("第二个是 high", "high", got.get(1));
        assertFalse("不该有 medium", got.contains("medium"));
    }

    @Test
    public void selectionOrderIsFixed() {
        // 即使存储顺序反了，输出也按 EFFORT_VALUES 顺序。
        List<String> got = OxParamSpec.enabledEfforts("high,low");
        assertEquals("low 应在最前", "low", got.get(0));
        assertEquals("high 应在后", "high", got.get(1));
    }

    @Test
    public void invalidEffortsAreIgnored() {
        List<String> got = OxParamSpec.enabledEfforts("low,not-a-level,high");
        assertEquals("非法值应被忽略", 2, got.size());
        assertTrue(got.contains("low"));
        assertTrue(got.contains("high"));
    }

    @Test
    public void allInvalidFallsBackToDefault() {
        List<String> got = OxParamSpec.enabledEfforts("bogus,also-bogus");
        assertEquals("全非法回默认", 3, got.size());
    }

    @Test
    public void encodeEffortsRoundTrips() {
        List<String> sel = Arrays.asList("low", "xhigh");
        String encoded = OxParamSpec.encodeEfforts(sel);
        assertEquals("应按固定顺序编码", "low,xhigh", encoded);
        List<String> back = OxParamSpec.enabledEfforts(encoded);
        assertEquals("应往返", 2, back.size());
        assertEquals("low 在前", "low", back.get(0));
        assertEquals("xhigh 在后", "xhigh", back.get(1));
    }

    @Test
    public void quickPickShowsOnlySelectedSubset() {
        // B-04 验收：快速选择只显示勾选过的子集。
        List<String> quick = OxParamSpec.quickPickEfforts("low,max");
        assertEquals("只应 2 个", 2, quick.size());
        assertTrue("应有 low", quick.contains("low"));
        assertTrue("应有 max", quick.contains("max"));
        assertFalse("不该有 medium", quick.contains("medium"));
        assertFalse("不该有 high", quick.contains("high"));
    }

    // ── 4. 数字格式化（千分位）──

    @Test
    public void thousandsSeparatorWorks() {
        // Chatbox 做法：262144 → 262,144
        assertEquals("262144 应带千分位", "262,144", OxParamSpec.formatNumber(262144));
        assertEquals("1000 应带千分位", "1,000", OxParamSpec.formatNumber(1000));
        assertEquals("999 不带", "999", OxParamSpec.formatNumber(999));
        assertEquals("0 不带", "0", OxParamSpec.formatNumber(0));
        assertEquals("百万级", "1,000,000", OxParamSpec.formatNumber(1000000));
    }

    @Test
    public void decimalFormattingTrimsTrailingZeros() {
        assertEquals("0.7 保留一位", "0.7", OxParamSpec.formatDecimal(0.7));
        assertEquals("1.0 应是 1", "1", OxParamSpec.formatDecimal(1.0));
        assertEquals("0.75 保留两位", "0.75", OxParamSpec.formatDecimal(0.75));
        assertEquals("0.5 保留一位", "0.5", OxParamSpec.formatDecimal(0.5));
        assertEquals("0 应是 0", "0", OxParamSpec.formatDecimal(0));
    }

    @Test
    public void formatRespectsStep() {
        // step >= 1 的参数用整数千分位。
        OxParamSpec.Spec maxTokens = OxParamSpec.get("max_tokens");
        assertEquals("max_tokens 应千分位", "262,144",
                OxParamSpec.format(maxTokens, 262144));
        // step < 1 的参数用小数。
        OxParamSpec.Spec temp = OxParamSpec.get("temperature");
        assertEquals("temperature 应小数", "0.7", OxParamSpec.format(temp, 0.7));
    }

    // ── 5. UI 规格导出（Kelivo 的 ro 模式）──

    @Test
    public void uiSpecHasAllParameters() {
        JSONArray arr = OxParamSpec.toUiSpec(null);
        assertEquals("应导出 10 个", 10, arr.length());
    }

    @Test
    public void uiSpecCarriesTypeAndRange() throws Exception {
        JSONArray arr = OxParamSpec.toUiSpec(null);
        JSONObject temp = null;
        for (int i = 0; i < arr.length(); i++) {
            JSONObject o = arr.optJSONObject(i);
            if (o != null && "temperature".equals(o.optString("key"))) {
                temp = o;
                break;
            }
        }
        assertNotNull("应找到 temperature", temp);
        assertEquals("type 应是 slider", "slider", temp.optString("type"));
        assertEquals("应有 min", 0.0, temp.optDouble("min"), 1e-9);
        assertEquals("应有 max", 2.0, temp.optDouble("max"), 1e-9);
        assertEquals("应有 step", 0.01, temp.optDouble("step"), 1e-9);
        assertEquals("应有 default", 0.7, temp.optDouble("default"), 1e-9);
        assertNotNull("应有 label", temp.optString("label"));
        assertNotNull("应有 hint", temp.optString("hint"));
    }

    @Test
    public void uiSpecEffortOnlyHasEnabledSubset() throws Exception {
        // B-04：UI 规格里的 effort values 只含勾选过的。
        JSONArray arr = OxParamSpec.toUiSpec("low,high");
        JSONObject effort = null;
        for (int i = 0; i < arr.length(); i++) {
            JSONObject o = arr.optJSONObject(i);
            if (o != null && "reasoning_effort".equals(o.optString("key"))) {
                effort = o;
                break;
            }
        }
        assertNotNull("应找到 reasoning_effort", effort);
        JSONArray vals = effort.optJSONArray("values");
        assertNotNull("应有 values", vals);
        assertEquals("应只 2 个", 2, vals.length());
        assertEquals("第一个是 low", "low", vals.optString(0));
        assertEquals("第二个是 high", "high", vals.optString(1));
    }

    // ── 6. OxAgent 字段往返 ──

    @Test
    public void agentHasAllTenFields() throws Exception {
        OxAgent a = new OxAgent();
        a.id = "b04";
        a.name = "参数测试";
        a.temperature = 1.2;
        a.topP = 0.9;
        a.topK = 40;
        a.maxTokens = 4096;
        a.contextWindow = 128000;
        a.reasoningEffort = "high";
        a.reasoningBudget = 8192;
        a.frequencyPenalty = 0.5;
        a.presencePenalty = 0.3;
        a.stop = "END,STOP";

        JSONObject json = a.toJson();
        OxAgent back = OxAgent.fromJson(json);

        assertEquals("temperature 往返", 1.2, back.temperature, 1e-9);
        assertEquals("topP 往返", 0.9, back.topP, 1e-9);
        assertEquals("topK 往返", 40, back.topK);
        assertEquals("maxTokens 往返", 4096, back.maxTokens);
        assertEquals("contextWindow 往返", 128000, back.contextWindow);
        assertEquals("reasoningEffort 往返", "high", back.reasoningEffort);
        assertEquals("reasoningBudget 往返", 8192, back.reasoningBudget);
        assertEquals("frequencyPenalty 往返", 0.5, back.frequencyPenalty, 1e-9);
        assertEquals("presencePenalty 往返", 0.3, back.presencePenalty, 1e-9);
        assertEquals("stop 往返", "END,STOP", back.stop);
    }

    @Test
    public void agentEnabledEffortsRoundTrips() throws Exception {
        OxAgent a = new OxAgent();
        a.id = "effort";
        a.enabledEfforts = "low,xhigh";

        OxAgent back = OxAgent.fromJson(a.toJson());
        assertEquals("enabledEfforts 往返", "low,xhigh", back.enabledEfforts);

        List<String> quick = OxParamSpec.quickPickEfforts(back.enabledEfforts);
        assertEquals("快速选择应只 2 个", 2, quick.size());
    }

    @Test
    public void agentDefaultsMatchSpec() {
        OxAgent a = new OxAgent();
        assertEquals("temperature 默认应是 0.7", 0.7, a.temperature, 1e-9);
        assertEquals("topP 默认应是 1.0", 1.0, a.topP, 1e-9);
        assertEquals("topK 默认应是 0", 0, a.topK);
        assertEquals("maxTokens 默认应是 0", 0, a.maxTokens);
        assertEquals("contextWindow 默认应是 0", 0, a.contextWindow);
        assertEquals("reasoningBudget 默认应是 0", 0, a.reasoningBudget);
        assertEquals("reasoningEffort 默认应是 auto", "auto", a.reasoningEffort);
        assertEquals("enabledEfforts 默认应是空", "", a.enabledEfforts);
    }

    @Test
    public void unknownKeyReturnsNull() {
        assertNull("未知 key 返回 null", OxParamSpec.get("not_a_param"));
        assertNull("null 返回 null", OxParamSpec.get(null));
    }

    @Test
    public void keysAreInStableOrder() {
        List<String> keys = OxParamSpec.keys();
        assertEquals("应有 10 个", 10, keys.size());
        assertEquals("第一个是 temperature", "temperature", keys.get(0));
        assertEquals("最后一个是 stop", "stop", keys.get(9));
    }
}
