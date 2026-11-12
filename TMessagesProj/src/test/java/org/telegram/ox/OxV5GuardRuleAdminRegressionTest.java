package org.telegram.ox;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertNull;
import static org.junit.Assert.assertTrue;

import org.junit.Test;
import org.telegram.ox.guard.OxRuleStore;

/**
 * v5 R04 补充：输出控制规则集管理（自定义正则/权重/启停、内置硬边界只读）回归。
 *
 * <p>纯 JVM 没有 SQLite，所以数据层只测校验；界面接线用源码断言，
 * 行为验证放在模拟器实操回执里。
 */
public class OxV5GuardRuleAdminRegressionTest {

    // ---------- 模式校验 ----------

    @Test
    public void patternValidationAcceptsAllThreeForms() {
        assertNull(OxRuleStore.isValidPattern("regex:密码\\s*[:=]\\s*\\S+"));
        assertNull(OxRuleStore.isValidPattern("literal:内部测试账号"));
        assertNull(OxRuleStore.isValidPattern("普通文本只走向量"));
    }

    @Test
    public void patternValidationRejectsBadRegexAndEmptyBodies() {
        assertNotNull("空模式应被拒绝", OxRuleStore.isValidPattern(""));
        assertNotNull(OxRuleStore.isValidPattern("   "));
        assertNotNull("null 应被拒绝", OxRuleStore.isValidPattern(null));
        assertNotNull("空正则应被拒绝", OxRuleStore.isValidPattern("regex:"));
        assertNotNull("空字面应被拒绝", OxRuleStore.isValidPattern("literal:   "));
        String bad = OxRuleStore.isValidPattern("regex:([a-z");
        assertNotNull("非法正则应被拒绝", bad);
        assertTrue("错误要指出是正则语法", bad.contains("正则语法错误"));
    }

    @Test
    public void patternValidationCapsLength() {
        StringBuilder huge = new StringBuilder("regex:");
        for (int i = 0; i < 400; i++) huge.append('a');
        assertNotNull("超长模式应被拒绝", OxRuleStore.isValidPattern(huge.toString()));
    }

    @Test
    public void validateRejectsInvalidRegexRule() {
        OxRuleStore.Rule r = new OxRuleStore.Rule();
        r.agentId = "a";
        r.ruleId = "custom_1";
        r.pattern = "regex:([a-z";
        assertNotNull("非法正则不该入库", OxRuleStore.validate(r));

        r.pattern = "regex:[a-z]+";
        assertNull("合法规则应通过", OxRuleStore.validate(r));
    }

    @Test
    public void validateKeepsFieldLevelMessages() {
        assertNotNull(OxRuleStore.validate(null));

        OxRuleStore.Rule r = new OxRuleStore.Rule();
        assertTrue(OxRuleStore.validate(r).contains("agent_id"));
        r.agentId = "a";
        assertTrue(OxRuleStore.validate(r).contains("rule_id"));
        r.ruleId = "c";
        r.kind = "weird";
        assertTrue(OxRuleStore.validate(r).contains("kind"));
        r.kind = OxRuleStore.KIND_SAFETY;
        r.action = "explode";
        assertTrue(OxRuleStore.validate(r).contains("action"));
        r.action = OxRuleStore.ACTION_BLOCK;
        r.pattern = "";
        assertTrue(OxRuleStore.validate(r).contains("pattern"));
    }

    @Test
    public void builtinActionsStayInTheThreeKnownKinds() {
        assertEquals("block", OxRuleStore.ACTION_BLOCK);
        assertEquals("rewrite", OxRuleStore.ACTION_REWRITE);
        assertEquals("warn", OxRuleStore.ACTION_WARN);
        assertTrue(OxRuleStore.isValidKind(OxRuleStore.KIND_STYLE));
        assertTrue(OxRuleStore.isValidKind(OxRuleStore.KIND_SAFETY));
        assertTrue(OxRuleStore.isValidKind(OxRuleStore.KIND_NSFW));
        assertFalse(OxRuleStore.isValidKind("other"));
    }

    // ---------- 界面接线 ----------

