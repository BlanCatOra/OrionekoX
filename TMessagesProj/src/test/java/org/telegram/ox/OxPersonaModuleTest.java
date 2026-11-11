package org.telegram.ox;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertTrue;

import org.json.JSONArray;
import org.json.JSONObject;
import org.junit.Test;

import java.util.List;

/**
 * M-01：五类人格模块开关。
 *
 * <p>硬约束：
 * <ol>
 *   <li>五类全关时，提示词与现在逐字节一致</li>
 *   <li>同一个组合一定生成同一份提示词</li>
 * </ol>
 */
public class OxPersonaModuleTest {

    /** 造一个 persona JSON。 */
    private JSONObject persona(String moduleId, String... keys) throws Exception {
        JSONObject p = new JSONObject();
        JSONObject slots = new JSONObject();
        JSONObject cls = new JSONObject();
        JSONArray arr = new JSONArray();
        for (String k : keys) arr.put(k);
        cls.put("enabled", arr);
        slots.put(moduleId, cls);
        p.put("slots", slots);
        return p;
    }

    @Test
    public void fiveModulesDefined() {
        // M-01：五类模块。
        assertEquals("应有 5 类模块", 5, OxPersonaModule.MODULES.size());
        assertNotNull(OxPersonaModule.MODULES.get(OxPersonaModule.MBTI));
        assertNotNull(OxPersonaModule.MODULES.get(OxPersonaModule.ATTACHMENT));
        assertNotNull(OxPersonaModule.MODULES.get(OxPersonaModule.BIGFIVE));
        assertNotNull(OxPersonaModule.MODULES.get(OxPersonaModule.VALUES));
        assertNotNull(OxPersonaModule.MODULES.get(OxPersonaModule.STYLE));
    }

    @Test
    public void allOffReturnsEmpty() {
        // 硬约束 1：全关时 render 返回空串。
        assertEquals("null persona 应返回空串", "", OxPersonaModule.render(null));
        assertEquals("空 persona 应返回空串", "", OxPersonaModule.render(new JSONObject()));
        assertTrue("allOff 应为 true", OxPersonaModule.allOff(null));
        assertTrue("allOff 应为 true", OxPersonaModule.allOff(new JSONObject()));
    }

    @Test
    public void allOffComposeIsByteIdentical() {
        // 硬约束 1 的核心：compose 全关时原样返回 agentsMd。
        String md = "# Test Agent\n\nYou are a test agent.";
        assertEquals("全关时应逐字节一致", md, OxPersonaModule.compose(md, null));
        assertEquals("全关时应逐字节一致", md, OxPersonaModule.compose(md, new JSONObject()));
    }

    @Test
    public void allOffHandlesNullAndEmpty() {
        assertEquals("null agentsMd + null persona", "", OxPersonaModule.compose(null, null));
        assertEquals("空 agentsMd + null persona", "", OxPersonaModule.compose("", null));
        // agentsMd 前后空白会被 trim——这是原有行为
        assertEquals("应 trim", "abc", OxPersonaModule.compose("  abc  ", null));
    }

    @Test
    public void singleModuleRenders() throws Exception {
        JSONObject p = persona(OxPersonaModule.MBTI, "INTJ");
        String out = OxPersonaModule.render(p);
        assertTrue("应含 MBTI 标签", out.contains("INTJ 建筑师"));
        assertTrue("应含模板", out.contains("你的性格类型是"));
    }

    @Test
    public void multipleValuesJoined() throws Exception {
        JSONObject p = persona(OxPersonaModule.VALUES, "honesty", "kindness");
        String out = OxPersonaModule.render(p);
        assertTrue("应含诚实", out.contains("诚实"));
        assertTrue("应含善良", out.contains("善良"));
        assertTrue("应用「、」连接", out.contains("诚实、善良"));
    }

    @Test
    public void renderIsDeterministic() throws Exception {
        // 硬约束 2：同一组合多次生成结果相同。
        JSONObject p = persona(OxPersonaModule.MBTI, "INTJ");
        String a = OxPersonaModule.render(p);
        String b = OxPersonaModule.render(p);
        String c = OxPersonaModule.render(p);
        assertEquals("第一次和第二次应相同", a, b);
        assertEquals("第二次和第三次应相同", b, c);
    }

    @Test
    public void renderOrderIsFixed() throws Exception {
        // 硬约束 2：顺序固定（ORDER 数组）。
        JSONObject p = new JSONObject();
        JSONObject slots = new JSONObject();
        // 故意用乱序插入
        JSONObject style = new JSONObject();
        style.put("enabled", new JSONArray().put("terse"));
        slots.put(OxPersonaModule.STYLE, style);
        JSONObject mbti = new JSONObject();
        mbti.put("enabled", new JSONArray().put("INTJ"));
        slots.put(OxPersonaModule.MBTI, mbti);
        p.put("slots", slots);

        String out = OxPersonaModule.render(p);
        int mbtiAt = out.indexOf("MBTI");
        int styleAt = out.indexOf("说话风格");
        assertTrue("MBTI 应在说话风格之前（ORDER 决定）", mbtiAt < styleAt);
    }

