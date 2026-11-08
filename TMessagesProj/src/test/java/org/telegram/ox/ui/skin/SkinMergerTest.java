package org.telegram.ox.ui.skin;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertNull;
import static org.junit.Assert.assertTrue;

import org.json.JSONArray;
import org.json.JSONObject;
import org.junit.Test;

/**
 * {@link SkinMerger} 的单测。架构决策 D5 每条规则至少一个正例一个反例。
 */
public class SkinMergerTest {

    // ---------- 规则 1：对象逐键深合并 ----------

    @Test
    public void deepMerge_keepsUnrelatedKeys() throws Exception {
        JSONObject base = new JSONObject("{\"a\":{\"x\":1,\"y\":2},\"b\":3}");
        JSONObject over = new JSONObject("{\"a\":{\"y\":9}}");
        JSONObject out = SkinMerger.merge(base, over);

        assertEquals(1, out.getJSONObject("a").getInt("x"));   // 没被覆盖的保留
        assertEquals(9, out.getJSONObject("a").getInt("y"));   // 被覆盖的更新
        assertEquals(3, out.getInt("b"));                       // 顶层没动
    }

    @Test
    public void deepMerge_doesNotMutateInputs() throws Exception {
        JSONObject base = new JSONObject("{\"a\":1}");
        JSONObject over = new JSONObject("{\"a\":2}");
        SkinMerger.merge(base, over);

        assertEquals(1, base.getInt("a"));
        assertEquals(2, over.getInt("a"));
    }

    // ---------- 规则 2：数组整体替换 ----------

    @Test
    public void arrayIsReplacedNotMerged() throws Exception {
        JSONObject base = new JSONObject("{\"list\":[1,2,3]}");
        JSONObject over = new JSONObject("{\"list\":[9]}");
        JSONObject out = SkinMerger.merge(base, over);

        JSONArray arr = out.getJSONArray("list");
        assertEquals(1, arr.length());
        assertEquals(9, arr.getInt(0));
    }

    @Test
    public void arrayNotPresentInOverlay_keepsBaseArray() throws Exception {
        JSONObject base = new JSONObject("{\"list\":[1,2,3]}");
        JSONObject over = new JSONObject("{\"other\":1}");
        JSONObject out = SkinMerger.merge(base, over);

        assertEquals(3, out.getJSONArray("list").length());
    }

    // ---------- 规则 3：字段缺失 = 继承 ----------

    @Test
    public void missingField_inheritsFromBase() throws Exception {
        JSONObject base = new JSONObject("{\"a\":1,\"b\":2}");
        JSONObject over = new JSONObject("{\"b\":9}");
        JSONObject out = SkinMerger.merge(base, over);

        assertEquals(1, out.getInt("a"));
    }

    @Test
    public void missingField_baseAbsent_isJustAbsent() throws Exception {
        JSONObject base = new JSONObject("{}");
        JSONObject over = new JSONObject("{\"b\":9}");
        JSONObject out = SkinMerger.merge(base, over);

        assertFalse(out.has("a"));
        assertTrue(out.has("b"));
    }

    // ---------- 规则 4：显式 null = 撤销本层覆盖 ----------

    @Test
    public void explicitNull_revokesOverlay() throws Exception {
        JSONObject base = new JSONObject("{\"a\":1,\"b\":2}");
        JSONObject over = new JSONObject("{\"a\":null}");
        JSONObject out = SkinMerger.merge(base, over);

        // null 撤销本层，回到下一层（这里没有下一层，所以键消失）
        assertFalse(out.has("a"));
        assertTrue(out.has("b"));
    }

    @Test
    public void explicitNull_onMissingKey_isNoop() throws Exception {
        JSONObject base = new JSONObject("{\"b\":2}");
        JSONObject over = new JSONObject("{\"a\":null}");
        JSONObject out = SkinMerger.merge(base, over);

        assertFalse(out.has("a"));
        assertEquals(2, out.getInt("b"));
    }

    // ---------- 规则 5：$token 晚绑定 ----------

    @Test
    public void tokenResolvedAfterMerge() throws Exception {
        JSONObject tokens = new JSONObject("{\"color\":{\"accent\":\"#C8EF6A\"}}");
        JSONObject doc = new JSONObject("{\"bg\":\"$token.color.accent\"}");

        JSONObject out = SkinMerger.resolveTokens(doc, tokens, false);
        assertEquals("#C8EF6A", out.getString("bg"));
    }

    @Test
    public void tokenChainResolves() throws Exception {
        JSONObject tokens = new JSONObject(
                "{\"a\":\"$token.b\",\"b\":\"$token.c\",\"c\":\"#112233\"}");
        JSONObject doc = new JSONObject("{\"x\":\"$token.a\"}");

        JSONObject out = SkinMerger.resolveTokens(doc, tokens, false);
        assertEquals("#112233", out.getString("x"));
    }

    @Test
    public void missingToken_dropsKey_doesNotCrash() throws Exception {
        JSONObject tokens = new JSONObject("{}");
        JSONObject doc = new JSONObject("{\"x\":\"$token.nope\",\"y\":1}");

        JSONObject out = SkinMerger.resolveTokens(doc, tokens, false);
        assertFalse(out.has("x"));
        assertEquals(1, out.getInt("y"));
    }

    @Test
    public void circularTokenRef_doesNotStackOverflow() throws Exception {
        JSONObject tokens = new JSONObject(
                "{\"a\":\"$token.b\",\"b\":\"$token.a\"}");
        JSONObject doc = new JSONObject("{\"x\":\"$token.a\",\"y\":1}");

        JSONObject out = SkinMerger.resolveTokens(doc, tokens, false);
        // 循环引用被深度上限挡住，键被丢掉，不崩
        assertFalse(out.has("x"));
        assertEquals(1, out.getInt("y"));
    }

