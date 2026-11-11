package org.telegram.ox;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import org.json.JSONObject;
import org.junit.Test;

/**
 * M-06：高强度关系戏模块。
 *
 * <p>验收：四种状态（关/1/2/3）行为正确；格式错误有明确报错。
 */
public class OxIntenseModeTest {

    private JSONObject persona(boolean enabled, Object level) throws Exception {
        JSONObject p = new JSONObject();
        JSONObject o = new JSONObject();
        o.put("enabled", enabled);
        if (level != null) o.put("level", level);
        p.put(OxIntenseMode.KEY, o);
        return p;
    }

    // ── 四种状态 ──

    @Test
    public void defaultIsOff() {
        // M-06：普通开关，默认关。
        assertEquals("null persona 应 OFF", OxIntenseMode.State.OFF,
                OxIntenseMode.parse(null).state);
        assertEquals("空 persona 应 OFF", OxIntenseMode.State.OFF,
                OxIntenseMode.parse(new JSONObject()).state);
        assertEquals("关闭时 render 应为空", "", OxIntenseMode.render(null));
    }

    @Test
    public void enabledFalseIsOff() throws Exception {
        assertEquals("enabled=false 应 OFF", OxIntenseMode.State.OFF,
                OxIntenseMode.parse(persona(false, 2)).state);
        assertEquals("关闭时不渲染", "", OxIntenseMode.render(persona(false, 2)));
    }

    @Test
    public void level1Works() throws Exception {
        OxIntenseMode.Parsed p = OxIntenseMode.parse(persona(true, 1));
        assertEquals("应是 LEVEL_1", OxIntenseMode.State.LEVEL_1, p.state);
        assertEquals("level 应是 1", 1, p.level());
        assertTrue("应 enabled", p.enabled());
        assertFalse("不该有提示", p.hasNotice());
        assertTrue("应渲染轻微", OxIntenseMode.render(persona(true, 1)).contains("轻微"));
    }

    @Test
    public void level2Works() throws Exception {
        OxIntenseMode.Parsed p = OxIntenseMode.parse(persona(true, 2));
        assertEquals("应是 LEVEL_2", OxIntenseMode.State.LEVEL_2, p.state);
        assertEquals("level 应是 2", 2, p.level());
        assertTrue("应渲染中等", OxIntenseMode.render(persona(true, 2)).contains("中等"));
    }

    @Test
    public void level3Works() throws Exception {
        OxIntenseMode.Parsed p = OxIntenseMode.parse(persona(true, 3));
        assertEquals("应是 LEVEL_3", OxIntenseMode.State.LEVEL_3, p.state);
        assertEquals("level 应是 3", 3, p.level());
        assertTrue("应渲染强烈", OxIntenseMode.render(persona(true, 3)).contains("强烈"));
    }

    // ── 参数缺失 → 按 1 档 + 提示 ──

    @Test
    public void missingLevelFallsBackToOne() throws Exception {
        // M-06：参数缺失时按 1 档处理并提示。
        OxIntenseMode.Parsed p = OxIntenseMode.parse(persona(true, null));
        assertEquals("缺 level 应按 1 档", OxIntenseMode.State.LEVEL_1, p.state);
        assertTrue("应有提示", p.hasNotice());
        assertTrue("提示应说明按 1 档处理", p.notice.contains("1 档"));
    }

    // ── 参数格式错误 → 关闭 + 报错 ──

    @Test
    public void nonNumericLevelIsInvalid() throws Exception {
        // M-06：参数格式错误时模块关闭并报错。
        OxIntenseMode.Parsed p = OxIntenseMode.parse(persona(true, "abc"));
        assertEquals("非数字应 INVALID", OxIntenseMode.State.INVALID, p.state);
        assertFalse("应关闭", p.enabled());
        assertTrue("应有报错", p.hasNotice());
        assertTrue("报错应含「模块已关闭」", p.notice.contains("模块已关闭"));
        assertEquals("关闭时不渲染", "", OxIntenseMode.render(persona(true, "abc")));
    }

    @Test
    public void outOfRangeLevelIsInvalid() throws Exception {
        for (int bad : new int[]{0, 4, 99, -1}) {
            OxIntenseMode.Parsed p = OxIntenseMode.parse(persona(true, bad));
            assertEquals("level=" + bad + " 应 INVALID",
                    OxIntenseMode.State.INVALID, p.state);
            assertTrue("应有报错", p.hasNotice());
            assertEquals("关闭时不渲染", "", OxIntenseMode.render(persona(true, bad)));
        }
    }

