package org.telegram.ox;

import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

/**
 * G-11：MCP 页重做。
 *
 * <p>验收：点进去是管理页；文案 ≤ 8 字。
 */
public class OxMcpPageTest {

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
        return read("TMessagesProj/src/main/java/org/telegram/ox/ui/settings/OxMcpPage.java");
    }

    @Test
    public void topNoteRemoved() {
        // G-11：文案精简——顶部那段长说明删掉。
        String s = page();
        assertFalse("不该再有「MCP 服务器提供远端工具」长句",
                s.contains("MCP 服务器提供远端工具"));
    }

    @Test
    public void emptyStateIsShort() {
        // G-11：文案 ≤ 8 字。
        String s = page();
        assertTrue("空态标题应是「还没有服务器」", s.contains("\"还没有服务器\""));
        assertTrue("空态副文案应是「添加一个 MCP 地址。」",
                s.contains("\"添加一个 MCP 地址。\""));
        assertFalse("不该再有长副文案",
                s.contains("点下面的「添加服务器」填一个 MCP 地址，或从 JSON 导入。"));
    }

    @Test
    public void statusUsesConnectionWords() {
        // G-11：状态用「已连接 / 未连接 / 连接失败」。
        String s = page();
        assertTrue("应有「已连接」", s.contains("\"已连接 · \""));
        assertTrue("应有「未连接」", s.contains("\"未连接\""));
        assertTrue("应有「连接失败」", s.contains("\"连接失败\""));
        assertFalse("不该再用「未刷新」", s.contains("\"未刷新\""));
        assertFalse("不该再用「刷新中…」", s.contains("\"刷新中…\""));
    }

    @Test
    public void terminologyIsMcpNotRemote() {
        // G-11：术语用 MCP，不要「远端 MCP 工具」。
        String s = page();
        assertTrue("应有「已注册 MCP 工具」", s.contains("\"已注册 MCP 工具\""));
        // 用户可见文案里不该有「远端工具」
        assertFalse("不该有「远端工具」文案", s.contains("\"远端工具\""));
        assertFalse("不该有「及其远端工具」", s.contains("及其远端工具"));
    }

    @Test
    public void hasTestConnectionButton() {
        // G-11：添加服务器表单要有「测试连接」按钮。
        String s = page();
        assertTrue("应有「测试连接」按钮", s.contains("\"测试连接\""));
        assertTrue("应有「连接中…」状态", s.contains("\"连接中…\""));
        assertTrue("成功应提示「连接成功」", s.contains("\"连接成功\""));
    }

    @Test
    public void testConnectionUsesRealApi() {
        // 测试连接要真调 refreshServer，不是假装成功。
        String s = page();
        assertTrue("应调 OxMcpManager.refreshServer",
                s.contains("OxMcpManager.refreshServer(probe)"));
        assertTrue("应读 probe.toolCount", s.contains("probe.toolCount"));
    }

    @Test
    public void failureShowsConcreteError() {
        // G-11：连接失败显示具体错误，不是「连接失败」四个字。
        String s = page();
        assertTrue("应把 lastError 传给弹窗",
                s.contains("OxDialog.alert(this, \"连接失败\", s.lastError)"));
        assertTrue("测试连接失败也应显示具体错误",
                s.contains("OxDialog.alert(this, \"连接失败\", err)"));
    }

    @Test
    public void isManagementPageNotDescriptionDialog() {
        // G-11：点进去是管理页（有服务器列表 + 添加按钮），不是描述弹窗。
        String s = page();
        assertTrue("应有服务器列表", s.contains("OxMcpManager.getServers()"));
        assertTrue("应有添加按钮", s.contains("\"添加服务器\""));
        assertTrue("应有开关", s.contains("OxRows.switchRow"));
    }

    @Test
    public void serverRowShowsTransportAndState() {
        // G-11：每项 = 名称 + 传输方式 + 状态 + 开关。
        String s = page();
        assertTrue("应有状态行", s.contains("OxRows.actionRow(this, \"状态\""));
        assertTrue("应显示 URL（传输地址）", s.contains("s.url"));
    }
}
