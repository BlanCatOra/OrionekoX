package org.telegram.ox;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertNull;
import static org.junit.Assert.assertTrue;

import org.json.JSONObject;
import org.junit.Test;
import org.telegram.ox.ui.skin.ScopeKey;
import org.telegram.ox.ui.skin.SkinDocument;

import java.util.List;

/**
 * 作用域写入（UI-14）。
 *
 * <p><b>为什么需要这个测试</b>：2026-11-12 审查发现 {@code SkinDocument}
 * <b>只有 getter 没有 setter</b>——七层合并链的第 5–7 层
 * （{@code scopes.dialog} / {@code scopes.agent} / {@code instances.message}）
 * 读取逻辑完整，但<b>没有任何代码能写进去</b>。
 *
 * <p>等于「能读不能写」：用户没法给单个会话或单个 agent 单独配色。
 * 这是 UI-14「所见皆 DIY」里唯一能补的实质缺口。
 *
 * <p>这个测试钉住写入侧的约定：
 * <ul>
 *   <li>写进去能读出来（往返一致）</li>
 *   <li>传 null / 空对象 = 删除这一层</li>
 *   <li>删空后不留空壳键（{@code {"dialog":{}}} 这种垃圾要清掉）</li>
 *   <li>三层互不干扰</li>
 *   <li>写作用域不影响其它层（tokens / components / shell）</li>
 * </ul>
 */
public class OxSkinScopeWriteTest {

    private static JSONObject json(String s) {
        try {
            return new JSONObject(s);
        } catch (Exception e) {
            throw new AssertionError("测试 JSON 写错了: " + s, e);
        }
    }

    // ── 一、会话作用域 ──

    @Test
    public void putDialogScopeRoundTrips() {
        SkinDocument d = new SkinDocument();
        d.putDialogScope("dlg1", json("{\"chat.bubble\":{\"bg\":\"#111\"}}"));

        JSONObject got = d.dialogScope("dlg1");
        assertNotNull("写进去应能读出来", got);
        assertEquals("#111",
                got.optJSONObject("chat.bubble").optString("bg"));
    }

    @Test
    public void putDialogScopeNullDeletes() {
        SkinDocument d = new SkinDocument();
        d.putDialogScope("dlg1", json("{\"a\":{\"b\":\"1\"}}"));
        assertNotNull(d.dialogScope("dlg1"));

        d.putDialogScope("dlg1", null);
        assertNull("传 null 应删掉这一层", d.dialogScope("dlg1"));
    }

    @Test
    public void putDialogScopeEmptyDeletes() {
        SkinDocument d = new SkinDocument();
        d.putDialogScope("dlg1", json("{\"a\":{\"b\":\"1\"}}"));
        d.putDialogScope("dlg1", new JSONObject());
        assertNull("传空对象应删掉这一层", d.dialogScope("dlg1"));
    }

    @Test
    public void putDialogScopeLeavesNoEmptyShell() {
        SkinDocument d = new SkinDocument();
        d.putDialogScope("dlg1", json("{\"a\":{\"b\":\"1\"}}"));
        d.putDialogScope("dlg1", null);
        // 删空后 scopes 里不该留 {"dialog":{}}
        assertFalse("删空后不该留空壳键",
                d.scopes.has("dialog"));
    }

    @Test
    public void putDialogScopeIgnoresEmptyId() {
        SkinDocument d = new SkinDocument();
        d.putDialogScope("", json("{\"a\":{\"b\":\"1\"}}"));
        d.putDialogScope(null, json("{\"a\":{\"b\":\"1\"}}"));
        assertTrue("空 id 应被忽略", d.scopes.length() == 0);
    }

    @Test
    public void putDialogScopeOverwritesSameId() {
        SkinDocument d = new SkinDocument();
        d.putDialogScope("dlg1", json("{\"a\":{\"b\":\"old\"}}"));
        d.putDialogScope("dlg1", json("{\"a\":{\"b\":\"new\"}}"));
        assertEquals("new",
                d.dialogScope("dlg1").optJSONObject("a").optString("b"));
    }

