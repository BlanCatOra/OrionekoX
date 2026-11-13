package org.telegram.ox;

import org.junit.Test;

import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Paths;

import static org.junit.Assert.*;

/** M3.6：切换 Agent 时会话/草稿/模型的归属。 */
public class OxAgentSwitchIsolationTest {

    private static String read(String rel) {
        for (String base : new String[]{"", "../", "../../"}) {
            try {
                return new String(Files.readAllBytes(Paths.get(base + rel)),
                        StandardCharsets.UTF_8);
            } catch (Throwable ignored) {
                // 试下一个 base
            }
        }
        return "";
    }

    private static final String J = "TMessagesProj/src/main/java/org/telegram/ox/";

    @Test public void chatsAreStoredPerAgent() {
        String s = read(J + "OxAgentStore.java");
        assertTrue("会话按 agent 目录存放", s.contains("agentDir("));
        assertTrue(s.contains("\"chat.json\""));
    }

    @Test public void draftsAreKeyedByAgentId() {
        String drafts = read(J + "OxDrafts.java");
        assertTrue("save 需要 agentId", drafts.contains("save(@NonNull Context ctx, @NonNull String agentId"));
        String chat = read(J + "ui/chat/OxChatActivity.java");
        assertTrue("退出时按当前 agent 存草稿",
                chat.contains("OxDrafts.save(this, currentAgent.id, chat.draftText())"));
        assertTrue("打开时按当前 agent 读草稿",
                chat.contains("OxDrafts.load(this, currentAgent.id)"));
    }

    @Test public void modelFollowsTheAgentNotAGlobal() {
        String chat = read(J + "ui/chat/OxChatActivity.java");
        assertTrue("模型胶囊读当前 agent", chat.contains("agent.effectiveModel()"));
        assertTrue("思考强度读当前 agent", chat.contains("agent.effectiveReasoningEffort()"));
    }

    @Test public void switchingSetsActiveAgentAndRefreshesHome() {
        String home = read(J + "ui/home/OxHomeActivity.java");
        int pick = home.indexOf("OxMode.setActiveAgentId(picked.id)");
        assertTrue("切换要写活跃 Agent", pick > 0);
        assertTrue("切换后立刻刷新胶囊与卡片", home.contains("view.refreshActiveAgentData()"));
    }

    @Test public void switchingNeverTouchesStoredHistory() {
        // 切换只改「当前是谁」，不能删除/重建任何会话文件。
        String home = read(J + "ui/home/OxHomeActivity.java");
        int start = home.indexOf("private void showAgentSwitcher(");
        String body = home.substring(start, Math.min(home.length(), start + 3000));
        assertFalse("切换不该删除会话", body.contains("deleteChat") || body.contains("chat.json"));
        assertFalse("切换不该重建页面", body.contains("recreate()"));
    }
}