    private String read(String rel) {
        for (String base : new String[]{"", "../", "../../", "../../../", "../../../../"}) {
            try {
                return new String(java.nio.file.Files.readAllBytes(
                        java.nio.file.Paths.get(base + rel)),
                        java.nio.charset.StandardCharsets.UTF_8);
            } catch (Throwable ignored) {
                // 试下一个
            }
        }
        return "";
    }

    /** 截取一个方法体（从签名到下一个 private 方法），用于局部断言。 */
    private static String methodBody(String src, String signature) {
        int start = src.indexOf(signature);
        if (start < 0) return "";
        int end = src.indexOf("\n    private ", start + signature.length());
        return end < 0 ? src.substring(start) : src.substring(start, end);
    }

    @Test
    public void guardPageIsRegisteredAndReachable() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/ui/settings/OxSettingsSubActivity.java");
        if (src.isEmpty()) return;
        assertTrue("应有独立子页常量", src.contains("PAGE_GUARD = \"guard\""));
        assertTrue("标题应为输出控制", src.contains("case PAGE_GUARD:\n                return \"输出控制\";"));
        assertTrue("应进入 buildGuard", src.contains("case PAGE_GUARD: buildGuard(col); break;"));
        assertTrue("对话页应有规则集入口", src.contains("row(\"规则集\""));
    }

    @Test
    public void ruleManagementLivesOnTheSamePageAsEvents() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/ui/settings/OxSettingsSubActivity.java");
        if (src.isEmpty()) return;
        String body = methodBody(src, "private void buildGuard(");
        assertNotNull(body);
        assertTrue("规则集来自数据库", body.contains("OxRuleStore.listAll("));
        assertTrue("同页展示最近判定", body.contains("listRecentEvents("));
        assertTrue("自定义规则可操作", body.contains("showGuardRuleActions("));
        assertTrue("可新建规则", body.contains("showGuardRuleEditor(agentId, null)"));
        assertTrue("内置规则只读入口", body.contains("showGuardBuiltin("));
    }

    @Test
    public void builtinRulesExposeNoMutationPath() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/ui/settings/OxSettingsSubActivity.java");
        if (src.isEmpty()) return;
        String body = methodBody(src, "private void showGuardBuiltin(");
        assertNotNull(body);
        assertTrue("要说明不可禁用/删除", body.contains("不可禁用"));
        assertFalse("内置规则不该有启停入口", body.contains("setEnabled("));
        assertFalse("内置规则不该有删除入口", body.contains("delete("));
        assertFalse("内置规则不该有改权重入口", body.contains("setWeight("));
    }

    @Test
    public void customRulesSupportEnableEditWeightAndDelete() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/ui/settings/OxSettingsSubActivity.java");
        if (src.isEmpty()) return;
        String actions = methodBody(src, "private void showGuardRuleActions(");
        assertTrue("应能启停", actions.contains("OxRuleStore.setEnabled("));
        assertTrue("应能编辑", actions.contains("showGuardRuleEditor(agentId, r)"));
        assertTrue("应能调权重", actions.contains("showGuardWeight(r)"));
        assertTrue("应能删除", actions.contains("OxRuleStore.delete("));

        String editor = methodBody(src, "private void showGuardRuleEditor(");
        assertTrue("应能新建", editor.contains("OxRuleStore.insert("));
        assertTrue("应能更新", editor.contains("OxRuleStore.update("));
        assertTrue("权重需单独落库", editor.contains("OxRuleStore.setWeight("));
        assertTrue("保存前校验模式", editor.contains("isValidPattern("));
        assertTrue("非法正则给出行内错误",
                editor.contains("guardShowError(error, patternError)"));
        assertTrue("错误提示放在表单顶部（滚出视野会看不到）",
                editor.indexOf("content.addView(error)") > 0
                        && editor.indexOf("content.addView(error)")
                        < editor.indexOf("guardField(\"规则名"));
    }

    @Test
    public void falsePositivePointsBackToRuleManagement() {
        String chat = read("TMessagesProj/src/main/java/org/telegram/ox/ui/chat/OxChatActivity.java");
        if (chat.isEmpty()) return;
        assertFalse("不该承诺自动下调权重（实际未接线）",
                chat.contains("规则权重会随回流下调"));
        assertTrue("应指引到规则集", chat.contains("输出控制"));
    }
}
