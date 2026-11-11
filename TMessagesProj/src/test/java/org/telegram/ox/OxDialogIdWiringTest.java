package org.telegram.ox;

import static org.junit.Assert.assertTrue;

import org.junit.Test;

import java.io.File;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;

/**
 * 会话 id 是否用真实值（UI-14）。
 *
 * <p><b>2026-11-12 发现</b>：{@code OxChatActivity} 里 {@code dialogId}
 * 硬编码成 {@code "perf-dialog"}，6 处。后果：
 *
 * <pre>
 *   ScopeKey.ofMessage("perf-dialog", agentId, messageId)
 *     → scopes.dialog 里查 "perf-dialog"
 *     → 真实会话 id 是 agent id（OxAgentStore 按 agent 存 chat.json）
 *     → 永远匹配不上
 *     → 七层合并链第 5 层（会话作用域）是死的
 * </pre>
 *
 * <p>同时 {@code ChatAdapter.dialogId} 只写不读——另一个死字段。
 *
 * <p>这个测试钉住：
 * <ol>
 *   <li>有 {@code dialogId()} helper，返回真实 agent id</li>
 *   <li>没有 agent 时回落到 "perf-dialog"（演示数据）</li>
 *   <li>{@code ScopeKey.ofAgent} 用 {@code dialogId()} 而不是硬编码</li>
 *   <li>硬编码只允许出现在 {@code msg()} 演示数据构造器里</li>
 * </ol>
 */
public class OxDialogIdWiringTest {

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

    private static int count(String haystack, String needle) {
        int n = 0;
        int i = 0;
        while ((i = haystack.indexOf(needle, i)) >= 0) {
            n++;
            i += needle.length();
        }
        return n;
    }

    // ── 一、dialogId() helper 存在 ──

    @Test
    public void hasDialogIdHelper() {
        String src = read(CHAT + "OxChatActivity.java");
        if (src.isEmpty()) return;
        assertTrue("OxChatActivity 应有 dialogId() helper",
                src.contains("private String dialogId()"));
    }

    @Test
    public void dialogIdUsesAgentId() {
        String src = read(CHAT + "OxChatActivity.java");
        if (src.isEmpty()) return;
        // helper 应读 currentAgent.id
        int start = src.indexOf("private String dialogId()");
        assertTrue("应有 dialogId 方法", start > 0);
        String body = src.substring(start, Math.min(start + 400, src.length()));
        assertTrue("dialogId 应读 currentAgent.id", body.contains("currentAgent.id"));
    }

    @Test
    public void dialogIdFallsBackToPerfDialog() {
        String src = read(CHAT + "OxChatActivity.java");
        if (src.isEmpty()) return;
        int start = src.indexOf("private String dialogId()");
        String body = src.substring(start, Math.min(start + 400, src.length()));
        assertTrue("没有 agent 时应回落到 perf-dialog（演示数据）",
                body.contains("\"perf-dialog\""));
    }

    // ── 二、ScopeKey 用真实 id ──

    @Test
    public void scopeKeyUsesDialogIdHelper() {
        String src = read(CHAT + "OxChatActivity.java");
        if (src.isEmpty()) return;
        // 所有 ofAgent 调用都应传 dialogId()
        int scoped = count(src, "ScopeKey.ofAgent(dialogId(), currentAgent.id)");
        int hardcoded = count(src, "ScopeKey.ofAgent(\"perf-dialog\", currentAgent.id)");
        assertTrue("ScopeKey.ofAgent 应至少有一处用 dialogId()，实际 " + scoped,
                scoped >= 1);
        assertTrue("ScopeKey.ofAgent 不该再硬编码 perf-dialog，实际 " + hardcoded,
                hardcoded == 0);
    }

    @Test
    public void adapterDialogIdUsesHelper() {
        String src = read(CHAT + "OxChatActivity.java");
        if (src.isEmpty()) return;
        assertTrue("setDialogId 应用 dialogId()",
                src.contains("setDialogId(dialogId())"));
        assertTrue("setDialogId 不该硬编码",
                !src.contains("setDialogId(\"perf-dialog\")"));
    }

    // ── 三、硬编码只允许在演示数据 ──

    @Test
    public void hardcodedOnlyInDemoBuilder() {
        String src = read(CHAT + "OxChatActivity.java");
        if (src.isEmpty()) return;
        // 去掉注释行再数，避免注释里的说明被算进去
        StringBuilder code = new StringBuilder();
        for (String line : src.split("\n")) {
            String t = line.trim();
            if (t.startsWith("//") || t.startsWith("*") || t.startsWith("/*")) continue;
            code.append(line).append('\n');
        }
        String codeOnly = code.toString();
        int n = count(codeOnly, "\"perf-dialog\"");
        // 允许 2 处，都有明确理由：
        //   1. dialogId() 的回落值（没有 agent 时）
        //   2. msg() 演示数据构造器（static，拿不到 currentAgent）
        assertTrue("代码里 \"perf-dialog\" 最多 2 处（dialogId 回落 + msg 演示数据），"
                        + "实际 " + n + " 处",
                n <= 2);
    }

    // ── 四、ChatAdapter.dialogId 不再是死字段 ──

    @Test
    public void chatAdapterDialogIdIsUsed() {
        String src = read(CHAT + "ChatAdapter.java");
        if (src.isEmpty()) return;
        // 字段声明 + setter 之外，至少还要有一处读
        int n = count(src, "dialogId");
        assertTrue("ChatAdapter.dialogId 应有读取点，不该只写不读（实际出现 "
                        + n + " 次）",
                n >= 3);
    }

    // ── 五、存储结构支撑「一个 agent 一个会话」 ──

    @Test
    public void agentStoreUsesOneChatPerAgent() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/OxAgentStore.java");
        if (src.isEmpty()) return;
        assertTrue("OxAgentStore 应把 chat 存在 agent 目录下（一个 agent 一个会话）",
                src.contains("chat.json"));
        assertTrue("应有 loadChat(String id)", src.contains("loadChat(String id)"));
    }
}
