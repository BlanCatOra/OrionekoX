package org.telegram.ox;

import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

/**
 * G-08：工具权限页重做。
 *
 * <p>验收：工具列表可折叠；无「按 Agent 的设置」；无副标题。
 */
public class OxToolsPageRedoTest {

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

    private String page() {
        return read("TMessagesProj/src/main/java/org/telegram/ox/ui/settings/OxToolsPage.java");
    }

    @Test
    public void perAgentSectionRemoved() {
        // G-08：整块去掉。
        assertFalse("不该再有「按 Agent 设置」", page().contains("按 Agent 设置"));
    }

    @Test
    public void subtitleRemoved() {
        // G-08：去掉莫名其妙的描述副标题。
        String s = page();
        assertFalse("不该再有「每次询问」是默认…长说明",
                s.contains("\\u300c\\u6bcf\\u6b21\\u8be2\\u95ee\\u300d\\u662f\\u9ed8\\u8ba4"));
    }

    @Test
    public void toolsGroupedByCapability() {
        // G-08：按能力分组（照 Chatbox Capabilities）。
        String s = page();
        assertTrue("应有 CAPABILITIES 常量", s.contains("CAPABILITIES"));
        assertTrue("应有「文件」组", s.contains("\"文件\""));
        assertTrue("应有「终端与容器」组", s.contains("\"终端与容器\""));
        assertTrue("应有「界面操作」组", s.contains("\"界面操作\""));
        assertTrue("应有「网络」组", s.contains("\"网络\""));
        assertTrue("应有「Agent 与记忆」组", s.contains("\"Agent 与记忆\""));
        assertTrue("应有「其他」组", s.contains("\"其他\""));
    }

    @Test
    public void groupsAreCollapsible() {
        // G-08 核心：可折叠。
        String s = page();
        assertTrue("应有 expanded 折叠状态", s.contains("expanded"));
        assertTrue("点组行应切换折叠", s.contains("expanded.remove(capName)"));
        assertTrue("点组行应切换折叠", s.contains("expanded.add(capName)"));
        assertTrue("应 rebuild 刷新", s.contains("rebuild();"));
    }

    @Test
    public void defaultCollapsed() {
        // 默认全折叠——用户抱怨的就是一屏列完。
        String s = page();
        assertTrue("expanded 应是空 HashSet（默认全折叠）",
                s.contains("new java.util.HashSet<>()"));
    }

    @Test
    public void showsTotalStatus() {
        // G-08：顶部显示「已启用 12/35 个工具」。
        String s = page();
        assertTrue("应有「已启用工具」", s.contains("\"已启用工具\""));
        assertTrue("应算 enabled", s.contains("int enabled = 0"));
        assertTrue("应显示 N / M 个", s.contains("\" / \" + builtin.size() + \" 个\""));
    }

    @Test
    public void capabilityMappingWorks() {
        // 工具名要能归到组。
        String s = page();
        assertTrue("应有 capabilityOf", s.contains("private static String capabilityOf("));
        assertTrue("应匹配 read_file", s.contains("\"read_file\""));
        assertTrue("应匹配 shell", s.contains("\"shell\""));
        assertTrue("应匹配 ui_tap", s.contains("\"ui_tap\""));
        assertTrue("应匹配 http_get", s.contains("\"http_get\""));
    }

    @Test
    public void expandedShowsToolDetails() {
        // 展开后每个工具带策略标签和说明。
        String s = page();
        assertTrue("应显示工具名 + 策略", s.contains("t.name() + \"  \\u00b7  \" + label"));
        assertTrue("应有说明", s.contains("safeDescription(t)"));
    }

    @Test
    public void policyLabelsStillCorrect() {
        // G-10 的三档文案不能丢。
        String s = page();
        assertTrue("应有「完全允许」", s.contains("\\u5b8c\\u5168\\u5141\\u8bb8"));
        assertTrue("应有「禁止」", s.contains("\\u7981\\u6b62"));
        assertTrue("应有「每次询问」", s.contains("\\u6bcf\\u6b21\\u8be2\\u95ee"));
    }

    @Test
    public void overviewStillShowsCounts() {
        // 概览里的「内置工具 N」和「远端 MCP 工具」要保留。
        String s = page();
        assertTrue("应有内置工具计数", s.contains("\"内置工具\""));
        assertTrue("应有 MCP 工具计数", s.contains("\"远端 MCP 工具\""));
    }
}
