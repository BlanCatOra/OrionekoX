package org.telegram.ox;

import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

/**
 * M-03：persona 存储方案。
 *
 * <p>验收：人设不污染 agentsMd；关掉后 agentsMd 原样。
 */
public class OxPersonaStorageTest {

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

    private String store() {
        return read("TMessagesProj/src/main/java/org/telegram/ox/OxAgentStore.java");
    }

    private String agent() {
        return read("TMessagesProj/src/main/java/org/telegram/ox/OxAgent.java");
    }

    @Test
    public void personaFieldExists() {
        // M-03：agent.json 新增可选字段 persona。
        String s = agent();
        assertTrue("OxAgent 应有 persona 字段", s.contains("public JSONObject persona"));
        assertTrue("fromJson 应读 persona", s.contains("a.persona = o.optJSONObject(\"persona\")"));
        assertTrue("toJson 应写 persona", s.contains("o.put(\"persona\", persona)"));
    }

    @Test
    public void personaIsOptional() {
        // 可选：没设时不写进 JSON。
        String s = agent();
        assertTrue("应条件写入", s.contains("if (persona != null) o.put(\"persona\", persona)"));
    }

    @Test
    public void savePersonaDoesNotTouchAgentsMd() {
        // M-03 硬约束：永远不写回 agentsMd。
        String s = store();
        int at = s.indexOf("public static void savePersona(");
        assertTrue("应有 savePersona", at > 0);
        String body = s.substring(at, Math.min(at + 1600, s.length()));
        // 只看代码行（去掉注释），确认没有写 AGENTS.md 的调用
        boolean writesAgentsMd = false;
        for (String line : body.split("\n")) {
            String t = line.trim();
            if (t.startsWith("//") || t.startsWith("*") || t.startsWith("/*")) continue;
            if (t.contains("AGENTS.md") && (t.contains("writeFile") || t.contains("File("))) {
                writesAgentsMd = true;
            }
        }
        assertFalse("savePersona 不该写 AGENTS.md", writesAgentsMd);
        assertTrue("应注释说明不写 AGENTS.md", body.contains("不写 AGENTS.md"));
    }

    @Test
    public void savePersonaOnlyWritesAgentJson() {
        String s = store();
        int at = s.indexOf("public static void savePersona(");
        String body = s.substring(at, Math.min(at + 1600, s.length()));
        assertTrue("应写 agent.json", body.contains("\"agent.json\""));
        assertTrue("应只改 persona 字段", body.contains("o.put(\"persona\", persona)"));
        assertTrue("null 时应移除", body.contains("o.remove(\"persona\")"));
    }

    @Test
    public void savePersonaPreservesOtherFields() {
        // 读现有 JSON 再改，不覆盖其他字段。
        String s = store();
        int at = s.indexOf("public static void savePersona(");
        String body = s.substring(at, Math.min(at + 1600, s.length()));
        assertTrue("应读现有 JSON", body.contains("readFile(f)"));
        assertTrue("应解析成 JSONObject", body.contains("new JSONObject(raw)"));
    }

    @Test
    public void writeFileUsesFsync() {
        // M-03：用 commit() 而不是 apply()——同步写 + fsync。
        String s = store();
        int at = s.indexOf("private static void writeFile(");
        assertTrue("应有 writeFile", at > 0);
        String body = s.substring(at, Math.min(at + 600, s.length()));
        assertTrue("应 flush", body.contains("out.flush()"));
        assertTrue("应 fsync", body.contains("out.getFD().sync()"));
    }

    @Test
    public void noApplyInAgentStore() {
        // 不该用 SharedPreferences.apply()——只看代码行，不看注释。
        String s = store();
        boolean usesApply = false;
        for (String line : s.split("\n")) {
            String t = line.trim();
            if (t.startsWith("//") || t.startsWith("*") || t.startsWith("/*")) continue;
            if (t.contains(".apply()")) usesApply = true;
        }
        assertFalse("OxAgentStore 不该用 apply()", usesApply);
    }

    @Test
    public void saveAgentStillWritesAgentsMd() {
        // saveAgent（完整保存）仍然写 AGENTS.md——那是用户主动改的路径。
        String s = store();
        int at = s.indexOf("public static boolean saveAgent(");
        String body = s.substring(at, Math.min(at + 2000, s.length()));
        assertTrue("saveAgent 应写 AGENTS.md", body.contains("\"AGENTS.md\""));
    }

    @Test
    public void storagePathIsAgentJson() {
        // M-03：files/oxagents/<agentId>/agent.json
        String s = store();
        assertTrue("应有 oxagents 目录", s.contains("oxagents"));
        assertTrue("应有 agent.json", s.contains("\"agent.json\""));
    }

    @Test
    public void personaStructureMatchesSpec() throws Exception {
        // M-03 的结构：persona.slots.<类>.enabled
        org.json.JSONObject p = new org.json.JSONObject();
        org.json.JSONObject slots = new org.json.JSONObject();
        org.json.JSONObject mbti = new org.json.JSONObject();
        mbti.put("enabled", new org.json.JSONArray().put("INTJ"));
        slots.put("mbti", mbti);
        p.put("slots", slots);

        // OxPersonaModule 能读这个结构
        java.util.List<String> enabled =
                OxPersonaModule.enabledOf(p, OxPersonaModule.MBTI);
        assertTrue("应能读到 INTJ", enabled.contains("INTJ"));

        // 序列化再读回，结构不变
        String json = p.toString();
        org.json.JSONObject back = new org.json.JSONObject(json);
        assertTrue("往返后仍能读",
                OxPersonaModule.enabledOf(back, OxPersonaModule.MBTI).contains("INTJ"));
    }

    @Test
    public void turningOffRestoresAgentsMd() throws Exception {
        // M-03 验收：关掉后 agentsMd 原样。
        String md = "# 用户手写的提示词\n\n这是我自己写的。";
        // 全关（persona = null）
        String out = OxPersonaModule.compose(md, null);
        assertTrue("关掉后应原样", out.equals(md));

        // 开了再关，agentsMd 本身没变
        org.json.JSONObject p = new org.json.JSONObject();
        org.json.JSONObject slots = new org.json.JSONObject();
        org.json.JSONObject mbti = new org.json.JSONObject();
        mbti.put("enabled", new org.json.JSONArray().put("INTJ"));
        slots.put("mbti", mbti);
        p.put("slots", slots);

        String on = OxPersonaModule.compose(md, p);
        assertFalse("开着时应不同", on.equals(md));
        assertTrue("开着时 agentsMd 仍在最前", on.startsWith(md));

        // 关掉
        String off = OxPersonaModule.compose(md, null);
        assertTrue("关掉后应恢复原样", off.equals(md));
    }
}
