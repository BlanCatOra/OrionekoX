package org.telegram.ox;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import org.json.JSONArray;
import org.json.JSONObject;
import org.junit.Test;

import java.util.List;
import java.util.Map;

/**
 * M-04：依恋类型命名。
 *
 * <p>验收：六种依恋类型都可选；显示名为自然语言。
 */
public class OxAttachmentNamingTest {

    private Map<String, String> slots() {
        OxPersonaModule.Module m = OxPersonaModule.MODULES.get(OxPersonaModule.ATTACHMENT);
        return m.slots;
    }

    private JSONObject persona(String key) throws Exception {
        JSONObject p = new JSONObject();
        JSONObject slots = new JSONObject();
        JSONObject cls = new JSONObject();
        cls.put("enabled", new JSONArray().put(key));
        slots.put(OxPersonaModule.ATTACHMENT, cls);
        p.put("slots", slots);
        return p;
    }

    @Test
    public void sixTypesAvailable() {
        // M-04 验收：六种依恋类型都可选。
        assertEquals("应有 6 种依恋类型", 6, slots().size());
        assertTrue("应有 secure", slots().containsKey("secure"));
        assertTrue("应有 anxious", slots().containsKey("anxious"));
        assertTrue("应有 avoidant", slots().containsKey("avoidant"));
        assertTrue("应有 fearful", slots().containsKey("fearful"));
        assertTrue("应有 disorganized", slots().containsKey("disorganized"));
        assertTrue("应有 earned", slots().containsKey("earned"));
    }

    @Test
    public void disorganizedIsSelectable() {
        // M-04：「混乱型」默认开放，和其他类型一样由用户选。
        assertTrue("混乱型应在可选列表里", slots().containsKey("disorganized"));
    }

    @Test
    public void namesAreBilingual() {
        // M-04：中英双语，中文在前。
        for (Map.Entry<String, String> e : slots().entrySet()) {
            String label = e.getValue();
            assertTrue(e.getKey() + " 应含中文", label.codePoints()
                    .anyMatch(cp -> cp >= 0x4e00 && cp <= 0x9fa5));
            assertTrue(e.getKey() + " 应含英文括号", label.contains("（")
                    && label.contains("）"));
        }
    }

    @Test
    public void noAcademicAbbreviations() {
        // M-04：不要用学术缩写（DA / FA）。
        for (Map.Entry<String, String> e : slots().entrySet()) {
            String label = e.getValue();
            assertFalse(e.getKey() + " 不该用 DA 缩写", label.contains("（DA）"));
            assertFalse(e.getKey() + " 不该用 FA 缩写", label.contains("（FA）"));
        }
    }

    @Test
    public void everyTypeHasBehaviorDescription() {
        // M-04：每个类型配一句行为描述。
        for (Map.Entry<String, String> e : slots().entrySet()) {
            String label = e.getValue();
            assertTrue(e.getKey() + " 应有行为描述（以 · 分隔）", label.contains("·"));
            String desc = label.substring(label.indexOf('·') + 1).trim();
            assertTrue(e.getKey() + " 描述不该为空", !desc.isEmpty());
            assertTrue(e.getKey() + " 描述应有实质内容（≥8 字）", desc.length() >= 8);
        }
    }

    @Test
    public void secureDescriptionMatchesSpec() {
        // M-04 给的例子：安全型 = 能自在地表达需求，也能接受对方的独立。
        String label = slots().get("secure");
        assertTrue("安全型描述应含「表达需求」", label.contains("表达需求"));
        assertTrue("安全型描述应含「独立」", label.contains("独立"));
    }

    @Test
    public void noAcademicTermForDisorganized() {
        // M-04：显示名不用学术词。原来叫「紊乱型」，现在叫「混乱型」。
        String label = slots().get("disorganized");
        assertTrue("应是「混乱型」", label.startsWith("混乱型"));
        assertFalse("不该再叫「紊乱型」", label.contains("紊乱型"));
    }

    @Test
    public void allSixRenderCorrectly() throws Exception {
        // 六种都能渲染进 prompt。
        for (String key : slots().keySet()) {
            String out = OxPersonaModule.render(persona(key));
            assertTrue(key + " 应能渲染", out.contains("你的依恋风格是"));
            assertTrue(key + " 的标签应出现在输出里", out.contains(slots().get(key)));
        }
    }

    @Test
    public void enabledOfReturnsAllSix() throws Exception {
        // 六种都能被 enabledOf 读到。
        for (String key : slots().keySet()) {
            List<String> enabled = OxPersonaModule.enabledOf(persona(key),
                    OxPersonaModule.ATTACHMENT);
            assertEquals(key + " 应被读到", 1, enabled.size());
            assertEquals(key, enabled.get(0));
        }
    }

    @Test
    public void unknownAttachmentIgnored() throws Exception {
        // 旧 key（比如已删的旧命名）应被忽略，不崩。
        List<String> enabled = OxPersonaModule.enabledOf(
                persona("not_a_type"), OxPersonaModule.ATTACHMENT);
        assertTrue("未知 key 应被忽略", enabled.isEmpty());
    }

    @Test
    public void attachmentStillHighestPriority() {
        // M-02 的优先级不能被 M-04 破坏。
        assertEquals("依恋仍是最高优先级", 0,
                OxPersonaConflict.rankOf(OxPersonaModule.ATTACHMENT));
    }

    @Test
    public void labelsAreDistinct() {
        // 六个标签不能重复。
        java.util.Set<String> seen = new java.util.HashSet<>();
        for (String label : slots().values()) {
            assertTrue("标签不该重复：" + label, seen.add(label));
        }
    }
}
