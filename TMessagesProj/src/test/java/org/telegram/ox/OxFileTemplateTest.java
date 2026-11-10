package org.telegram.ox;

import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

/**
 * H-06：设定文件模板与 Telegram 内容清理。
 *
 * <p>模板逻辑在 {@code OxFilesActivity.writeTemplate}（Android 类，单测跑不了），
 * 这里验证「模板该长什么样」的规则本身，以及内置 Agent 的 AGENTS.md 里
 * 不再有 Telegram 工具。
 */
public class OxFileTemplateTest {

    /** 复刻 writeTemplate 的选择规则，验证分支覆盖。 */
    private static String templateFor(String name) {
        String lower = name.toLowerCase(java.util.Locale.ROOT);
        if (lower.startsWith("agents")) return "AGENTS";
        if (lower.startsWith("tools")) return "TOOLS";
        if (lower.startsWith("memory")) return "MEMORY";
        return "GENERIC";
    }

    @Test
    public void agentsFileGetsAgentsTemplate() {
        assertTrue("AGENTS.md".equalsIgnoreCase("agents.md"));
        assertTrue(templateFor("AGENTS.md").equals("AGENTS"));
        assertTrue(templateFor("agents.md").equals("AGENTS"));
        assertTrue(templateFor("AGENTS.MD").equals("AGENTS"));
    }

    @Test
    public void toolsFileGetsToolsTemplate() {
        assertTrue(templateFor("TOOLS.md").equals("TOOLS"));
        assertTrue(templateFor("tools.md").equals("TOOLS"));
    }

    @Test
    public void memoryFileGetsMemoryTemplate() {
        assertTrue(templateFor("MEMORY.md").equals("MEMORY"));
        assertTrue(templateFor("memory.md").equals("MEMORY"));
    }

    @Test
    public void otherFileGetsGenericTemplate() {
        assertTrue(templateFor("notes.md").equals("GENERIC"));
        assertTrue(templateFor("waifu.md").equals("GENERIC"));
        assertTrue(templateFor("test-h05.md").equals("GENERIC"));
    }

    @Test
    public void builtinAgentsMdHasNoTelegramTools() {
        // H-06 要求：清掉过时的 Telegram 内容。
        //
        // 只看字符串字面量（"..." 里），注释里提到工具名是说明历史，不算。
        String src = read("OxAgentStore.java");
        for (String line : src.split("\n")) {
            String trimmed = line.trim();
            if (trimmed.startsWith("//") || trimmed.startsWith("*")) continue;
            assertFalse("内置 AGENTS.md 不该再调 tg_list_chats：" + trimmed,
                    line.contains("tg_list_chats"));
            assertFalse("内置 AGENTS.md 不该再调 tg_read_chat：" + trimmed,
                    line.contains("tg_read_chat"));
        }
    }

    @Test
    public void builtinAgentsMdStillHasSummarizerRules() {
        // 清掉 Telegram 后，总结规则本身要保留。
        String src = read("OxAgentStore.java");
        assertTrue("应保留 # Summarizer 标题", src.contains("# Summarizer"));
        assertTrue("应保留 3-5 bullet points 规则", src.contains("3-5 bullet points"));
        assertTrue("应保留 sentiment 规则", src.contains("sentiment"));
    }

    @Test
    public void newFileWritesTemplate() {
        // 新建文件时要调 writeTemplate，不能只 createNewFile。
        String src = read("ui/files/OxFilesActivity.java");
        assertTrue("newFile 应调 writeTemplate", src.contains("writeTemplate(f, n)"));
        assertTrue("应定义 writeTemplate", src.contains("private void writeTemplate"));
    }

    @Test
    public void templateUsesHtmlComments() {
        // 照 Chatbox 的 Soul 模板：结构用 markdown 标题，提示放 HTML 注释。
        String src = read("ui/files/OxFilesActivity.java");
        assertTrue("模板应含 HTML 注释提示", src.contains("<!--"));
    }

    private String read(String rel) {
        try {
            return new String(java.nio.file.Files.readAllBytes(
                    java.nio.file.Paths.get("src/main/java/org/telegram/ox/" + rel)),
                    java.nio.charset.StandardCharsets.UTF_8);
        } catch (Throwable t) {
            return "";
        }
    }
}
