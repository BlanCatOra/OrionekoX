package org.telegram.ox;

import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Paths;

/**
 * M4.2：默认设定文件与实际 Prompt 的统一来源。
 *
 * <p>验收：保存→文件重读→最终请求核对；不只注入不展示；动态系统块不反写覆盖用户原文。
 *
 * <p>本轮实测的两个问题：
 * <ol>
 *   <li>设置页「提示词预览」用的是写死的示例 Profile（占位符跑一遍 assemble），
 *       与实际发送的系统提示词没有关系——典型的「只注入不展示」；</li>
 *   <li>插件段与人格/记忆段的拼装散在会话流程里，没有可复用的同源入口。</li>
 * </ol>
 */
public class OxV5SystemPromptSourceTest {

    private static String src(String path) throws Exception {
        return new String(Files.readAllBytes(Paths.get(path)), StandardCharsets.UTF_8);
    }

    @Test
    public void previewUsesRuntimeAssembly() throws Exception {
        String session = src("src/main/java/org/telegram/ox/OxChatSession.java");
        assertTrue("要有同源预览入口", session.contains("previewSystemPrompt"));
        int at = session.indexOf("public static String previewSystemPrompt");
        String region = session.substring(at, Math.min(session.length(), at + 1800));
        assertTrue("预览要走运行时的记忆装配", region.contains("OxMemoryContext.build"));
        assertTrue("预览要接插件段", region.contains("withPlugins"));
    }

    @Test
    public void previewIsNoLongerPlaceholderDemo() throws Exception {
        String settings = src("src/main/java/org/telegram/ox/ui/settings/OxSettingsSubActivity.java");
        int at = settings.indexOf("private void showPromptPreview");
        assertTrue(at > 0);
        String region = settings.substring(at, Math.min(settings.length(), at + 2200));
        assertFalse("不能再跑写死的示例 Profile", region.contains("OxPromptAssembler"));
        assertFalse("不能留占位符", region.contains("{{char}}"));
        assertFalse("不能留假记忆占位", region.contains("记忆核心会在这里"));
        assertTrue("要真的取运行时结果", region.contains("previewSystemPrompt"));
        assertTrue("要说明与真实请求同源", region.contains("与真实请求同源"));
    }

    @Test
    public void pluginsUseOneSharedComposer() throws Exception {
        String session = src("src/main/java/org/telegram/ox/OxChatSession.java");
        assertTrue("运行时与预览共用一个插件拼接函数", session.contains("static String withPlugins"));
        // 运行时路径应该只调用一次，不再内联复制一份
        int calls = session.split(java.util.regex.Pattern.quote("withPlugins("), -1).length - 1;
        assertTrue("应有一处定义 + 至少两处调用（预览与运行时），实际 " + calls, calls >= 3);
    }

    @Test
    public void dynamicBlocksNeverWriteBackToAgentsMd() throws Exception {
        String store = src("src/main/java/org/telegram/ox/OxAgentStore.java");
        // AGENTS.md 只由用户/保存流程写入，动态块（记忆/插件/时间）不得反写
        assertFalse("动态记忆块不能写回 AGENTS.md",
                store.contains("writeFile(agentsFile, memoryMd"));
        assertFalse("插件段不能写回 AGENTS.md",
                store.contains("writeFile(agentsFile, withPlugins"));
        assertTrue("AGENTS.md 写入来源是用户字段",
                store.contains("writeFile(agentsFile, a.agentsMd"));
    }

    @Test
    public void savedFileIsReadBackForRuntime() throws Exception {
        String store = src("src/main/java/org/telegram/ox/OxAgentStore.java");
        int at = store.indexOf("public static OxAgent loadAgent");
        String region = store.substring(at, Math.min(store.length(), at + 1200));
        assertTrue("文件比 JSON 新时以文件为准（保存→重读一致）", region.contains("a.agentsMd = text"));
        assertTrue("运行时字段来自 JSON/文件", region.contains("OxAgent.fromJson"));
    }

    @Test
    public void previewRowSitsOnTheChatPage() throws Exception {
        String settings = src("src/main/java/org/telegram/ox/ui/settings/OxSettingsSubActivity.java");
        int chat = settings.indexOf("private void buildChat(@NonNull LinearLayout col)");
        int end = settings.indexOf("col.addView(c2, lp());", chat);
        String page = settings.substring(chat, end);
        assertTrue("「展示」卡片里要有提示词预览", page.contains("提示词预览"));
        // 容器卡片里不该再挂着提示词预览
        int term = settings.indexOf("private void buildTerminal(");
        if (term > 0) {
            int termEnd = settings.indexOf("提示词预览", term);
            assertTrue("终端页不应再有预览入口", termEnd < 0 || termEnd > settings.indexOf("buildChat"));
        }
    }

    @Test
    public void pageTitlesAreChineseInDefaultResources() throws Exception {
        // 预览时实测发现：对话页标题显示 "Chat"（values/strings.xml 默认值是英文），
        // 页面正文却是中文——混合语言界面。
        String values = src("src/main/res/values/strings.xml");
        for (String page : new String[]{"OxPageMemory", "OxPagePlanLog", "OxPageChat",
                "OxPageLook", "OxPageMaterial", "OxPageEffects", "OxPageBackground",
                "OxPageTerminal"}) {
            int at = values.indexOf("<string name=\"" + page + "\">");
            assertTrue("缺资源 " + page, at > 0);
            String region = values.substring(at, Math.min(values.length(), at + 120));
            assertFalse("默认值不应是英文：" + page,
                    region.matches("(?s).*<string name=\"[^\"]+\">[A-Za-z][A-Za-z ]*</string>"));
        }
    }
}
