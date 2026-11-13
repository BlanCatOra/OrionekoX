package org.telegram.ox;

import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Paths;

/**
 * M5.6：箭头语义回归（跨页审计）。
 *
 * <p>D09=A 的全局约定：跳新页用 `›`；本页弹出面板/选择器用 `▾`；开关无箭头；
 * 纯状态行不可点、无箭头；本页直接动作用着色文字、无箭头。
 *
 * <p>M1.5 已经把设置子页清完；这一轮审计其余页面，把「点开是本页弹层/本页切换，
 * 却画着 ›」的行改成动作行或选择器行。
 */
public class OxV5ArrowSemanticsAuditTest {

    private static String src(String path) throws Exception {
        return new String(Files.readAllBytes(Paths.get(path)), StandardCharsets.UTF_8);
    }

    @Test
    public void mcpPageRowsAreActionsNotNavigation() throws Exception {
        String s = src("src/main/java/org/telegram/ox/ui/settings/OxMcpPage.java");
        assertFalse("「已注册 MCP 工具」只弹提示框，不该画 ›",
                s.contains("OxRows.row(this, \"已注册 MCP 工具\""));
        assertTrue(s.contains("OxRows.actionRow(this, \"已注册 MCP 工具\""));
        assertTrue(s.contains("OxRows.actionRow(this, \"DeepWiki\""));
        assertTrue(s.contains("OxRows.actionRow(this, \"Context7\""));
    }

    @Test
    public void skillsRowUsesPickerIndicator() throws Exception {
        String s = src("src/main/java/org/telegram/ox/ui/settings/OxSkillsPage.java");
        assertTrue("技能行在本页打开详情面板，应使用 ▾ 的选择器行",
                s.contains("OxRows.pickerRow(this,"));
        assertFalse("技能行不该还画 ›", s.contains("OxRows.row(this,\n                skill.name"));
    }

    @Test
    public void startupPolicyRowUsesCaretNotChevron() throws Exception {
        String s = src("src/main/java/org/telegram/ox/ui/settings/OxStartupSettingsActivity.java");
        assertTrue("「不再展示」是页内选择器，指示符改成 ▾", s.contains("\\u25be"));
        assertFalse("不该再用跳页箭头",
                s.indexOf("OxIcons.get(\"chevron\")") >= 0);
    }

    @Test
    public void groupAndWorkspaceRowsAreActions() throws Exception {
        String group = src("src/main/java/org/telegram/ox/ui/agents/OxGroupPage.java");
        assertFalse("群组卡片行在本页切换会话，不该画 ›",
                group.contains("OxRows.row(this,\n                        OxGroupStore.groupName"));
        assertTrue(group.contains("OxRows.actionRow(this,"));
        String ws = src("src/main/java/org/telegram/ox/ui/settings/OxWorkspacePage.java");
        assertFalse("工作区目录切换与文件打开都在本页，不该画 ›",
                ws.contains("OxRows.row(this,"));
        assertTrue(ws.contains("OxRows.actionRow(this,"));
    }

    @Test
    public void navigationRowsStillExistWhereTheyBelong() throws Exception {
        // 真跳页的地方仍应有 ›：设置主页的分组与行、资料页的两个入口。
        String home = src("src/main/java/org/telegram/ox/ui/settings/OxSettingsView.java");
        assertTrue("设置主页的行仍要画 ›（跳子页）", home.contains("chevron"));
        String profile = src("src/main/java/org/telegram/ox/ui/agents/OxAgentProfileView.java");
        assertTrue("资料页设定文件是跳页", profile.contains("filesArrow"));
        assertTrue("资料页 Provider 是全屏配置面", profile.contains("providerArrow"));
    }
}
