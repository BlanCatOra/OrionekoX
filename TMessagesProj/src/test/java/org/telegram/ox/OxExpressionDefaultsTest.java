package org.telegram.ox;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import org.json.JSONObject;
import org.junit.Test;

/**
 * M-07：表达方式默认值。
 *
 * <p>验收：默认值生效；用户改了就按用户的。
 */
public class OxExpressionDefaultsTest {

    private JSONObject persona(JSONObject expression) throws Exception {
        JSONObject p = new JSONObject();
        p.put("expression", expression);
        return p;
    }

    // ── 默认值 ──

    @Test
    public void defaultsMatchSpec() {
        // M-07 默认值。
        assertEquals("每 100 字 5 个感叹号", 5, OxExpressionDefaults.EXCLAMATION_PER_100);
        assertEquals("感叹号总数上限 8", 8, OxExpressionDefaults.EXCLAMATION_CAP);
        assertEquals("同一称呼最多 2 次", 2, OxExpressionDefaults.SAME_ADDRESS_MAX);
        assertEquals("同一语气词最多 3 连", 3, OxExpressionDefaults.SAME_PARTICLE_MAX);
        assertEquals("句子长度默认 short", "short", OxExpressionDefaults.LEN_DEFAULT);
        assertEquals("表情默认 sparse", "sparse", OxExpressionDefaults.EMOJI_DEFAULT);
    }

    @Test
    public void readMissingUsesDefaults() {
        OxExpressionDefaults.Settings s = OxExpressionDefaults.read(null);
        assertEquals("null 用默认", 5, s.exclamationPer100);
        assertEquals("null 用默认", 8, s.exclamationCap);
        assertEquals("null 用默认", 2, s.sameAddressMax);
        assertEquals("null 用默认", 3, s.sameParticleMax);
        assertEquals("null 用默认", "short", s.sentenceLength);
        assertEquals("null 用默认", "sparse", s.emojiUsage);
    }

    // ── 用户可覆盖 ──

    @Test
    public void userOverrideTakesEffect() throws Exception {
        // M-07 验收：用户改了就按用户的。
        JSONObject o = new JSONObject();
        o.put("exclamationPer100", 2);
        o.put("exclamationCap", 3);
        o.put("sameAddressMax", 1);
        o.put("sameParticleMax", 2);
        o.put("sentenceLength", "long");
        o.put("emojiUsage", "none");

        OxExpressionDefaults.Settings s = OxExpressionDefaults.read(persona(o));
        assertEquals("用户设 2", 2, s.exclamationPer100);
        assertEquals("用户设 3", 3, s.exclamationCap);
        assertEquals("用户设 1", 1, s.sameAddressMax);
        assertEquals("用户设 2", 2, s.sameParticleMax);
        assertEquals("用户设 long", "long", s.sentenceLength);
        assertEquals("用户设 none", "none", s.emojiUsage);
    }

    @Test
    public void partialOverrideKeepsOtherDefaults() throws Exception {
        // 只改一项，其余保持默认。
        JSONObject o = new JSONObject();
        o.put("exclamationCap", 3);
        OxExpressionDefaults.Settings s = OxExpressionDefaults.read(persona(o));
        assertEquals("改的生效", 3, s.exclamationCap);
        assertEquals("没改的保持默认", 5, s.exclamationPer100);
        assertEquals("没改的保持默认", 2, s.sameAddressMax);
    }

    // ── 夹值 ──

    @Test
    public void outOfRangeClamped() throws Exception {
        JSONObject o = new JSONObject();
        o.put("exclamationPer100", 999);
        o.put("exclamationCap", -5);
        o.put("sameAddressMax", 0);
        o.put("sameParticleMax", 99);
        OxExpressionDefaults.Settings s = OxExpressionDefaults.read(persona(o));
        assertEquals("上限夹到 50", 50, s.exclamationPer100);
        assertEquals("下限夹到 0", 0, s.exclamationCap);
        assertEquals("下限夹到 1", 1, s.sameAddressMax);
        assertEquals("上限夹到 20", 20, s.sameParticleMax);
    }

    @Test
    public void invalidEnumFallsBackToDefault() throws Exception {
        JSONObject o = new JSONObject();
        o.put("sentenceLength", "extra-long");
        o.put("emojiUsage", "always");
        OxExpressionDefaults.Settings s = OxExpressionDefaults.read(persona(o));
        assertEquals("非法长度回默认", "short", s.sentenceLength);
        assertEquals("非法表情回默认", "sparse", s.emojiUsage);
    }

    @Test
    public void clampHelpersWork() {
        assertEquals("short 合法", "short", OxExpressionDefaults.clampLength("short"));
        assertEquals("medium 合法", "medium", OxExpressionDefaults.clampLength("medium"));
        assertEquals("long 合法", "long", OxExpressionDefaults.clampLength("long"));
        assertEquals("非法回默认", "short", OxExpressionDefaults.clampLength("xxx"));
        assertEquals("null 回默认", "short", OxExpressionDefaults.clampLength(null));

        assertEquals("none 合法", "none", OxExpressionDefaults.clampEmoji("none"));
        assertEquals("frequent 合法", "frequent", OxExpressionDefaults.clampEmoji("frequent"));
        assertEquals("非法回默认", "sparse", OxExpressionDefaults.clampEmoji("xxx"));
    }

