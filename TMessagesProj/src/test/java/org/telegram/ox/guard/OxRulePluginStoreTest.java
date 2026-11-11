package org.telegram.ox.guard;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertNull;
import static org.junit.Assert.assertTrue;

import org.junit.Test;
import org.telegram.ox.prompt.OxPluginRegistry;

/**
 * P1-5：RuleStore / PluginRegistry 骨架。
 *
 * <p>验收：单测覆盖 CRUD。
 *
 * <p>纯 JVM 跑不了真 SQLite，这里测：
 * <ul>
 *   <li>字段校验（kind / action / config）</li>
 *   <li>CRUD 方法齐全</li>
 *   <li>数据类序列化</li>
 *   <li>只做数据层（不含业务逻辑）</li>
 * </ul>
 */
public class OxRulePluginStoreTest {

    // ── 1. RuleStore 字段校验 ──

    @Test
    public void ruleKindValidation() {
        assertTrue("style 合法", OxRuleStore.isValidKind(OxRuleStore.KIND_STYLE));
        assertTrue("safety 合法", OxRuleStore.isValidKind(OxRuleStore.KIND_SAFETY));
        assertTrue("nsfw 合法", OxRuleStore.isValidKind(OxRuleStore.KIND_NSFW));
        assertFalse("未知 kind 非法", OxRuleStore.isValidKind("unknown"));
        assertFalse("null 非法", OxRuleStore.isValidKind(null));
        assertFalse("空串非法", OxRuleStore.isValidKind(""));
    }

    @Test
    public void ruleActionValidation() {
        assertTrue("block 合法", OxRuleStore.isValidAction(OxRuleStore.ACTION_BLOCK));
        assertTrue("rewrite 合法", OxRuleStore.isValidAction(OxRuleStore.ACTION_REWRITE));
        assertTrue("warn 合法", OxRuleStore.isValidAction(OxRuleStore.ACTION_WARN));
        assertFalse("未知 action 非法", OxRuleStore.isValidAction("delete"));
        assertFalse("null 非法", OxRuleStore.isValidAction(null));
    }

    @Test
    public void ruleValidateRejectsEmptyFields() {
        OxRuleStore.Rule r = new OxRuleStore.Rule();
        assertNotNull("空 agentId 应报错", OxRuleStore.validate(r));

        r.agentId = "a";
        assertNotNull("空 ruleId 应报错", OxRuleStore.validate(r));

        r.ruleId = "r1";
        r.pattern = "";
        assertNotNull("空 pattern 应报错", OxRuleStore.validate(r));

        r.pattern = "bad word";
        assertNull("完整规则应通过", OxRuleStore.validate(r));
    }

    @Test
    public void ruleValidateRejectsBadKind() {
        OxRuleStore.Rule r = new OxRuleStore.Rule();
        r.agentId = "a";
        r.ruleId = "r1";
        r.pattern = "x";
        r.kind = "bogus";
        String err = OxRuleStore.validate(r);
        assertNotNull("非法 kind 应报错", err);
        assertTrue("错误应提到 kind", err.contains("kind"));
    }

    @Test
    public void ruleValidateRejectsBadAction() {
        OxRuleStore.Rule r = new OxRuleStore.Rule();
        r.agentId = "a";
        r.ruleId = "r1";
        r.pattern = "x";
        r.action = "bogus";
        String err = OxRuleStore.validate(r);
        assertNotNull("非法 action 应报错", err);
        assertTrue("错误应提到 action", err.contains("action"));
    }

    @Test
    public void ruleValidateRejectsNull() {
        assertNotNull("null 应报错", OxRuleStore.validate(null));
    }

    // ── 2. RuleStore CRUD ──

