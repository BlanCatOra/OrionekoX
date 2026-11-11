package org.telegram.ox;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNull;
import static org.junit.Assert.assertTrue;

import org.json.JSONArray;
import org.json.JSONObject;
import org.junit.Test;
import org.telegram.ox.ui.skin.SkinMerger;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;

/**
 * 七层合并器（UI-14 / 架构决策 D5）。
 *
 * <p><b>为什么需要这个测试</b>：{@code SkinMerger} 是整套皮肤系统的核心——
 * 295 行，7 层合并顺序、null 撤销、数组替换、{@code $token} 晚绑定、
 * 循环引用保护全在这里。2026-11-12 审查发现它<b>零测试</b>。
 *
 * <p>合并器出错的表现不是崩溃，是「颜色不对」——最难查的那类 bug。
 * 2026-11-02 画廊实测就踩过一次：用 {@code resolveNode} 代替 {@code copy}
 * 做深拷贝，所有 {@code $token} 被当成「引用不存在」删掉，颜色全退化成兜底灰。
 *
 * <p>这个测试把 D5 的每条规则都钉住。
 */
public class OxSkinMergerTest {

    private static JSONObject json(String s) {
        try {
            return new JSONObject(s);
        } catch (Exception e) {
            throw new AssertionError("测试 JSON 写错了: " + s, e);
        }
    }

    private static String str(JSONObject o, String path) {
        String[] parts = path.split("\\.");
        Object node = o;
        for (int i = 0; i < parts.length; i++) {
            if (!(node instanceof JSONObject)) return null;
            node = ((JSONObject) node).opt(parts[i]);
        }
        return node instanceof String ? (String) node : null;
    }

    // ── 一、merge：深合并基本语义 ──

    @Test
    public void mergeOverridesScalar() {
        JSONObject base = json("{\"a\":\"base\",\"b\":\"keep\"}");
        JSONObject over = json("{\"a\":\"over\"}");
        JSONObject out = SkinMerger.merge(base, over);
        assertEquals("over", str(out, "a"));
        assertEquals("keep", str(out, "b"));
    }

    @Test
    public void mergeDeepMergesObjects() {
        JSONObject base = json("{\"c\":{\"x\":\"1\",\"y\":\"2\"}}");
        JSONObject over = json("{\"c\":{\"y\":\"9\"}}");
        JSONObject out = SkinMerger.merge(base, over);
        assertEquals("1", str(out, "c.x"));
        assertEquals("9", str(out, "c.y"));
    }

    @Test
    public void mergeReplacesArraysWholesale() {
        // D5：数组整体替换，不逐项合并
        JSONObject base = json("{\"a\":[1,2,3]}");
        JSONObject over = json("{\"a\":[9]}");
        JSONObject out = SkinMerger.merge(base, over);
        JSONArray arr = out.optJSONArray("a");
        assertEquals("数组应整体替换成 1 项", 1, arr.length());
        assertEquals(9, arr.optInt(0));
    }

    @Test
    public void explicitNullRevokesOverride() {
        // D5：显式 null = 撤销本层覆盖，回到下一层的值
        JSONObject base = json("{\"a\":\"fromBase\"}");
        JSONObject over = json("{\"a\":null}");
        JSONObject out = SkinMerger.merge(base, over);
        assertFalse("显式 null 应删掉这个键", out.has("a"));
    }

    @Test
    public void mergeDoesNotMutateInputs() {
        JSONObject base = json("{\"a\":\"base\"}");
        JSONObject over = json("{\"a\":\"over\"}");
        SkinMerger.merge(base, over);
        assertEquals("base 不该被改", "base", str(base, "a"));
        assertEquals("over 不该被改", "over", str(over, "a"));
    }

    @Test
    public void mergeHandlesNullInputs() {
        assertTrue("两个 null → 空对象",
                SkinMerger.merge(null, null).length() == 0);
        assertEquals("base null → 用 overlay", "x",
                str(SkinMerger.merge(null, json("{\"a\":\"x\"}")), "a"));
        assertEquals("overlay null → 用 base", "y",
                str(SkinMerger.merge(json("{\"a\":\"y\"}"), null), "a"));
    }