    // ---------- 规则 6：{light, dark} 按模式选 ----------

    @Test
    public void lightDarkPicksLight() throws Exception {
        JSONObject tokens = new JSONObject("{}");
        JSONObject doc = new JSONObject("{\"bg\":{\"light\":\"#FFF\",\"dark\":\"#000\"}}");

        JSONObject out = SkinMerger.resolveTokens(doc, tokens, false);
        assertEquals("#FFF", out.getString("bg"));
    }

    @Test
    public void lightDarkPicksDark() throws Exception {
        JSONObject tokens = new JSONObject("{}");
        JSONObject doc = new JSONObject("{\"bg\":{\"light\":\"#FFF\",\"dark\":\"#000\"}}");

        JSONObject out = SkinMerger.resolveTokens(doc, tokens, true);
        assertEquals("#000", out.getString("bg"));
    }

    @Test
    public void lightDarkWithTokenInside() throws Exception {
        JSONObject tokens = new JSONObject("{\"color\":{\"w\":\"#FFFFFF\",\"b\":\"#000000\"}}");
        JSONObject doc = new JSONObject(
                "{\"bg\":{\"light\":\"$token.color.w\",\"dark\":\"$token.color.b\"}}");

        assertEquals("#FFFFFF", SkinMerger.resolveTokens(doc, tokens, false).getString("bg"));
        assertEquals("#000000", SkinMerger.resolveTokens(doc, tokens, true).getString("bg"));
    }

    // ---------- 规则 7：七层顺序 ----------

    @Test
    public void sevenLayerOrder_laterWins() throws Exception {
        JSONObject defaults = new JSONObject("{\"v\":\"default\"}");
        JSONObject basedOn = new JSONObject("{\"v\":\"basedOn\"}");
        JSONObject overlay = new JSONObject("{\"v\":\"overlay\"}");
        JSONObject user = new JSONObject("{\"v\":\"user\"}");
        JSONObject dialog = new JSONObject("{\"v\":\"dialog\"}");
        JSONObject agent = new JSONObject("{\"v\":\"agent\"}");
        JSONObject instance = new JSONObject("{\"v\":\"instance\"}");

        java.util.List<JSONObject> basedOnList = new java.util.ArrayList<>();
        basedOnList.add(basedOn);
        java.util.List<JSONObject> overlayList = new java.util.ArrayList<>();
        overlayList.add(overlay);
        java.util.List<JSONObject> scopeChain = new java.util.ArrayList<>();
        scopeChain.add(dialog);
        scopeChain.add(agent);
        scopeChain.add(instance);

        JSONObject out = SkinMerger.mergeDocument(
                defaults, basedOnList, overlayList, user, scopeChain);

        assertEquals("instance", out.getString("v"));
    }

    @Test
    public void sevenLayerOrder_dropInstance_fallsBackToAgent() throws Exception {
        JSONObject defaults = new JSONObject("{\"v\":\"default\"}");
        JSONObject user = new JSONObject("{\"v\":\"user\"}");
        JSONObject dialog = new JSONObject("{\"v\":\"dialog\"}");
        JSONObject agent = new JSONObject("{\"v\":\"agent\"}");

        java.util.List<JSONObject> scopeChain = new java.util.ArrayList<>();
        scopeChain.add(dialog);
        scopeChain.add(agent);

        JSONObject out = SkinMerger.mergeDocument(
                defaults, null, null, user, scopeChain);

        assertEquals("agent", out.getString("v"));
    }

    @Test
    public void sevenLayerOrder_noScopes_fallsBackToUser() throws Exception {
        JSONObject defaults = new JSONObject("{\"v\":\"default\"}");
        JSONObject user = new JSONObject("{\"v\":\"user\"}");

        JSONObject out = SkinMerger.mergeDocument(defaults, null, null, user, null);

        assertEquals("user", out.getString("v"));
    }

    // ---------- token 查表 ----------

    @Test
    public void lookupToken_dottedPath() throws Exception {
        JSONObject tokens = new JSONObject("{\"color\":{\"accent\":\"#ABC\"}}");
        assertEquals("#ABC", SkinMerger.lookupToken(tokens, "color.accent"));
    }

    @Test
    public void lookupToken_missingReturnsNull() throws Exception {
        JSONObject tokens = new JSONObject("{\"color\":{}}");
        assertNull(SkinMerger.lookupToken(tokens, "color.nope"));
    }

    @Test
    public void lookupToken_nonObjectMidPathReturnsNull() throws Exception {
        JSONObject tokens = new JSONObject("{\"color\":\"#ABC\"}");
        assertNull(SkinMerger.lookupToken(tokens, "color.accent"));
    }

    // ---------- 空输入 ----------

    @Test
    public void merge_nullBase_returnsOverlayCopy() throws Exception {
        JSONObject over = new JSONObject("{\"a\":1}");
        JSONObject out = SkinMerger.merge(null, over);
        assertEquals(1, out.getInt("a"));
    }

    @Test
    public void merge_nullOverlay_returnsBaseCopy() throws Exception {
        JSONObject base = new JSONObject("{\"a\":1}");
        JSONObject out = SkinMerger.merge(base, null);
        assertEquals(1, out.getInt("a"));
    }

    @Test
    public void merge_bothNull_returnsEmpty() {
        JSONObject out = SkinMerger.merge(null, null);
        assertNotNull(out);
        assertEquals(0, out.length());
    }
}