    @Test
    public void enabledOrderFollowsSlotDefinition() throws Exception {
        // 即使 JSON 数组顺序反了，输出也按 slots 定义顺序。
        JSONObject p = persona(OxPersonaModule.VALUES, "kindness", "honesty");
        List<String> enabled = OxPersonaModule.enabledOf(p, OxPersonaModule.VALUES);
        assertEquals("应按 slots 顺序（honesty 在前）", "honesty", enabled.get(0));
        assertEquals("kindness 在后", "kindness", enabled.get(1));
    }

    @Test
    public void unknownKeysIgnored() throws Exception {
        JSONObject p = persona(OxPersonaModule.MBTI, "NOT_A_TYPE");
        List<String> enabled = OxPersonaModule.enabledOf(p, OxPersonaModule.MBTI);
        assertTrue("未知 key 应被忽略", enabled.isEmpty());
        assertEquals("未知 key 不渲染", "", OxPersonaModule.render(p));
    }

    @Test
    public void composeAppendsAfterAgentsMd() throws Exception {
        // M-02：agentsMd 最高优先级（放最前）。
        String md = "# Agent";
        JSONObject p = persona(OxPersonaModule.STYLE, "terse");
        String out = OxPersonaModule.compose(md, p);
        assertTrue("agentsMd 应在最前", out.startsWith("# Agent"));
        assertTrue("模块应在后", out.contains("简洁"));
        assertTrue("应用空行分隔", out.contains("\n\n"));
    }

    @Test
    public void composeWithEmptyAgentsMd() throws Exception {
        JSONObject p = persona(OxPersonaModule.STYLE, "terse");
        String out = OxPersonaModule.compose("", p);
        assertFalse("不该以空行开头", out.startsWith("\n"));
        assertTrue("应只有模块内容", out.contains("简洁"));
    }

    @Test
    public void agentRoundTripsPersona() throws Exception {
        // OxAgent 序列化要带上 persona。
        OxAgent a = new OxAgent();
        a.id = "test";
        a.name = "Test";
        a.agentsMd = "# Test";
        a.persona = persona(OxPersonaModule.MBTI, "INTJ");

        JSONObject json = a.toJson();
        assertTrue("toJson 应含 persona", json.has("persona"));

        OxAgent back = OxAgent.fromJson(json);
        assertNotNull("fromJson 应读回 persona", back.persona);
        assertEquals("INTJ", OxPersonaModule.enabledOf(
                back.persona, OxPersonaModule.MBTI).get(0));
    }

    @Test
    public void agentWithoutPersonaStaysNull() throws Exception {
        OxAgent a = new OxAgent();
        a.id = "test";
        a.name = "Test";
        a.agentsMd = "# Test";
        JSONObject json = a.toJson();
        assertFalse("没设 persona 时不该写进 JSON", json.has("persona"));
        OxAgent back = OxAgent.fromJson(json);
        assertEquals("读回应为 null", null, back.persona);
    }

    @Test
    public void allFiveCanBeEnabledTogether() throws Exception {
        // M-01：任意组合合法——五类全开也要能渲染。
        JSONObject p = new JSONObject();
        JSONObject slots = new JSONObject();
        String[][] pairs = {
                {OxPersonaModule.MBTI, "INTJ"},
                {OxPersonaModule.ATTACHMENT, "secure"},
                {OxPersonaModule.BIGFIVE, "openness"},
                {OxPersonaModule.VALUES, "honesty"},
                {OxPersonaModule.STYLE, "terse"},
        };
        for (String[] pair : pairs) {
            JSONObject cls = new JSONObject();
            cls.put("enabled", new JSONArray().put(pair[1]));
            slots.put(pair[0], cls);
        }
        p.put("slots", slots);

        assertFalse("五类全开时 allOff 应为 false", OxPersonaModule.allOff(p));
        String out = OxPersonaModule.render(p);
        assertTrue("应含 MBTI", out.contains("INTJ 建筑师"));
        assertTrue("应含依恋", out.contains("安全型"));
        assertTrue("应含大五", out.contains("开放性"));
        assertTrue("应含价值观", out.contains("诚实"));
        assertTrue("应含说话风格", out.contains("简洁"));
        // 5 行
        assertEquals("应有 5 行", 5, out.split("\n").length);
    }

    @Test
    public void titlesAreChinese() {
        assertEquals("MBTI", OxPersonaModule.titleOf(OxPersonaModule.MBTI));
        assertEquals("依恋类型", OxPersonaModule.titleOf(OxPersonaModule.ATTACHMENT));
        assertEquals("大五人格", OxPersonaModule.titleOf(OxPersonaModule.BIGFIVE));
        assertEquals("价值观", OxPersonaModule.titleOf(OxPersonaModule.VALUES));
        assertEquals("说话风格", OxPersonaModule.titleOf(OxPersonaModule.STYLE));
    }
}