    @Test
    public void mergePreservesTokenReferences() {
        // 关键回归：merge 不能解析 $token，只能原样搬运
        JSONObject base = json("{\"bg\":\"$token.color.surface\"}");
        JSONObject over = json("{\"fg\":\"$token.color.text\"}");
        JSONObject out = SkinMerger.merge(base, over);
        assertEquals("$token 引用应原样保留", "$token.color.surface", str(out, "bg"));
        assertEquals("$token 引用应原样保留", "$token.color.text", str(out, "fg"));
    }

    // ── 二、mergeDocument：七层顺序 ──

    @Test
    public void mergeDocumentAppliesSevenLayersInOrder() {
        // 1 默认 → 2 basedOn → 3 overlays → 4 用户全局 → 5-7 作用域
        JSONObject defaults = json("{\"v\":\"L1\",\"only1\":\"a\"}");
        List<JSONObject> basedOn = Arrays.asList(
                json("{\"v\":\"L2a\"}"),
                json("{\"v\":\"L2b\"}"));
        List<JSONObject> overlays = Arrays.asList(json("{\"v\":\"L3\"}"));
        JSONObject userGlobal = json("{\"v\":\"L4\"}");
        List<JSONObject> scopeChain = Arrays.asList(
                json("{\"components\":{\"v\":\"L5\"}}"),
                json("{\"components\":{\"v\":\"L6\"}}"),
                json("{\"components\":{\"v\":\"L7\"}}"));

        JSONObject out = SkinMerger.mergeDocument(
                defaults, basedOn, overlays, userGlobal, scopeChain);

        // 作用域层包在 components 里，所以查 components.v
        assertEquals("最后一层胜", "L7", str(out, "components.v"));
        assertEquals("第 1 层独有的键应保留", "a", str(out, "only1"));
    }

    @Test
    public void mergeDocumentWithoutScopesStopsAtUserGlobal() {
        JSONObject out = SkinMerger.mergeDocument(
                json("{\"v\":\"L1\"}"), null, null,
                json("{\"v\":\"L4\"}"), null);
        assertEquals("没有作用域时用户全局胜", "L4", str(out, "v"));
    }

    @Test
    public void mergeDocumentHandlesAllNull() {
        JSONObject out = SkinMerger.mergeDocument(null, null, null, null, null);
        assertTrue("全 null 应得到空对象", out.length() == 0);
    }

    @Test
    public void mergeDocumentBasedOnOrderMatters() {
        // basedOn 链从根到叶，后面的覆盖前面的
        JSONObject out = SkinMerger.mergeDocument(
                json("{\"v\":\"root\"}"),
                Arrays.asList(json("{\"v\":\"mid\"}"), json("{\"v\":\"leaf\"}")),
                null, null, null);
        assertEquals("basedOn 链最后一个胜", "leaf", str(out, "v"));
    }

    // ── 三、lookupToken：点分路径 ──

    @Test
    public void lookupTokenFindsNestedValue() {
        JSONObject tokens = json("{\"color\":{\"surface\":\"#0A1228\"}}");
        assertEquals("#0A1228",
                SkinMerger.lookupToken(tokens, "color.surface"));
    }

    @Test
    public void lookupTokenReturnsNullForMissing() {
        JSONObject tokens = json("{\"color\":{\"surface\":\"#0A1228\"}}");
        assertNull("不存在的路径应返回 null",
                SkinMerger.lookupToken(tokens, "color.nope"));
        assertNull("不存在的顶级键应返回 null",
                SkinMerger.lookupToken(tokens, "nope.x"));
    }

    @Test
    public void lookupTokenHandlesDeepPath() {
        JSONObject tokens = json("{\"a\":{\"b\":{\"c\":{\"d\":\"deep\"}}}}");
        assertEquals("deep", SkinMerger.lookupToken(tokens, "a.b.c.d"));
    }

    @Test
    public void lookupTokenStopsAtNonObject() {
        // 路径中间遇到非对象应返回 null，不该崩
        JSONObject tokens = json("{\"a\":\"scalar\"}");
        assertNull("路径穿过标量应返回 null",
                SkinMerger.lookupToken(tokens, "a.b"));
    }

