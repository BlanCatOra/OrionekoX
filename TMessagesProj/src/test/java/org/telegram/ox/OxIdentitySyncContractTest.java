package org.telegram.ox;

import org.junit.Test;

import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Paths;

import static org.junit.Assert.*;

/** M3.5：四处显示与失败语义的源码契约。 */
public class OxIdentitySyncContractTest {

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

    @Test public void saveAgentReportsFailureAndPublishesOnlyOnSuccess() {
        String s = read(J + "OxAgentStore.java");
        assertFalse(s.isEmpty());
        assertTrue("保存要能返回成败", s.contains("public static boolean saveAgent(OxAgent a)"));
        assertTrue("成功才发布身份事件", s.contains("OxIdentityEvents.publishAgent(a)"));
        // publish 必须发生在返回成功之前。
        int method = s.indexOf("public static boolean saveAgent(OxAgent a)");
        String body = s.substring(method, Math.min(s.length(), method + 2000));
        int publish = body.indexOf("OxIdentityEvents.publishAgent(a)");
        int success = body.indexOf("return true;");
        assertTrue("发布应在写盘成功的分支里", publish > 0 && success > publish);
    }

    @Test public void userProfileChangesPublishToo() {
        String s = read(J + "OxMode.java");
        assertTrue("改昵称要发事件", s.contains("OxIdentityEvents.publishUser()"));
        assertTrue("换头像要发事件", s.contains("publishUser()"));
        assertTrue("换头像要失效该路径的缓存",
                s.contains("OxAvatar.invalidate("));
    }

    @Test public void fourSurfacesSubscribe() {
        assertTrue("首页胶囊", read(J + "ui/home/OxHomeView.java")
                .contains("OxIdentityEvents.addListener(identityListener)"));
        assertTrue("聊天顶栏", read(J + "ui/chat/OxChatActivity.java")
                .contains("OxIdentityEvents.addListener(identityListener)"));
        assertTrue("会话列表", read(J + "ui/agents/OxAgentListView.java")
                .contains("OxIdentityEvents.addListener(identityListener)"));
        assertTrue("资料页", read(J + "ui/agents/OxAgentsActivity.java")
                .contains("profileView.setProfile(change.name, profileSubtitle, change.avatarPath)"));
        assertTrue("本机资料页", read(J + "ui/settings/OxSettingsActivity.java")
                .contains("OxIdentityEvents.addListener(identityListener)"));
    }

    @Test public void surfacesUnsubscribe() {
        assertTrue(read(J + "ui/home/OxHomeView.java")
                .contains("OxIdentityEvents.removeListener(identityListener)"));
        assertTrue(read(J + "ui/chat/OxChatActivity.java")
                .contains("OxIdentityEvents.removeListener(identityListener)"));
        assertTrue(read(J + "ui/agents/OxAgentListView.java")
                .contains("OxIdentityEvents.removeListener(identityListener)"));
        assertTrue(read(J + "ui/settings/OxSettingsActivity.java")
                .contains("OxIdentityEvents.removeListener(identityListener)"));
    }

    @Test public void renameFailureRestoresOldNameAndDoesNotClaimSuccess() {
        String s = read(J + "ui/agents/OxAgentsActivity.java");
        int start = s.indexOf("boolean saved = org.telegram.ox.OxAgentStore.saveAgent(a);");
        assertTrue("改名要检查保存结果", start > 0);
        String body = s.substring(start, Math.min(s.length(), start + 400));
        assertTrue("失败要回滚内存里的名字", body.contains("a.name = before"));
        assertTrue("失败要提示重试", body.contains("保存失败，请重试"));
    }

    @Test public void chatTitleOnlyFollowsItsOwnAgent() {
        String s = read(J + "ui/chat/OxChatActivity.java");
        int start = s.indexOf("OxIdentityEvents.Listener identityListener");
        assertTrue(start > 0);
        String body = s.substring(start, Math.min(s.length(), start + 500));
        assertTrue("只处理 Agent 变更", body.contains("if (change.agentId == null) return;"));
        assertTrue("只处理当前 Agent", body.contains("!change.agentId.equals(agent.id)"));
    }
}