    // ── 渲染 ──

    @Test
    public void renderOnlyWhenExplicitlySet() {
        // 没设 expression 时不渲染——提示词逐字节一致。
        assertEquals("null 不渲染", "", OxExpressionDefaults.render(null));
        assertEquals("空 persona 不渲染", "", OxExpressionDefaults.render(new JSONObject()));
    }

    @Test
    public void renderIncludesAllConstraints() throws Exception {
        JSONObject o = new JSONObject();
        String out = OxExpressionDefaults.render(persona(o));
        assertTrue("应含感叹号密度", out.contains("每 100 字最多 5 个感叹号"));
        assertTrue("应含总数上限", out.contains("总数 ≤ 8"));
        assertTrue("应含称呼限制", out.contains("同一称呼 ≤ 2 次"));
        assertTrue("应含语气词限制", out.contains("同一语气词 ≤ 3 连"));
        assertTrue("应含句子长度", out.contains("短句"));
        assertTrue("应含表情", out.contains("偶尔用"));
    }

    @Test
    public void renderReflectsUserOverride() throws Exception {
        JSONObject o = new JSONObject();
        o.put("exclamationCap", 3);
        o.put("sentenceLength", "long");
        String out = OxExpressionDefaults.render(persona(o));
        assertTrue("应反映用户设的 3", out.contains("总数 ≤ 3"));
        assertTrue("应反映用户设的 long", out.contains("偏长"));
        assertFalse("不该再说 8", out.contains("总数 ≤ 8"));
    }

    @Test
    public void describeIsReadable() {
        OxExpressionDefaults.Settings s = new OxExpressionDefaults.Settings();
        String d = s.describe();
        assertTrue("应可读", d.contains("每 100 字最多 5 个感叹号"));
        assertTrue("应可读", d.contains("短句"));
        assertTrue("应可读", d.contains("偶尔用"));
    }

    @Test
    public void labelsAreChinese() {
        assertEquals("短句", OxExpressionDefaults.lengthLabel("short"));
        assertEquals("中等长度", OxExpressionDefaults.lengthLabel("medium"));
        assertEquals("偏长", OxExpressionDefaults.lengthLabel("long"));
        assertEquals("不用", OxExpressionDefaults.emojiLabel("none"));
        assertEquals("偶尔用", OxExpressionDefaults.emojiLabel("sparse"));
        assertEquals("常用", OxExpressionDefaults.emojiLabel("frequent"));
    }

    // ── 持久化 ──

    @Test
    public void writeRoundTrips() throws Exception {
        OxExpressionDefaults.Settings s = new OxExpressionDefaults.Settings();
        s.exclamationCap = 3;
        s.sentenceLength = "long";
        s.emojiUsage = "none";

        JSONObject p = OxExpressionDefaults.write(null, s);
        OxExpressionDefaults.Settings back = OxExpressionDefaults.read(p);
        assertEquals("往返", 3, back.exclamationCap);
        assertEquals("往返", "long", back.sentenceLength);
        assertEquals("往返", "none", back.emojiUsage);
    }

    @Test
    public void writeDoesNotMutateInput() throws Exception {
        JSONObject orig = new JSONObject();
        orig.put("mbti", "INTJ");
        String before = orig.toString();
        OxExpressionDefaults.write(orig, new OxExpressionDefaults.Settings());
        assertEquals("入参不该被改", before, orig.toString());
    }

    // ── 与 compose 集成 ──

    @Test
    public void composeAppendsExpression() throws Exception {
        String md = "# Agent";
        JSONObject o = new JSONObject();
        String out = OxPersonaModule.compose(md, persona(o));
        assertTrue("agentsMd 在最前", out.startsWith("# Agent"));
        assertTrue("应含表达方式", out.contains("表达方式："));
    }

    @Test
    public void composeWithoutExpressionIsByteIdentical() {
        // 没设 expression 时提示词原样。
        String md = "# Agent\n\n正文。";
        assertEquals("应原样", md, OxPersonaModule.compose(md, null));
        assertEquals("空 persona 也应原样", md,
                OxPersonaModule.compose(md, new JSONObject()));
    }

    @Test
    public void softConstraintNotHardFilter() throws Exception {
        // M-07：软约束写进 prompt，不做硬过滤。
        // 渲染出的是文字说明，不是正则或过滤规则。
        JSONObject o = new JSONObject();
        String out = OxExpressionDefaults.render(persona(o));
        assertTrue("应是文字说明", out.startsWith("表达方式："));
        assertFalse("不该含正则", out.contains("\\\\u"));
        assertFalse("不该含替换", out.contains("replace"));
    }
}