    @Test
    public void putDialogScopeKeepsOtherDialogs() {
        SkinDocument d = new SkinDocument();
        d.putDialogScope("dlg1", json("{\"a\":{\"b\":\"1\"}}"));
        d.putDialogScope("dlg2", json("{\"a\":{\"b\":\"2\"}}"));

        assertEquals("1", d.dialogScope("dlg1").optJSONObject("a").optString("b"));
        assertEquals("2", d.dialogScope("dlg2").optJSONObject("a").optString("b"));

        d.putDialogScope("dlg1", null);
        assertNull("删 dlg1 不该影响 dlg2 的存在", d.dialogScope("dlg1"));
        assertNotNull("dlg2 应还在", d.dialogScope("dlg2"));
    }

    // ── 二、agent 作用域 ──

    @Test
    public void putAgentScopeRoundTrips() {
        SkinDocument d = new SkinDocument();
        d.putAgentScope("ag1", json("{\"chat.avatar\":{\"shape\":\"circle\"}}"));
        assertEquals("circle",
                d.agentScope("ag1").optJSONObject("chat.avatar").optString("shape"));
    }

    @Test
    public void putAgentScopeNullDeletes() {
        SkinDocument d = new SkinDocument();
        d.putAgentScope("ag1", json("{\"a\":{\"b\":\"1\"}}"));
        d.putAgentScope("ag1", null);
        assertNull(d.agentScope("ag1"));
    }

    @Test
    public void dialogAndAgentScopesAreIndependent() {
        SkinDocument d = new SkinDocument();
        d.putDialogScope("x", json("{\"a\":{\"b\":\"dialog\"}}"));
        d.putAgentScope("x", json("{\"a\":{\"b\":\"agent\"}}"));

        // 同一个 id 在两个桶里，互不覆盖
        assertEquals("dialog",
                d.dialogScope("x").optJSONObject("a").optString("b"));
        assertEquals("agent",
                d.agentScope("x").optJSONObject("a").optString("b"));
    }

    // ── 三、实例（消息）作用域 ──

    @Test
    public void putInstanceScopeRoundTrips() {
        SkinDocument d = new SkinDocument();
        d.putInstanceScope("msg1", json("{\"chat.bubble\":{\"bg\":\"#222\"}}"));
        assertEquals("#222",
                d.instanceScope("msg1").optJSONObject("chat.bubble").optString("bg"));
    }

    @Test
    public void putInstanceScopeNullDeletes() {
        SkinDocument d = new SkinDocument();
        d.putInstanceScope("msg1", json("{\"a\":{\"b\":\"1\"}}"));
        d.putInstanceScope("msg1", null);
        assertNull(d.instanceScope("msg1"));
    }

    @Test
    public void instanceScopeGoesToInstancesNotScopes() {
        SkinDocument d = new SkinDocument();
        d.putInstanceScope("msg1", json("{\"a\":{\"b\":\"1\"}}"));
        // 实例覆盖存在 instances.message 下，不该污染 scopes
        assertFalse("实例覆盖不该写进 scopes", d.scopes.has("message"));
        assertTrue("实例覆盖应在 instances.message",
                d.instances.has("message"));
    }

    // ── 四、scopeIds 列举 ──

    @Test
    public void scopeIdsListsDialogIds() {
        SkinDocument d = new SkinDocument();
        d.putDialogScope("b", json("{\"a\":{\"x\":\"1\"}}"));
        d.putDialogScope("a", json("{\"a\":{\"x\":\"1\"}}"));

        List<String> ids = d.scopeIds("dialog");
        assertEquals("应列出 2 个", 2, ids.size());
        assertEquals("应排序", "a", ids.get(0));
        assertEquals("应排序", "b", ids.get(1));
    }

    @Test
    public void scopeIdsEmptyWhenNone() {
        assertTrue(new SkinDocument().scopeIds("dialog").isEmpty());
        assertTrue(new SkinDocument().scopeIds("agent").isEmpty());
        assertTrue(new SkinDocument().scopeIds("message").isEmpty());
    }

    @Test
    public void scopeIdsForMessageReadsInstances() {
        SkinDocument d = new SkinDocument();
        d.putInstanceScope("m1", json("{\"a\":{\"x\":\"1\"}}"));
        List<String> ids = d.scopeIds("message");
        assertEquals(1, ids.size());
        assertEquals("m1", ids.get(0));
    }

    // ── 五、不影响其它层 ──

    @Test
    public void writingScopesDoesNotTouchTokens() {
        SkinDocument d = new SkinDocument();
        d.tokens = json("{\"color\":{\"surface\":\"#0A1228\"}}");
        d.putDialogScope("dlg1", json("{\"a\":{\"b\":\"1\"}}"));
        assertEquals("tokens 不该被动", "#0A1228",
                d.tokens.optJSONObject("color").optString("surface"));
    }