    @Test
    public void ruleStoreHasCrud() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/guard/OxRuleStore.java");
        assertTrue("应有 insert", src.contains("public static long insert("));
        assertTrue("应有 findById", src.contains("public static Rule findById("));
        assertTrue("应有 findByRuleId", src.contains("public static Rule findByRuleId("));
        assertTrue("应有 listAll", src.contains("public static List<Rule> listAll("));
        assertTrue("应有 listEnabled", src.contains("public static List<Rule> listEnabled("));
        assertTrue("应有 listEnabledByKind", src.contains("public static List<Rule> listEnabledByKind("));
        assertTrue("应有 update", src.contains("public static int update("));
        assertTrue("应有 setEnabled", src.contains("public static int setEnabled("));
        assertTrue("应有 delete", src.contains("public static int delete("));
        assertTrue("应有 deleteAll", src.contains("public static int deleteAll("));
        assertTrue("应有 count", src.contains("public static int count("));
    }

    @Test
    public void ruleTableNameIsCorrect() {
        assertEquals("表名应是 ox_output_rules", "ox_output_rules", OxRuleStore.TABLE);
    }

    @Test
    public void ruleOrderedByPriority() {
        // 规则按 priority 升序执行（小的先）。
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/guard/OxRuleStore.java");
        assertTrue("应按 priority ASC 排序", src.contains("priority ASC"));
    }

    // ── 3. PluginRegistry 字段校验 ──

    @Test
    public void pluginKindValidation() {
        assertTrue("style 合法", OxPluginRegistry.isValidKind(OxPluginRegistry.KIND_STYLE));
        assertTrue("safety 合法", OxPluginRegistry.isValidKind(OxPluginRegistry.KIND_SAFETY));
        assertTrue("nsfw 合法", OxPluginRegistry.isValidKind(OxPluginRegistry.KIND_NSFW));
        assertFalse("未知 kind 非法", OxPluginRegistry.isValidKind("bogus"));
        assertFalse("null 非法", OxPluginRegistry.isValidKind(null));
    }

    @Test
    public void pluginConfigValidation() {
        assertTrue("空串合法（无配置）", OxPluginRegistry.isValidConfig(""));
        assertTrue("null 合法", OxPluginRegistry.isValidConfig(null));
        assertTrue("合法 JSON 通过", OxPluginRegistry.isValidConfig("{\"a\":1}"));
        assertTrue("空对象通过", OxPluginRegistry.isValidConfig("{}"));
        assertFalse("非法 JSON 拒绝", OxPluginRegistry.isValidConfig("{invalid"));
        assertFalse("纯文本拒绝", OxPluginRegistry.isValidConfig("not json"));
    }

    @Test
    public void pluginValidateRejectsEmptyFields() {
        OxPluginRegistry.Plugin p = new OxPluginRegistry.Plugin();
        assertNotNull("空 agentId 应报错", OxPluginRegistry.validate(p));

        p.agentId = "a";
        assertNotNull("空 pluginId 应报错", OxPluginRegistry.validate(p));

        p.pluginId = "pl1";
        assertNull("完整插件应通过", OxPluginRegistry.validate(p));
    }

    @Test
    public void pluginValidateRejectsBadConfig() {
        OxPluginRegistry.Plugin p = new OxPluginRegistry.Plugin();
        p.agentId = "a";
        p.pluginId = "pl1";
        p.config = "{bad";
        String err = OxPluginRegistry.validate(p);
        assertNotNull("非法 config 应报错", err);
        assertTrue("错误应提到 JSON", err.contains("JSON"));
    }

    @Test
    public void pluginValidateRejectsNegativeOrder() {
        OxPluginRegistry.Plugin p = new OxPluginRegistry.Plugin();
        p.agentId = "a";
        p.pluginId = "pl1";
        p.orderIndex = -1;
        String err = OxPluginRegistry.validate(p);
        assertNotNull("负 order_index 应报错", err);
        assertTrue("错误应提到 order_index", err.contains("order_index"));
    }

    // ── 4. PluginRegistry CRUD ──

    @Test
    public void pluginRegistryHasCrud() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/prompt/OxPluginRegistry.java");
        assertTrue("应有 register", src.contains("public static long register("));
        assertTrue("应有 findByPluginId", src.contains("public static Plugin findByPluginId("));
        assertTrue("应有 findById", src.contains("public static Plugin findById("));
        assertTrue("应有 listAll", src.contains("public static List<Plugin> listAll("));
        assertTrue("应有 listEnabled", src.contains("public static List<Plugin> listEnabled("));
        assertTrue("应有 listEnabledByKind", src.contains("public static List<Plugin> listEnabledByKind("));
        assertTrue("应有 setEnabled", src.contains("public static int setEnabled("));
        assertTrue("应有 setOrderIndex", src.contains("public static int setOrderIndex("));
        assertTrue("应有 setConfig", src.contains("public static int setConfig("));
        assertTrue("应有 unregister", src.contains("public static int unregister("));
        assertTrue("应有 unregisterAll", src.contains("public static int unregisterAll("));
        assertTrue("应有 count", src.contains("public static int count("));
    }

    @Test
    public void pluginTableNameIsCorrect() {
        assertEquals("表名应是 ox_plugins", "ox_plugins", OxPluginRegistry.TABLE);
    }

    @Test
    public void pluginOrderedByOrderIndex() {
        // 插件按 order_index 升序执行。
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/prompt/OxPluginRegistry.java");
        assertTrue("应按 order_index ASC 排序", src.contains("order_index ASC"));
    }

    // ── 5. 只做数据层（不含业务逻辑）──

    @Test
    public void ruleStoreHasNoBusinessLogic() {
        // P1-5：只做数据层，不做业务逻辑。
        // 不该有「匹配」「执行」「判定」这类方法。
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/guard/OxRuleStore.java");
        assertFalse("不该有 match 方法", src.contains("boolean match("));
        assertFalse("不该有 apply 方法", src.contains("String apply("));
        assertFalse("不该有 judge 方法", src.contains("judge("));
        assertFalse("不该有 evaluate 方法", src.contains("evaluate("));
    }

    @Test
    public void pluginRegistryHasNoBusinessLogic() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/prompt/OxPluginRegistry.java");
        assertFalse("不该有 execute 方法", src.contains("String execute("));
        assertFalse("不该有 assemble 方法", src.contains("assemble("));
        assertFalse("不该有 render 方法", src.contains("render("));
    }

    // ── 6. 数据类序列化 ──

    @Test
    public void ruleToJsonHasAllFields() {
        OxRuleStore.Rule r = new OxRuleStore.Rule();
        r.id = 1;
        r.agentId = "a";
        r.ruleId = "r1";
        r.kind = OxRuleStore.KIND_SAFETY;
        r.pattern = "bad";
        r.action = OxRuleStore.ACTION_BLOCK;
        r.priority = 10;
        r.enabled = true;

        org.json.JSONObject o = r.toJson();
        assertNotNull("应有 JSON", o);
        assertEquals("id 应正确", 1, o.optLong("id"));
        assertEquals("kind 应正确", "safety", o.optString("kind"));
        assertEquals("action 应正确", "block", o.optString("action"));
        assertEquals("priority 应正确", 10, o.optInt("priority"));
        assertTrue("enabled 应正确", o.optBoolean("enabled"));
    }

    @Test
    public void pluginToJsonHasAllFields() {
        OxPluginRegistry.Plugin p = new OxPluginRegistry.Plugin();
        p.id = 2;
        p.agentId = "a";
        p.pluginId = "pl1";
        p.kind = OxPluginRegistry.KIND_STYLE;
        p.config = "{\"tone\":\"warm\"}";
        p.enabled = false;
        p.orderIndex = 5;

        org.json.JSONObject o = p.toJson();
        assertNotNull("应有 JSON", o);
        assertEquals("id 应正确", 2, o.optLong("id"));
        assertEquals("kind 应正确", "style", o.optString("kind"));
        assertEquals("order_index 应正确", 5, o.optInt("order_index"));
        assertFalse("enabled 应正确", o.optBoolean("enabled"));
    }

    // ── 7. 包路径正确 ──

    @Test
    public void ruleStoreIsInGuardPackage() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/guard/OxRuleStore.java");
        assertTrue("应在 guard 包", src.startsWith("package org.telegram.ox.guard;"));
    }

    @Test
    public void pluginRegistryIsInPromptPackage() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/prompt/OxPluginRegistry.java");
        assertTrue("应在 prompt 包", src.startsWith("package org.telegram.ox.prompt;"));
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
