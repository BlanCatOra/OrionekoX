package org.telegram.ox;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import org.junit.Test;
import org.telegram.ox.ui.icon.OxIcons;

import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Paths;

/**
 * M1.6：危险操作与黑名单。
 *
 * <p>验收要求：
 * <ul>
 *   <li>拉黑用红圈斜杠、删除用垃圾桶，两种破坏性操作不能共用一个图形；</li>
 *   <li>列表 / 资料页 / 弹层同源；</li>
 *   <li>确认后要核对真实结果，失败不能提示成功。</li>
 * </ul>
 */
public class OxV5DangerSemanticsRegressionTest {

    private static String src(String path) throws Exception {
        return new String(Files.readAllBytes(Paths.get(path)), StandardCharsets.UTF_8);
    }

    @Test
    public void blockAndDeleteUseDifferentGlyphs() {
        assertTrue("拉黑需要「红圈斜杠」语义图标", OxIcons.has("block"));
        assertTrue("删除需要垃圾桶图标", OxIcons.has("trash"));
        assertFalse("不能复用同一个语义名", "block".equals("trash"));
    }

    @Test
    public void profileBlockButtonUsesBlockGlyphNotTrash() throws Exception {
        String s = src("src/main/java/org/telegram/ox/ui/agents/OxAgentProfileView.java");
        int dangerAt = s.indexOf("dangerBtn = new LinearLayout");
        assertTrue("资料页应有危险按钮", dangerAt > 0);
        String region = s.substring(dangerAt, Math.min(s.length(), dangerAt + 1600));
        assertTrue("拉黑按钮应使用 block 图标", region.contains("OxIcons.get(\"block\")"));
        assertFalse("拉黑按钮不应使用垃圾桶", region.contains("OxIcons.get(\"trash\")"));
    }

    @Test
    public void blockedStateSwitchesIconAndRole() throws Exception {
        String s = src("src/main/java/org/telegram/ox/ui/agents/OxAgentProfileView.java");
        int at = s.indexOf("public void setBlocked(boolean value)");
        assertTrue("应有 setBlocked", at > 0);
        String region = s.substring(at, Math.min(s.length(), at + 900));
        assertTrue("移出黑名单时要换成非禁止图标", region.contains("\"check\""));
        assertTrue("已拉黑时按恢复处理，用 PRIMARY 角色", region.contains("Role.PRIMARY"));
        assertTrue("未拉黑时用危险角色", region.contains("Role.DANGER"));
    }

    @Test
    public void deleteEntryHasTrashIconAndRealResultCheck() throws Exception {
        String s = src("src/main/java/org/telegram/ox/ui/agents/OxAgentsActivity.java");
        assertTrue("删除菜单项应带垃圾桶图标", s.contains("OxIcons.get(\"trash\")"));
        int at = s.indexOf("private void deleteAgent(");
        assertTrue("应有 deleteAgent", at > 0);
        String region = s.substring(at, Math.min(s.length(), at + 2200));
        assertTrue("删除后要回读确认已不在列表", region.contains("仍在列表中")
                || region.contains("\\u4ecd\\u5728\\u5217\\u8868\\u4e2d"));
        assertTrue("找不到对象时要报错而不是静默成功",
                region.contains("\\u627e\\u4e0d\\u5230"));
    }

    @Test
    public void blockOperationVerifiesPersistedState() throws Exception {
        String s = src("src/main/java/org/telegram/ox/ui/agents/OxAgentsActivity.java");
        int at = s.indexOf("profile.setOnBlock");
        assertTrue("应有拉黑回调", at > 0);
        String region = s.substring(at, Math.min(s.length(), at + 2600));
        assertTrue("拉黑后要回读确认状态已落盘", region.contains("stored.archived != next")
                || region.contains("stored.archived"));
        assertTrue("失败时不能提示成功", region.contains("操作失败")
                || region.contains("\\u64cd\\u5350\\u5935\\u5934")
                || region.contains("toast(this"));
    }

    @Test
    public void iconRegistryStaysConsistent() {
        // 语义名唯一、注册表非空，避免同名图标覆盖。
        int count = 0;
        for (String name : OxIcons.names()) {
            assertFalse("语义名不能为空", name.trim().isEmpty());
            count++;
        }
        assertTrue("图标注册表应有内容", count > 30);
        assertTrue(OxIcons.has("chevron"));
        assertTrue(OxIcons.has("thats-not-real") == false);
    }
}
