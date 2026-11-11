package org.telegram.ox;

import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

/**
 * H-03：Skills 页重做。
 *
 * <p>验收：单按钮、无副标题。
 */
public class OxSkillsPageRedoTest {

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
        return read("TMessagesProj/src/main/java/org/telegram/ox/ui/settings/OxSkillsPage.java");
    }

    @Test
    public void subtitleRemoved() {
        // H-03：去掉副标题。
        String s = page();
        assertFalse("不该再有 OxRows.note 副标题", s.contains("OxRows.note(this"));
        assertFalse("不该再有「Skill 是打包好的提示词」长说明",
                s.contains("Skill 是打包好的提示词"));
    }

    @Test
    public void duplicateImportButtonRemoved() {
        // H-03：两个功能相同但大小不同的按钮——删掉小的那个。
        String s = page();
        assertFalse("不该再有「导入 zip」actionRow", s.contains("\"导入 zip\""));
    }

    @Test
    public void singleImportButton() {
        // 只剩底部大按钮（非空态）。
        String s = page();
        assertTrue("应有「导入 Skill」按钮", s.contains("\"导入 Skill\""));
        assertTrue("应条件渲染（非空态才显示）", s.contains("if (!list.isEmpty())"));
    }

    @Test
    public void emptyStateHasOwnButton() {
        // 空态里也有一个，但不和底部按钮同时出现。
        String s = page();
        assertTrue("空态应有按钮", s.contains("this::importZip, \"导入 Skill\""));
    }

    @Test
    public void showsTotalStatus() {
        // H-03：顶部显示已安装数量。
        String s = page();
        assertTrue("应有「已安装技能」", s.contains("\"已安装技能\""));
        assertTrue("应显示 N 个", s.contains("total + \" 个\""));
    }

    @Test
    public void exportStillWorks() {
        // H-03 不能破坏导出。
        String s = page();
        assertTrue("应保留导出", s.contains("\"导出全部 zip\""));
        assertTrue("应保留 exportZip", s.contains("this::exportZip"));
    }

    @Test
    public void listStillWorks() {
        // 已安装列表要保留。
        String s = page();
        assertTrue("应读 OxSkillStore.list", s.contains("OxSkillStore.list()"));
        assertTrue("应有「已安装」分组", s.contains("\"已安装 \" + list.size()"));
    }

    @Test
    public void deleteStillWorks() {
        String s = page();
        assertTrue("应保留删除", s.contains("\"删除\""));
        assertTrue("应有确认", s.contains("OxDialog.confirm(this, \"删除 Skill\""));
    }

    @Test
    public void noEmptySubtitleInEmptyState() {
        // 空态副文案也要短。
        String s = page();
        assertTrue("空态标题应是「还没有 Skill」", s.contains("\"还没有 Skill\""));
    }

    @Test
    public void onlyOneNoteCallSite() {
        // 确认整个文件没有 note() 调用。
        String s = page();
        int count = 0, i = 0;
        while ((i = s.indexOf("OxRows.note(", i)) >= 0) { count++; i++; }
        assertTrue("note() 调用应为 0，实际 " + count, count == 0);
    }
}
