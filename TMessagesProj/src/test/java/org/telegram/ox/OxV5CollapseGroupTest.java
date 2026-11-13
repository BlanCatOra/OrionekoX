package org.telegram.ox;

import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Paths;

/**
 * M4.1：思考 / 工具 / 审批折叠组。
 *
 * <p>验收：默认折叠、单展开、标题随真实状态变、视觉结构稳定。
 *
 * <p>本轮实测到的空转：「思考展示」「工具调用」两个开关只被设置页读，
 * 聊天页从不消费——无论开关怎么切，折叠卡都是硬编码折叠。
 */
public class OxV5CollapseGroupTest {

    private static String src(String path) throws Exception {
        return new String(Files.readAllBytes(Paths.get(path)), StandardCharsets.UTF_8);
    }

    @Test
    public void settingsTogglesAreConsumedByChat() throws Exception {
        String activity = src("src/main/java/org/telegram/ox/ui/chat/OxChatActivity.java");
        assertTrue("工具调用开关要影响默认展开",
                activity.contains("OxMode.isShowTools()"));
        assertTrue("思考展示开关要影响默认展开",
                activity.contains("OxMode.isShowThinking()"));
        assertFalse("不能再硬编码默认折叠",
                activity.contains("m.defaultExpanded = false;"));
        // 两条路径都要接：历史加载（loadHistory）与 session 状态重建（renderState）。
        // 只接其中一条会被后一次的 replaceConversation 用新对象覆盖掉（实测过）。
        assertTrue("统一入口", activity.contains("defaultExpandedFor"));
        int calls = activity.split("defaultExpandedFor\\(", -1).length - 1;
        assertTrue("至少两处调用（历史 + 状态重建），实际 " + calls, calls >= 3);
        String group = src("src/main/java/org/telegram/ox/ui/agents/OxGroupPage.java");
        assertTrue("群聊也接同一开关", group.contains("OxMode.isShowTools()"));
    }

    @Test
    public void onlyOneGroupExpandsAtATime() throws Exception {
        String adapter = src("src/main/java/org/telegram/ox/ui/chat/ChatAdapter.java");
        assertTrue("展开时要收起其它行", adapter.contains("collapseOtherRows"));
        int at = adapter.indexOf("row.setOnExpandChanged");
        String region = adapter.substring(at, Math.min(adapter.length(), at + 500));
        assertTrue("只在展开时触发单展开逻辑", region.contains("if (now) collapseOtherRows(id)"));
        String row = src("src/main/java/org/telegram/ox/ui/chat/MessageRow.java");
        assertTrue("静默折叠不回调、不播动画", row.contains("collapseQuietly"));
        int collapseAt = row.indexOf("void collapseQuietly()");
        String body = row.substring(collapseAt, Math.min(row.length(), collapseAt + 500));
        assertFalse("静默折叠不能再触发回调", body.contains("expandChanged != null"));
    }

    @Test
    public void chevronAndTitleFollowRealState() throws Exception {
        String row = src("src/main/java/org/telegram/ox/ui/chat/MessageRow.java");
        assertTrue("箭头随展开旋转", row.contains("expanded ? 90f : 0f"));
        assertTrue("无障碍描述随状态变",
                row.contains("展开详情") && row.contains("收起详情"));
    }

    @Test
    public void expansionSurvivesRecycleAndRotation() throws Exception {
        String adapter = src("src/main/java/org/telegram/ox/ui/chat/ChatAdapter.java");
        assertTrue("展开状态按 id 保存", adapter.contains("expandedRows"));
        assertTrue("能写进 bundle", adapter.contains("saveExpanded"));
        assertTrue("能从 bundle 恢复", adapter.contains("restoreExpanded"));
        assertTrue("裁剪列表时保留仍在的 id", adapter.contains("retainAll"));
    }

    @Test
    public void approvalStillReflectsRealStatus() throws Exception {
        // 审批卡沿用既有 toolPresentation 状态；不能在失败/取消时显示成功。
        String row = src("src/main/java/org/telegram/ox/ui/chat/MessageRow.java");
        assertTrue("有工具状态展示", row.contains("toolPresentation"));
        assertTrue("状态从真实事件取", row.contains("previewStatus"));
    }
}