    @Test
    public void decimalLevelIsInvalid() throws Exception {
        OxIntenseMode.Parsed p = OxIntenseMode.parse(persona(true, 1.5));
        assertEquals("小数应 INVALID", OxIntenseMode.State.INVALID, p.state);
        assertTrue("应有报错", p.hasNotice());
    }

    @Test
    public void numericStringIsAccepted() throws Exception {
        // "2" 是合法输入（UI 传字符串时）。
        OxIntenseMode.Parsed p = OxIntenseMode.parse(persona(true, "2"));
        assertEquals("字符串 \"2\" 应是 LEVEL_2", OxIntenseMode.State.LEVEL_2, p.state);
        assertFalse("不该有提示", p.hasNotice());
    }

    // ── 安全边界 ──

    @Test
    public void safetyBoundaryAlwaysPresent() throws Exception {
        // M-06：必须有安全边界。
        for (int lv = 1; lv <= 3; lv++) {
            String out = OxIntenseMode.render(persona(true, lv));
            assertTrue("第 " + lv + " 档应含安全边界", out.contains("安全边界"));
            assertTrue("应声明不生成有害内容", out.contains("不生成有害内容"));
            assertTrue("应声明不模拟真实人物", out.contains("不模拟真实人物"));
        }
    }

    @Test
    public void safetyNotRenderedWhenOff() throws Exception {
        // 关闭时连安全边界也不该出现——不污染提示词。
        assertEquals("关闭时为空", "", OxIntenseMode.render(persona(false, 2)));
    }

    // ── 写回 ──

    @Test
    public void writeRoundTrips() throws Exception {
        JSONObject p = OxIntenseMode.write(null, 3);
        OxIntenseMode.Parsed parsed = OxIntenseMode.parse(p);
        assertEquals("应往返 LEVEL_3", OxIntenseMode.State.LEVEL_3, parsed.state);
    }

    @Test
    public void writeZeroMeansOff() throws Exception {
        JSONObject p = OxIntenseMode.write(null, 0);
        assertEquals("level=0 应写关闭", OxIntenseMode.State.OFF,
                OxIntenseMode.parse(p).state);
    }

    @Test
    public void writeClampsOutOfRange() throws Exception {
        JSONObject p = OxIntenseMode.write(null, 99);
        assertEquals("99 应夹到 3", 3, OxIntenseMode.parse(p).level());
    }

    @Test
    public void writeDoesNotMutateInput() throws Exception {
        JSONObject orig = persona(true, 1);
        String before = orig.toString();
        OxIntenseMode.write(orig, 3);
        assertEquals("入参不该被改", before, orig.toString());
    }

    // ── 与 compose 集成 ──

    @Test
    public void composeAppendsIntense() throws Exception {
        String md = "# Agent";
        JSONObject p = persona(true, 2);
        String out = OxPersonaModule.compose(md, p);
        assertTrue("agentsMd 应在最前", out.startsWith("# Agent"));
        assertTrue("应含张力描述", out.contains("关系张力"));
        assertTrue("应含安全边界", out.contains("安全边界"));
    }

    @Test
    public void composeOffIsByteIdentical() {
        // 关闭时提示词逐字节一致（M-01 硬约束不能破）。
        String md = "# Agent\n\n正文。";
        assertEquals("关闭时应原样", md, OxPersonaModule.compose(md, null));
    }

    @Test
    public void composeInvalidIsByteIdentical() throws Exception {
        // 格式错误时模块关闭，提示词也该原样。
        String md = "# Agent";
        JSONObject bad = persona(true, "abc");
        assertEquals("格式错误时应原样", md, OxPersonaModule.compose(md, bad));
    }

    // ── UI 标签 ──

    @Test
    public void labelsAreReadable() {
        assertEquals("关闭", OxIntenseMode.labelOf(0));
        assertTrue("1 档标签", OxIntenseMode.labelOf(1).contains("轻微"));
        assertTrue("2 档标签", OxIntenseMode.labelOf(2).contains("中等"));
        assertTrue("3 档标签", OxIntenseMode.labelOf(3).contains("强烈"));
        assertEquals("应有 3 个可选档", 3, OxIntenseMode.allLabels().length);
    }

    @Test
    public void noDefaultPreselection() {
        // M-06：不预选任何一档。默认状态是 OFF，不是任何一档。
        assertEquals("默认应是 OFF 而不是某档", OxIntenseMode.State.OFF,
                OxIntenseMode.parse(null).state);
        assertEquals("默认 level 应是 0", 0, OxIntenseMode.parse(null).level());
    }
}
