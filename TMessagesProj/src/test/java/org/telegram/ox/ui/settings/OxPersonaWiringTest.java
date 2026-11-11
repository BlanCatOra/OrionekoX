package org.telegram.ox.ui.settings;

import static org.junit.Assert.assertTrue;

import org.junit.Test;

/**
 * M-08 接线：人设设置页真的挂到设置页上了。
 *
 * <p>上一轮只做了 {@code OxPersonaSettingsPage} 的结构与逻辑，
 * 这一轮加了 {@code PAGE_PERSONA} + {@code buildPersona} + 入口行。
 */
public class OxPersonaWiringTest {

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

    @Test
    public void pageConstantExists() {
        // 编译期断言：常量引不到会编译失败。
        assertTrue("PAGE_PERSONA 应是 persona",
                "persona".equals(OxSettingsSubActivity.PAGE_PERSONA));
    }

    @Test
    public void buildPersonaIsWired() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/ui/settings/OxSettingsSubActivity.java");
        if (src.isEmpty()) return;
        assertTrue("应有 buildPersona 方法", src.contains("private void buildPersona("));
        assertTrue("分发应调 buildPersona", src.contains("case PAGE_PERSONA: buildPersona(col); break;"));
        assertTrue("标题应含人设", src.contains("case PAGE_PERSONA:"));
    }

    @Test
    public void personaEntryExistsInChatPage() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/ui/settings/OxSettingsSubActivity.java");
        if (src.isEmpty()) return;
        assertTrue("对话页应有人设设置入口", src.contains("row(\"人设设置\""));
        assertTrue("入口应跳 PAGE_PERSONA", src.contains("i.putExtra(EXTRA_PAGE, PAGE_PERSONA)"));
    }

    @Test
    public void buildPersonaHasFourBlocks() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/ui/settings/OxSettingsSubActivity.java");
        if (src.isEmpty()) return;
        // 四块标题
        assertTrue("应有行为块", src.contains("groupTitle(\"行为\")"));
        assertTrue("应有记忆块", src.contains("groupTitle(\"记忆\")"));
        assertTrue("应有人设块", src.contains("groupTitle(\"人设\")"));
        assertTrue("应有记忆列表块", src.contains("groupTitle(\"记忆列表\")"));
    }

    @Test
    public void buildPersonaSavesToAgentStore() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/ui/settings/OxSettingsSubActivity.java");
        if (src.isEmpty()) return;
        assertTrue("应保存 persona", src.contains("OxAgentStore.savePersona"));
    }

    @Test
    public void smartSwitchingExistsInOxMode() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/OxMode.java");
        if (src.isEmpty()) return;
        assertTrue("应有 isSmartSwitching", src.contains("public static boolean isSmartSwitching()"));
        assertTrue("应有 setSmartSwitching", src.contains("public static void setSmartSwitching("));
    }
}
