package org.telegram.ox;

import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

import java.io.File;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;

/**
 * 作用域是否真的接进渲染路径（UI-14）。
 *
 * <p><b>2026-11-12 发现的死代码</b>：
 *
 * <pre>
 *   ChatMessage.of(entry, dialogId)
 *     → ScopeKey.ofMessage(dialogId, agentId, id)   算出了 scope
 *     → ChatMessage.scope  (public final)
 *     → ✗ 没人读
 *
 *   MessageRow 里 3 处 SkinEngine.resolve(..., null)   ← 第 4 个参数硬编码 null
 *     → 永远用 ScopeKey.GLOBAL
 *     → 七层合并链第 5-7 层在渲染路径上是死代码
 * </pre>
 *
 * <p>后果：用户给某个 agent 单独配色，界面上不会有任何变化。整条
 * {@code scopes.agent} 链路（写入 API、UI 选择器、合并逻辑）全部白做。
 *
 * <p>这个测试钉住接线：
 * <ol>
 *   <li>{@code ChatMessage} 确实算出了 scope</li>
 *   <li>{@code MessageRow} 确实把 scope 传进了 resolve</li>
 *   <li>没有新增的 {@code resolve(..., null)} 绕过作用域</li>
 * </ol>
 */
public class OxScopeWiringTest {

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

    // ── 一、ChatMessage 算出 scope ──

    @Test
    public void chatMessageComputesScope() {
        String src = read(CHAT + "ChatMessage.java");
        if (src.isEmpty()) return;
        assertTrue("ChatMessage 应用 ScopeKey.ofMessage 算作用域",
                src.contains("ScopeKey.ofMessage("));
        assertTrue("ChatMessage 应有 scope 字段",
                src.contains("public final ScopeKey scope"));
    }

    // ── 二、MessageRow 把 scope 接进 resolve ──

    @Test
    public void messageRowHasScopeHelper() {
        String src = read(CHAT + "MessageRow.java");
        if (src.isEmpty()) return;
        assertTrue("MessageRow 应有 scopeOf() helper（把 bound.scope 接进解析）",
                src.contains("private org.telegram.ox.ui.skin.ScopeKey scopeOf()"));
        assertTrue("scopeOf 应读 bound.scope",
                src.contains("bound == null ? null : bound.scope"));
    }

    @Test
    public void messageRowPageResolveUsesScope() {
        String src = read(CHAT + "MessageRow.java");
        if (src.isEmpty()) return;
        // page 组件的解析必须带 scope——正文底色靠它
        assertTrue("page 组件的 resolve 应传 scopeOf()",
                src.contains(
                    "SkinEngine.resolve(\"page\", null, SkinEngine.STATE_DEFAULT, scopeOf())"));
    }

    @Test
    public void messageRowAvatarResolveUsesScope() {
        String src = read(CHAT + "MessageRow.java");
        if (src.isEmpty()) return;
        assertTrue("avatar 组件的 resolve 应传 scopeOf()",
                src.contains(
                    "SkinEngine.resolve(\"avatar\", null, SkinEngine.STATE_DEFAULT, scopeOf())"));
    }

    // ── 三、没有新增的绕过 ──

    @Test
    public void noUnscopedPageResolveInMessageRow() {
        String src = read(CHAT + "MessageRow.java");
        if (src.isEmpty()) return;
        // 允许的例外：legibleOnCard 是 static 方法，拿不到 bound。
        // 除了它，不该再有 resolve("page", ..., null)。
        int unscoped = count(src,
                "SkinEngine.resolve(\"page\", null, SkinEngine.STATE_DEFAULT, null)");
        int scoped = count(src,
                "SkinEngine.resolve(\"page\", null, SkinEngine.STATE_DEFAULT, scopeOf())");
        assertTrue("page 的 resolve 应至少有一处带 scope，实际 " + scoped,
                scoped >= 1);
        assertTrue("不带 scope 的 page resolve 最多 1 处（legibleOnCard 是 static），"
                        + "实际 " + unscoped,
                unscoped <= 1);
    }

    @Test
    public void noUnscopedAvatarResolveInMessageRow() {
        String src = read(CHAT + "MessageRow.java");
        if (src.isEmpty()) return;
        int unscoped = count(src,
                "SkinEngine.resolve(\"avatar\", null, SkinEngine.STATE_DEFAULT, null)");
        assertTrue("avatar 的 resolve 不该有裸 null（头像形状/底色按作用域变），"
                        + "实际 " + unscoped + " 处",
                unscoped == 0);
    }

    // ── 四、SkinEngine 侧链路完整 ──

    @Test
    public void skinEngineConsumesScopeChain() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/ui/skin/SkinEngine.java");
        if (src.isEmpty()) return;
        assertTrue("SkinEngine 应调 doc.scopeChain(scope)",
                src.contains("doc.scopeChain(scope)"));
        assertTrue("SkinEngine 应把 scopeChain 传给 mergeDocument",
                src.contains("SkinMerger.mergeDocument("));
        assertTrue("resolve 应有 scope 参数",
                src.contains("@Nullable ScopeKey scope"));
    }

    @Test
    public void skinDocumentProvidesScopeChain() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/ui/skin/SkinDocument.java");
        if (src.isEmpty()) return;
        assertTrue("SkinDocument 应有 scopeChain 方法",
                src.contains("public List<JSONObject> scopeChain("));
        // 三层都要进链
        assertTrue("scopeChain 应含 dialogScope", src.contains("dialogScope(scope.dialogId)"));
        assertTrue("scopeChain 应含 agentScope", src.contains("agentScope(scope.agentId)"));
        assertTrue("scopeChain 应含 instanceScope", src.contains("instanceScope(scope.messageId)"));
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
}