    @Test
    public void writingScopesDoesNotTouchComponents() {
        SkinDocument d = new SkinDocument();
        d.components = json("{\"chat.bubble\":{\"bg\":\"#FFF\"}}");
        d.putAgentScope("ag1", json("{\"a\":{\"b\":\"1\"}}"));
        assertEquals("components 不该被动", "#FFF",
                d.components.optJSONObject("chat.bubble").optString("bg"));
    }

    // ── 六、与 scopeChain 联动 ──

    @Test
    public void writtenScopesAppearInScopeChain() {
        SkinDocument d = new SkinDocument();
        d.putDialogScope("dlg1", json("{\"a\":{\"b\":\"dialog\"}}"));
        d.putAgentScope("ag1", json("{\"a\":{\"b\":\"agent\"}}"));
        d.putInstanceScope("msg1", json("{\"a\":{\"b\":\"instance\"}}"));

        List<JSONObject> chain = d.scopeChain(
                ScopeKey.ofMessage("dlg1", "ag1", "msg1"));

        assertEquals("三层都应进链", 3, chain.size());
        // 每层都包在 components 里
        assertEquals("dialog",
                chain.get(0).optJSONObject("components")
                        .optJSONObject("a").optString("b"));
        assertEquals("agent",
                chain.get(1).optJSONObject("components")
                        .optJSONObject("a").optString("b"));
        assertEquals("instance",
                chain.get(2).optJSONObject("components")
                        .optJSONObject("a").optString("b"));
    }

    @Test
    public void deletedScopeLeavesChain() {
        SkinDocument d = new SkinDocument();
        d.putDialogScope("dlg1", json("{\"a\":{\"b\":\"1\"}}"));
        d.putAgentScope("ag1", json("{\"a\":{\"b\":\"2\"}}"));

        assertEquals("两层在链里", 2,
                d.scopeChain(ScopeKey.ofAgent("dlg1", "ag1")).size());

        d.putDialogScope("dlg1", null);
        assertEquals("删掉会话层后只剩 agent 层", 1,
                d.scopeChain(ScopeKey.ofAgent("dlg1", "ag1")).size());
    }

    @Test
    public void globalScopeHasEmptyChain() {
        SkinDocument d = new SkinDocument();
        d.putDialogScope("dlg1", json("{\"a\":{\"b\":\"1\"}}"));
        assertTrue("全局作用域不该吃任何覆盖",
                d.scopeChain(ScopeKey.GLOBAL).isEmpty());
    }

    // ── 七、序列化往返 ──

    @Test
    public void scopesSurviveJsonRoundTrip() {
        SkinDocument d = new SkinDocument();
        d.putDialogScope("dlg1", json("{\"a\":{\"b\":\"1\"}}"));
        d.putAgentScope("ag1", json("{\"c\":{\"d\":\"2\"}}"));

        // toJson → fromJson 后作用域还在
        SkinDocument back = SkinDocument.fromJson(d.toJson());
        assertNotNull("会话作用域应能往返", back.dialogScope("dlg1"));
        assertNotNull("agent 作用域应能往返", back.agentScope("ag1"));
        assertEquals("1",
                back.dialogScope("dlg1").optJSONObject("a").optString("b"));
    }

    @Test
    public void instanceScopesSurviveJsonRoundTrip() {
        SkinDocument d = new SkinDocument();
        d.putInstanceScope("m1", json("{\"a\":{\"b\":\"x\"}}"));

        SkinDocument back = SkinDocument.fromJson(d.toJson());
        assertNotNull("实例覆盖应能往返", back.instanceScope("m1"));
    }

    // ── 八、copy 保留作用域 ──

    @Test
    public void copyPreservesScopes() {
        SkinDocument d = new SkinDocument();
        d.putDialogScope("dlg1", json("{\"a\":{\"b\":\"1\"}}"));

        SkinDocument c = d.copy();
        assertNotNull("copy 应保留作用域", c.dialogScope("dlg1"));

        // 改副本不该影响原件
        c.putDialogScope("dlg1", json("{\"a\":{\"b\":\"changed\"}}"));
        assertEquals("改副本不该影响原件", "1",
                d.dialogScope("dlg1").optJSONObject("a").optString("b"));
    }
}
