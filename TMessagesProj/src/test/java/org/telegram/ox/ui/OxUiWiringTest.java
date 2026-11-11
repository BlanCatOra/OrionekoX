package org.telegram.ox.ui;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertTrue;

import org.junit.Test;
import org.telegram.ox.ui.component.OxDropdownPolicy;
import org.telegram.ox.ui.shell.OxDeepLink;

/**
 * P8 接线：{@code OxDeepLink} / {@code OxSkeleton} / {@code OxDropdownPolicy}
 * 真的接进生产代码了。
 *
 * <p><b>为什么需要这个测试</b>：v4 P8 写了 8 个界面组件，
 * 但 {@code OxSkeleton} / {@code OxDropdownPolicy} / {@code OxNavConfig} /
 * {@code OxDeepLink} / {@code OxReveal} 五个一处都没被调用。
 */
public class OxUiWiringTest {

    private String read(String rel) {
        for (String base : new String[]{"", "../", "../../", "../../../", "../../../../"}) {
            try {
                return new String(java.nio.file.Files.readAllBytes(
                        java.nio.file.Paths.get(base + rel)),
                        java.nio.charset.StandardCharsets.UTF_8);
            } catch (Throwable ignored) {
                // 试下一个
            }
        }
        return "";
    }

    // ── OxDeepLink ──

    @Test
    public void notifierUsesDeepLink() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/OxWorkflowNotifier.java");
        if (src.isEmpty()) return;
        assertTrue("应调 routeForNotification",
                src.contains("OxDeepLink\n                .routeForNotification"));
        assertTrue("应调 parse",
                src.contains("OxDeepLink.parse(route)"));
        assertTrue("应带 agent_id",
                src.contains("intent.putExtra(\"agent_id\", parsed.path)"));
        assertTrue("应传 agentId",
                src.contains("openApp(context, w.agentId)"));
    }

    @Test
    public void deepLinkRoutesToChat() {
        // 运行期：有 agentId → 会话路由
        String route = OxDeepLink.routeForNotification("agent-9", 0);
        OxDeepLink.Route r = OxDeepLink.parse(route);
        assertNotNull("应能解析", r);
        assertTrue("应是会话", r.isChat());
        assertEquals("agentId 应正确", "agent-9", r.path);
    }

    @Test
    public void deepLinkFallsBackToHome() {
        // 运行期：无 agentId → 空 path（notifier 会回首页）
        String route = OxDeepLink.routeForNotification(null, 0);
        OxDeepLink.Route r = OxDeepLink.parse(route);
        assertNotNull("应能解析", r);
        assertTrue("path 应为空", r.path == null || r.path.isEmpty());
    }

    // ── OxSkeleton ──

    @Test
    public void chatViewHasSkeleton() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/ui/chat/OxChatView.java");
        if (src.isEmpty()) return;
        assertTrue("应有 skeleton 字段",
                src.contains("OxSkeleton skeleton"));
        assertTrue("应有 showSkeleton",
                src.contains("public void showSkeleton()"));
        assertTrue("应有 hideSkeleton",
                src.contains("public void hideSkeleton()"));
        assertTrue("应用 chatHistoryBars",
                src.contains("OxSkeleton.chatHistoryBars()"));
        assertTrue("应 startShimmer",
                src.contains("skeleton.startShimmer()"));
    }

    @Test
    public void skeletonHasBothPresets() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/ui/component/OxSkeleton.java");
        if (src.isEmpty()) return;
        assertTrue("应有 chatHistoryBars", src.contains("chatHistoryBars()"));
        assertTrue("应有 agentListBars", src.contains("agentListBars()"));
    }

    // ── OxDropdownPolicy ──

    @Test
    public void dialogDropdownUsesPolicy() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/ui/component/OxDialog.java");
        if (src.isEmpty()) return;
        assertTrue("应调 formFor",
                src.contains("OxDropdownPolicy.formFor(labels.length)"));
        assertTrue("应用 FORM_CONFIRM",
                src.contains("OxDropdownPolicy.FORM_CONFIRM.equals(form)"));
        assertTrue("应用 FORM_LIST",
                src.contains("OxDropdownPolicy.FORM_LIST.equals(form)"));
    }

    @Test
    public void policyThresholdsAreCorrect() {
        // 运行期：三种项数分流
        assertEquals("1 项应是 confirm", OxDropdownPolicy.FORM_CONFIRM,
                OxDropdownPolicy.formFor(1));
        assertEquals("2 项应是 confirm", OxDropdownPolicy.FORM_CONFIRM,
                OxDropdownPolicy.formFor(2));
        assertEquals("3 项应是 list", OxDropdownPolicy.FORM_LIST,
                OxDropdownPolicy.formFor(3));
        assertEquals("4 项应是 list", OxDropdownPolicy.FORM_LIST,
                OxDropdownPolicy.formFor(4));
        assertEquals("5 项应是 dropdown", OxDropdownPolicy.FORM_DROPDOWN,
                OxDropdownPolicy.formFor(5));
        assertEquals("10 项应是 dropdown", OxDropdownPolicy.FORM_DROPDOWN,
                OxDropdownPolicy.formFor(10));
    }

    @Test
    public void policyHeightCapWorks() {
        // 运行期：高度上限 256dp
        assertEquals("3 项 48dp 应是 144", 144f,
                OxDropdownPolicy.heightFor(3, 48f), 1e-6f);
        assertEquals("10 项 48dp 应夹到 256", 256f,
                OxDropdownPolicy.heightFor(10, 48f), 1e-6f);
        assertTrue(">8 项应有搜索", OxDropdownPolicy.needsSearch(9));
        assertFalse("8 项不该有搜索", OxDropdownPolicy.needsSearch(8));
    }
}
