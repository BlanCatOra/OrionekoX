package org.telegram.ox;

import static org.junit.Assert.assertTrue;

import org.junit.Test;

import java.io.File;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;

/**
 * 第 7 层（消息级作用域）的 UI 入口（UI-14）。
 *
 * <p><b>2026-11-12 的缺口</b>：七层合并链最高层是
 * {@code instances.message}。写入 API
 * （{@code SkinDocument.putInstanceScope}）早就有了，但<b>没有任何 UI 入口</b>
 * ——用户想「只把这一条消息改个色」做不到。
 *
 * <p>这个测试钉住三件事：
 * <ol>
 *   <li>长按菜单有「只改这一条」项</li>
 *   <li>{@code OxChatActivity} 有对应的 case 分发</li>
 *   <li>写的是<b>真实被读取的组件</b>（page / avatar），不是凭空造的</li>
 * </ol>
 *
 * <p>第 3 条是核心。第一版写 {@code bubble.in}，但 {@code MessageRow} 里
 * 根本没有气泡背景——3-7 布局是竖线 + 头像 + 文字。写了没人读。
 */
public class OxInstanceScopeUiTest {

    private static final String CHAT = "TMessagesProj/src/main/java/org/telegram/ox/ui/chat/";

    private String read(String rel) {
        for (String base : new String[]{"", "../", "../../", "../../../", "../../../../"}) {
            try {
                File f = new File(base + rel);
                if (f.isFile()) {
                    return new String(Files.readAllBytes(f.toPath()), StandardCharsets.UTF_8);
                }
            } catch (Throwable ignored) {
                // 试下一个
            }
        }
        return "";
    }

    // ── 一、菜单项 ──

    @Test
    public void menuHasStyleOneItem() {
        String src = read(CHAT + "OxChatMenu.java");
        if (src.isEmpty()) return;
        assertTrue("长按菜单应有 style_one 项",
                src.contains("\"style_one\""));
        assertTrue("菜单项应有中文标签（只改这一条）",
                src.contains("u53ea\\u6539\\u8fd9\\u4e00\\u6761"));
    }

    // ── 二、分发 ──

    @Test
    public void chatActivityHandlesStyleOne() {
        String src = read(CHAT + "OxChatActivity.java");
        if (src.isEmpty()) return;
        assertTrue("应处理 case \"style_one\"",
                src.contains("case \"style_one\":"));
        assertTrue("应调 showInstanceStylePicker",
                src.contains("showInstanceStylePicker(msg)"));
    }

    @Test
    public void hasInstanceStylePicker() {
        String src = read(CHAT + "OxChatActivity.java");
        if (src.isEmpty()) return;
        assertTrue("应有 showInstanceStylePicker 方法",
                src.contains("private void showInstanceStylePicker("));
    }

    @Test
    public void hasSaveInstanceScopeOverride() {
        String src = read(CHAT + "OxChatActivity.java");
        if (src.isEmpty()) return;
        assertTrue("应有 saveInstanceScopeOverride 方法",
                src.contains("private void saveInstanceScopeOverride("));
        assertTrue("应调 doc.putInstanceScope",
                src.contains("doc.putInstanceScope("));
    }

    // ── 三、写的是真实被读取的组件 ──

    @Test
    public void writesPageComponent() {
        String src = read(CHAT + "OxChatActivity.java");
        if (src.isEmpty()) return;
        // page 是 MessageRow.reapplyStyle 里真实 resolve 的
        assertTrue("应写 page 组件（正文色）",
                src.contains("comp.put(\"page\""));
    }

    @Test
    public void writesAvatarComponent() {
        String src = read(CHAT + "OxChatActivity.java");
        if (src.isEmpty()) return;
        assertTrue("应写 avatar 组件（头像底色/圆角）",
                src.contains("comp.put(\"avatar\""));
    }

    @Test
    public void doesNotWriteNonexistentBubble() {
        String src = read(CHAT + "OxChatActivity.java");
        if (src.isEmpty()) return;
        // 第一版写 bubble.in，但 MessageRow 里没有气泡背景
        assertTrue("不该写 bubble.in（MessageRow 里没有气泡底）",
                !src.contains("comp.put(\"bubble.in\""));
    }

    @Test
    public void messageRowResolvesPageAndAvatar() {
        // 反向验证：page 和 avatar 确实被 MessageRow resolve
        String src = read(CHAT + "MessageRow.java");
        if (src.isEmpty()) return;
        assertTrue("MessageRow 应 resolve page",
                src.contains("SkinEngine.resolve(\"page\""));
        assertTrue("MessageRow 应 resolve avatar",
                src.contains("SkinEngine.resolve(\"avatar\""));
    }

    // ── 四、清除路径 ──

    @Test
    public void supportsClearingInstanceOverride() {
        String src = read(CHAT + "OxChatActivity.java");
        if (src.isEmpty()) return;
        assertTrue("应支持清除这一条的覆盖（传 null）",
                src.contains("saveInstanceScopeOverride(msg.id, null)"));
    }

    // ── 五、messageId 链路完整 ──

    @Test
    public void messageIdFlowsIntoScope() {
        String src = read(CHAT + "ChatMessage.java");
        if (src.isEmpty()) return;
        // ChatMessage.id 应进 scope.messageId
        assertTrue("ChatMessage 应把 id 传给 ScopeKey.ofMessage",
                src.contains("ScopeKey.ofMessage(dialogId, scopeAgent, id)"));
        // withDialogId 应保留 messageId
        assertTrue("withDialogId 应保留 messageId",
                src.contains("ScopeKey.ofMessage(dialogId, scope.agentId, scope.messageId)"));
    }
}