    // ── 四、resolveTokens：晚绑定 ──

    @Test
    public void resolveTokensReplacesReference() {
        JSONObject doc = json("{\"bg\":\"$token.color.surface\"}");
        JSONObject tokens = json("{\"color\":{\"surface\":\"#0A1228\"}}");
        JSONObject out = SkinMerger.resolveTokens(doc, tokens, true);
        assertEquals("#0A1228", str(out, "bg"));
    }

    @Test
    public void resolveTokensPicksLightOrDark() {
        JSONObject doc = json("{\"bg\":\"$token.c\"}");
        JSONObject tokens = json("{\"c\":{\"light\":\"#FFF\",\"dark\":\"#000\"}}");

        assertEquals("dark=true 应取 dark 分支", "#000",
                str(SkinMerger.resolveTokens(doc, tokens, true), "bg"));
        assertEquals("dark=false 应取 light 分支", "#FFF",
                str(SkinMerger.resolveTokens(doc, tokens, false), "bg"));
    }

    @Test
    public void resolveTokensFollowsChainedReferences() {
        // a → b → 实际值
        JSONObject doc = json("{\"bg\":\"$token.a\"}");
        JSONObject tokens = json("{\"a\":\"$token.b\",\"b\":\"#123456\"}");
        assertEquals("#123456",
                str(SkinMerger.resolveTokens(doc, tokens, true), "bg"));
    }

    @Test
    public void resolveTokensHandlesCircularReference() {
        // a → b → a，应被深度上限截断，不爆栈
        JSONObject doc = json("{\"bg\":\"$token.a\"}");
        JSONObject tokens = json("{\"a\":\"$token.b\",\"b\":\"$token.a\"}");
        JSONObject out = SkinMerger.resolveTokens(doc, tokens, true);
        // 不崩就是通过；值应为 null（引用解析失败）
        assertNull("循环引用应回落 null 而不是爆栈", str(out, "bg"));
    }

    @Test
    public void resolveTokensDropsMissingReference() {
        JSONObject doc = json("{\"bg\":\"$token.nope\"}");
        JSONObject tokens = json("{\"color\":{\"surface\":\"#0A1228\"}}");
        JSONObject out = SkinMerger.resolveTokens(doc, tokens, true);
        assertNull("引用不存在应回落 null", str(out, "bg"));
    }

    @Test
    public void resolveTokensLeavesPlainStringsAlone() {
        JSONObject doc = json("{\"bg\":\"#ABCDEF\",\"n\":\"16dp\"}");
        JSONObject tokens = json("{}");
        JSONObject out = SkinMerger.resolveTokens(doc, tokens, true);
        assertEquals("#ABCDEF", str(out, "bg"));
        assertEquals("16dp", str(out, "n"));
    }

    @Test
    public void resolveTokensWalksArrays() {
        JSONObject doc = json("{\"list\":[\"$token.c\",\"plain\"]}");
        JSONObject tokens = json("{\"c\":\"#111\"}");
        JSONObject out = SkinMerger.resolveTokens(doc, tokens, true);
        JSONArray arr = out.optJSONArray("list");
        assertEquals("#111", arr.optString(0));
        assertEquals("plain", arr.optString(1));
    }

    @Test
    public void resolveTokensWalksNestedObjects() {
        JSONObject doc = json("{\"a\":{\"b\":{\"c\":\"$token.c\"}}}");
        JSONObject tokens = json("{\"c\":\"#222\"}");
        JSONObject out = SkinMerger.resolveTokens(doc, tokens, true);
        assertEquals("#222", str(out, "a.b.c"));
    }

    // ── 五、keys：调试辅助 ──

    @Test
    public void keysReturnsAllKeys() {
        JSONObject o = json("{\"a\":1,\"b\":2,\"c\":3}");
        List<String> ks = SkinMerger.keys(o);
        assertEquals(3, ks.size());
        List<String> sorted = new ArrayList<>(ks);
        java.util.Collections.sort(sorted);
        assertEquals(Arrays.asList("a", "b", "c"), sorted);
    }

    @Test
    public void keysReturnsEmptyForEmptyObject() {
        assertTrue(SkinMerger.keys(new JSONObject()).isEmpty());
    }
}
