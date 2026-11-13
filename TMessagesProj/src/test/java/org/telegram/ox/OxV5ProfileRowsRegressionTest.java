package org.telegram.ox;

import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Paths;

/**
 * M4.13：Provider / 设定文件并列行。
 *
 * <p>验收：「统一边框、行高、内边距、按压和导航含义；同层控件同族，
 * 字段长名称不裁切」。改前 Provider 只有一个标题、设定文件有「数量 + ›」，
 * 两者还在两张独立卡片里，看起来不是同一类入口。
 */
public class OxV5ProfileRowsRegressionTest {

    private static String src(String path) throws Exception {
        return new String(Files.readAllBytes(Paths.get(path)), StandardCharsets.UTF_8);
    }

    @Test
    public void bothRowsShareOneCard() throws Exception {
        String s = src("src/main/java/org/telegram/ox/ui/agents/OxAgentProfileView.java");
        assertTrue("应有内层卡片承接两行背景", s.contains("filesCard"));
        assertTrue("卡片背景只挂内层卡片，两行本身透明",
                s.contains("filesRow.setBackground(null)"));
        assertTrue("两行之间要有分隔线", s.contains("filesDivider"));
    }

    @Test
    public void providerRowShowsCurrentValue() throws Exception {
        String s = src("src/main/java/org/telegram/ox/ui/agents/OxAgentProfileView.java");
        assertTrue("Provider 行要有当前值视图", s.contains("providerValue"));
        assertTrue("要能设置 Provider 当前值", s.contains("setProviderValue("));
        assertTrue("未配置时显示「未配置」", s.contains("\\u672a\\u914d\\u7f6e")
                || s.contains("未配置"));
        String caller = src("src/main/java/org/telegram/ox/ui/agents/OxAgentsActivity.java");
        assertTrue("资料页要把 Provider/模型填进该行", caller.contains("setProviderValue("));
    }

    @Test
    public void bothRowsKeepSameHeightAndPadding() throws Exception {
        String s = src("src/main/java/org/telegram/ox/ui/agents/OxAgentProfileView.java");
        int providerPad = s.indexOf("providerRow.setPadding(dp(FILES_PAD_H), 0, dp(FILES_PAD_H), 0)");
        int filesPad = s.indexOf("filesRow.setPadding(dp(FILES_PAD_H), 0, dp(FILES_PAD_H), 0)");
        assertTrue("两行内边距应一致", providerPad > 0 && filesPad > 0);
        assertTrue("两行高度应共用同一常量", s.contains("dp(FILES_H)"));
        int heights = 0;
        int at = 0;
        while ((at = s.indexOf("dp(FILES_H)", at)) >= 0) { heights++; at += 5; }
        assertTrue("两行都应按 FILES_H 定高，实际出现 " + heights + " 次", heights >= 2);
    }

    @Test
    public void arrowColorFollowsTheme() throws Exception {
        String s = src("src/main/java/org/telegram/ox/ui/agents/OxAgentProfileView.java");
        assertTrue("Provider 箭头也要按主题着色", s.contains("providerArrowView"));
        assertTrue("设定文件箭头保持着色", s.contains("filesArrow"));
    }
}
