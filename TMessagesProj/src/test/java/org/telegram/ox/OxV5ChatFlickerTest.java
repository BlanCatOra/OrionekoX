package org.telegram.ox;

import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Paths;

/**
 * M4.3：折叠 / 点击闪烁。
 *
 * <p>定位到的重绘链：{@code OxMaterialScene.onDescendantInvalidated} 会把整张 backdrop 标脏，
 * 下一帧重录底图并遍历整棵树刷新玻璃面。折叠展开与流式追加都是**每帧** invalidate，
 * 于是每帧重录一次整页 —— 表现为「整页闪烁」。
 *
 * <p>处理：动画/流式期间冻结背景（{@code setBackdropFrozen}），结束后解冻并补一次重采样。
 */
public class OxV5ChatFlickerTest {

    private static String src(String path) throws Exception {
        return new String(Files.readAllBytes(Paths.get(path)), StandardCharsets.UTF_8);
    }

    @Test
    public void foldAnimationFreezesBackdrop() throws Exception {
        String adapter = src("src/main/java/org/telegram/ox/ui/chat/ChatAdapter.java");
        assertTrue("折叠开始要通知外部", adapter.contains("onFoldStarted"));
        String view = src("src/main/java/org/telegram/ox/ui/chat/OxChatView.java");
        assertTrue("聊天页要接住折叠事件", view.contains("setOnFoldStarted"));
        assertTrue("折叠期间冻结背景", view.contains("setBackdropFrozen(true)"));
        assertTrue("动画结束后解冻", view.contains("setBackdropFrozen(false)"));
        assertTrue("解冻要按动效时长延时", view.contains("REGULAR_MS"));
    }

    @Test
    public void streamingFreezesBackdrop() throws Exception {
        String view = src("src/main/java/org/telegram/ox/ui/chat/OxChatView.java");
        assertTrue("流式开始冻结", view.contains("setStreamingBackdrop(true)"));
        assertTrue("流式结束解冻", view.contains("setStreamingBackdrop(false)"));
        // replaceConversation 切页回来也要按真实态同步
        assertTrue("切页按流式状态同步冻结",
                view.contains("setStreamingBackdrop(!streaming.isEmpty())"));
    }

    @Test
    public void expandedStateOfOthersIsNotReset() throws Exception {
        String adapter = src("src/main/java/org/telegram/ox/ui/chat/ChatAdapter.java");
        assertTrue("展开状态按 id 记录", adapter.contains("expandedRows"));
        assertTrue("裁剪时保留仍在的 id", adapter.contains("retainAll"));
        // 单展开只通过静默折叠，不重建整个列表
        // 只允许出现在注释里（说明为什么不用），不能真的调用
        int commentAt = adapter.indexOf("不调 {@code notifyDataSetChanged()}");
        int callAt = adapter.indexOf("notifyDataSetChanged();");
        assertTrue("文档应说明为何不用", commentAt > 0);
        assertTrue("不能真的调用 notifyDataSetChanged", callAt < 0);
    }

    @Test
    public void listKeepsItemAnimatorOffToAvoidDoubleFade() throws Exception {
        String view = src("src/main/java/org/telegram/ox/ui/chat/OxChatView.java");
        assertTrue("列表关闭默认动画，避免与共享动效叠加",
                view.contains("list.setItemAnimator(null)"));
    }
}
