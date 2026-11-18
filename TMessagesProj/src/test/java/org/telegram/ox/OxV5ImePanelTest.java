package org.telegram.ox;

import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Paths;

/**
 * 附件面板与软键盘连续切换、返回手势优先级及旋转高度重算测试。
 */
public class OxV5ImePanelTest {

    private static String src(String path) throws Exception {
        return new String(Files.readAllBytes(Paths.get(path)), StandardCharsets.UTF_8);
    }

    @Test
    public void backClosesPanelBeforeLeavingPage() throws Exception {
        String activity = src("src/main/java/org/telegram/ox/ui/chat/OxChatActivity.java");
        int at = activity.indexOf("private void handleSystemBack()");
        assertTrue(at > 0);
        String region = activity.substring(at, Math.min(activity.length(), at + 2200));
        assertTrue("返回要先收面板", region.contains("chat.isPanelOpen()"));
        assertTrue("表情面板同样先收", region.contains("chat.isEmojiOpen()"));
        // 收面板分支必须在 finish() 之前
        assertTrue("收面板在结束页之前",
                region.indexOf("chat.hidePanel()") < region.indexOf("finish()"));
    }

    @Test
    public void keyboardAndPanelStayExclusive() throws Exception {
        String view = src("src/main/java/org/telegram/ox/ui/chat/OxChatView.java");
        assertTrue("输入框获得焦点时收面板",
                view.contains("hasFocus && panelOpen") && view.contains("hidePanel()"));
        int emoji = view.indexOf("public void setEmojiOpen(boolean open)");
        String body = view.substring(emoji, Math.min(view.length(), emoji + 1200));
        assertTrue("开表情面板前先收键盘", body.contains("hideSoftInputFromWindow"));
    }

    @Test
    public void panelHeightFollowsRealInsetsWithFallback() throws Exception {
        String view = src("src/main/java/org/telegram/ox/ui/chat/OxChatView.java");
        assertTrue("按真实 IME insets 记录高度",
                view.contains("WindowInsetsCompat.Type.ime()"));
        assertTrue("缓存高度只作为回退", view.contains("PANEL_H_FALLBACK"));
        // 高度变化时面板跟随更新
        assertTrue("insets 更新时重算面板高度",
                view.contains("if (panelOpen) applyPanelHeight()"));
    }

    @Test
    public void orientationChangeInvalidatesCachedHeight() throws Exception {
        String view = src("src/main/java/org/telegram/ox/ui/chat/OxChatView.java");
        // 注意容器内还有一个匿名 onSizeChanged，这里按带空格的签名定位本类方法
        int at = view.indexOf("onSizeChanged(int w, int h, int oldw, int oldh)");
        assertTrue("要有尺寸变化处理", at > 0);
        String body = view.substring(at, Math.min(view.length(), at + 700));
        assertTrue("尺寸变化作废缓存", body.contains("imeHeightPx = 0"));
        assertTrue("面板开着时按新高度重算", body.contains("applyPanelHeight()"));
    }

    @Test
    public void draftSurvivesPanelToggle() throws Exception {
        String activity = src("src/main/java/org/telegram/ox/ui/chat/OxChatActivity.java");
        // 附件面板开合不应清空草稿：打开只做 hideSoftInput/面板挂载
        int at = activity.indexOf("chat.setOnAttach");
        String region = activity.substring(at, Math.min(activity.length(), at + 1400));
        assertFalse("开附件面板不能清草稿", region.contains("setDraftText(\"\""));
        assertTrue("草稿由输入框自身维护", src(
                "src/main/java/org/telegram/ox/ui/chat/OxChatView.java")
                .contains("setDraftText"));
    }
}
