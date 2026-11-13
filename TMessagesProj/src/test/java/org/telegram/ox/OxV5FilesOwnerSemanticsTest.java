package org.telegram.ox;

import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Paths;

/**
 * M4.15：设定文件页「选择 Agent」的真实语义。
 *
 * <p>查清后的结论：它切换的是**这些设定文件属于哪个 Agent**（工作区归属），
 * 不是「选择某个 Agent 文件」。因此文案按归属写，标题始终显示当前归属，
 * 切完要给回执，返回按来源页正确回去。
 */
public class OxV5FilesOwnerSemanticsTest {

    private static String src(String path) throws Exception {
        return new String(Files.readAllBytes(Paths.get(path)), StandardCharsets.UTF_8);
    }

    @Test
    public void menuNamesTheOwnerSwitchNotFilePick() throws Exception {
        String view = src("src/main/java/org/telegram/ox/ui/files/OxFilesView.java");
        assertTrue("菜单项要写成切换归属", view.contains("切换归属 Agent"));
        assertFalse("不能继续叫「选择 Agent」误导成选文件",
                view.contains("\"选择 Agent\", \"记忆设置\""));
    }

    @Test
    public void currentOwnerIsVisibleInTitle() throws Exception {
        String view = src("src/main/java/org/telegram/ox/ui/files/OxFilesView.java");
        assertTrue("标题带当前归属 Agent", view.contains("setAgentTitle"));
        assertTrue(view.contains("设定文件 · "));
    }

    @Test
    public void switchingMarksCurrentAndConfirms() throws Exception {
        String activity = src("src/main/java/org/telegram/ox/ui/files/OxFilesActivity.java");
        assertTrue("列表里当前归属要打标记", activity.contains("（当前）"));
        assertTrue("切完给回执", activity.contains("已切换到 "));
        assertTrue("切换后刷新列表", activity.contains("refreshFiles()"));
    }

    @Test
    public void filesPageDoesNotRenameRealAgentSelector() throws Exception {
        // 真正的 Agent 选择（首页胶囊 / 全部 Agent 列表）不应被改成「设定文件」相关文案。
        String home = src("src/main/java/org/telegram/ox/ui/home/OxHomeView.java");
        assertTrue("首页胶囊仍是 Agent 切换", home.contains("当前 Agent"));
        String agents = src("src/main/java/org/telegram/ox/ui/agents/OxAgentListView.java");
        assertTrue("Agent 列表标题仍是 Agent", agents.contains("Agent"));
    }
}
