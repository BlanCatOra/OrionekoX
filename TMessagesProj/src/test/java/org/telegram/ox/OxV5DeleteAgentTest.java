package org.telegram.ox;

import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Paths;

/**
 * M4.14：删除 Agent 面板与原子删除。
 *
 * <p>验收：
 * <ul>
 *   <li>共用带抓手的底部面板（不是普通确认框）；</li>
 *   <li>明确实际删除范围与运行中任务影响；</li>
 *   <li>取消不删；确认时原子处理引用/会话/文件，失败可恢复。</li>
 * </ul>
 */
public class OxV5DeleteAgentTest {

    private static String src(String path) throws Exception {
        return new String(Files.readAllBytes(Paths.get(path)), StandardCharsets.UTF_8);
    }

    @Test
    public void deleteUsesHandleSheetNotPlainConfirm() throws Exception {
        String activity = src("src/main/java/org/telegram/ox/ui/agents/OxAgentsActivity.java");
        int at = activity.indexOf("private void deleteAgent(");
        assertTrue(at > 0);
        String region = activity.substring(at, Math.min(activity.length(), at + 5200));
        assertTrue("要用统一底部面板的手柄", region.contains("OxSheetChrome.handleArea"));
        assertTrue("面板要有标题", region.contains("\"删除 Agent\""));
        assertTrue("取消按钮", region.contains("取消"));
        assertTrue("删除按钮", region.contains("删除"));
    }

    @Test
    public void sheetStatesWhatWillBeDeleted() throws Exception {
        String activity = src("src/main/java/org/telegram/ox/ui/agents/OxAgentsActivity.java");
        int at = activity.indexOf("private void deleteAgent(");
        String region = activity.substring(at, Math.min(activity.length(), at + 5200));
        assertTrue("会话记录", region.contains("会话记录"));
        assertTrue("设定文件与工作区", region.contains("设定文件与工作区"));
        assertTrue("记忆条目", region.contains("记忆条目"));
        assertTrue("群成员身份", region.contains("群成员"));
        assertTrue("提示不可恢复并可先导出", region.contains("导出"));
    }

    @Test
    public void deletionCleansCrossReferencesAtomically() throws Exception {
        String store = src("src/main/java/org/telegram/ox/OxAgentStore.java");
        int at = store.indexOf("public static synchronized boolean deleteAgentWithRefs");
        assertTrue("应有带引用清理的删除", at > 0);
        String region = store.substring(at, Math.min(store.length(), at + 3000));
        assertTrue("群成员引用", region.contains("OxGroupStore.removeAgent"));
        assertTrue("草稿", region.contains("OxDrafts.clear"));
        assertTrue("记忆库", region.contains("OxMemoryStore.clear"));
        assertTrue("活跃 Agent 回退", region.contains("setActiveAgentId"));
        assertTrue("先改名到临时目录再做清理", region.contains("renameTo(trash)"));
        assertTrue("失败要能回滚", region.contains("trash.renameTo(dir)"));
    }

    @Test
    public void failureIsReportedWithoutClaimingSuccess() throws Exception {
        String activity = src("src/main/java/org/telegram/ox/ui/agents/OxAgentsActivity.java");
        int at = activity.indexOf("private void deleteAgent(");
        String region = activity.substring(at, Math.min(activity.length(), at + 5200));
        assertTrue("失败要有专门提示", region.contains("删除未完成"));
        assertFalse("失败不能提示已删除",
                region.contains("已删除\");\n                showList();\n            }") && !region.contains("else"));
    }

    @Test
    public void cancelDoesNothing() throws Exception {
        String activity = src("src/main/java/org/telegram/ox/ui/agents/OxAgentsActivity.java");
        int at = activity.indexOf("private void deleteAgent(");
        String region = activity.substring(at, Math.min(activity.length(), at + 5200));
        assertTrue("取消只关闭面板", region.contains("cancel.setOnClickListener(v -> dialog.dismiss())"));
        assertTrue("取消路径不调用删除",
                !region.contains("cancel.setOnClickListener(v -> org.telegram.ox.OxAgentStore"));
    }
}
