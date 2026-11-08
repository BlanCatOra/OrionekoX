package org.telegram.ox.ui.skin;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertNotEquals;
import static org.junit.Assert.assertTrue;

import org.json.JSONObject;
import org.junit.Before;
import org.junit.Test;

/**
 * SkinEngine 单测。
 *
 * <p>覆盖：令牌解析、组件覆盖、状态覆盖、作用域、缓存、深浅切换。
 *
 * <p>注意：SkinEngine 是静态单例，每个测试前要重设文档。
 */
public class SkinEngineTest {

    @Before
    public void reset() {
        SkinEngine.invalidateCache();
    }

    /**
     * 设一个最小文档。
     *
     * <p>真实皮肤结构是 {@code tokens.color.bg}，不是 {@code tokens.background}。
     * 这里把传入的颜色键放进 color 子对象。
     */
    private void setDoc(String colorJson) {
        try {
            JSONObject root = new JSONObject();
            JSONObject tokens = new JSONObject();
            tokens.put("color", new JSONObject(colorJson));
            root.put("tokens", tokens);
            SkinDocument doc = SkinDocument.fromJson(root);
            SkinEngine.setDocument(doc, doc.tokens, false);
        } catch (Exception e) {
            throw new RuntimeException(e);
        }
    }

    // ══════════════════════════════════════════════════════
    // 1. 基础令牌
    // ══════════════════════════════════════════════════════

    @Test
    public void token_readBack() {
        setDoc("{\"bg\":\"#F6F2E9\",\"text\":\"#0A251F\"}");
        ResolvedStyle s = SkinEngine.resolve("page", null,
                SkinEngine.STATE_DEFAULT, null);
        assertNotNull(s);
        assertEquals(0xFFF6F2E9, s.color("background", 0));
        assertEquals(0xFF0A251F, s.color("foreground", 0));
    }

    @Test
    public void missingToken_usesFallback() {
        setDoc("{\"bg\":\"#F6F2E9\"}");
        ResolvedStyle s = SkinEngine.resolve("page", null,
                SkinEngine.STATE_DEFAULT, null);
        assertEquals("缺失的令牌要用 fallback",
                0xFF123456, s.color("nonexistent", 0xFF123456));
    }

    @Test
    public void emptyDoc_usesFallback() {
        setDoc("{}");
        ResolvedStyle s = SkinEngine.resolve("page", null,
                SkinEngine.STATE_DEFAULT, null);
        assertEquals(0xFFABCDEF, s.color("anything", 0xFFABCDEF));
    }

    @Test
    public void hexWithAlpha_parsed() {
        setDoc("{\"overlay\":\"#80FF0000\"}");
        ResolvedStyle s = SkinEngine.resolve("page", null,
                SkinEngine.STATE_DEFAULT, null);
        assertEquals(0x80FF0000, s.color("overlay", 0));
    }

    @Test
    public void invalidHex_usesFallback() {
        setDoc("{\"bad\":\"not-a-color\"}");
        ResolvedStyle s = SkinEngine.resolve("page", null,
                SkinEngine.STATE_DEFAULT, null);
        assertEquals("非法颜色要用 fallback", 0xFF999999,
                s.color("bad", 0xFF999999));
    }

    // ══════════════════════════════════════════════════════
    // 2. 组件覆盖
    // ══════════════════════════════════════════════════════

    @Test
    public void componentOverride_applied() {
        try {
            JSONObject root = new JSONObject();
            JSONObject tk = new JSONObject();
            tk.put("color", new JSONObject("{\"accent\":\"#C8EF6A\"}"));
            root.put("tokens", tk);
            JSONObject comps = new JSONObject();
            comps.put("button.primary", new JSONObject("{\"accent\":\"#FF0000\"}"));
            root.put("components", comps);
            SkinDocument doc = SkinDocument.fromJson(root);
            SkinEngine.setDocument(doc, doc.tokens, false);

            ResolvedStyle page = SkinEngine.resolve("page", null,
                    SkinEngine.STATE_DEFAULT, null);
            assertEquals("页面用全局令牌", 0xFFC8EF6A, page.color("accent", 0));

            ResolvedStyle btn = SkinEngine.resolve("button.primary", null,
                    SkinEngine.STATE_DEFAULT, null);
            assertEquals("组件覆盖生效", 0xFFFF0000, btn.color("accent", 0));
        } catch (Exception e) {
            throw new RuntimeException(e);
        }
    }

    @Test
    public void componentWithoutOverride_inheritsGlobal() {
        try {
            JSONObject root = new JSONObject();
            JSONObject tk = new JSONObject();
            tk.put("color", new JSONObject("{\"accent\":\"#C8EF6A\"}"));
            root.put("tokens", tk);
            SkinDocument doc = SkinDocument.fromJson(root);
            SkinEngine.setDocument(doc, doc.tokens, false);

            ResolvedStyle s = SkinEngine.resolve("some.unknown", null,
                    SkinEngine.STATE_DEFAULT, null);
            assertEquals("没覆盖的组件继承全局", 0xFFC8EF6A, s.color("accent", 0));
        } catch (Exception e) {
            throw new RuntimeException(e);
        }
    }

    // ══════════════════════════════════════════════════════
    // 3. 状态
    // ══════════════════════════════════════════════════════

    @Test
    public void pressedState_differentFromDefault() {
        try {
            JSONObject root = new JSONObject();
            JSONObject tk = new JSONObject();
            tk.put("color", new JSONObject("{\"accent\":\"#C8EF6A\"}"));
            root.put("tokens", tk);
            JSONObject comps = new JSONObject();
            JSONObject btn = new JSONObject();
            btn.put("accent", "#C8EF6A");
            // states 是嵌套对象：states.pressed.accent
            JSONObject states = new JSONObject();
            states.put("pressed", new JSONObject("{\"accent\":\"#A0C050\"}"));
            btn.put("states", states);
            comps.put("button.primary", btn);
            root.put("components", comps);
            SkinDocument doc = SkinDocument.fromJson(root);
            SkinEngine.setDocument(doc, doc.tokens, false);

            ResolvedStyle normal = SkinEngine.resolve("button.primary", null,
                    SkinEngine.STATE_DEFAULT, null);
            ResolvedStyle pressed = SkinEngine.resolve("button.primary", null,
                    SkinEngine.STATE_PRESSED, null);
            assertNotEquals("按下态要跟默认态不同",
                    normal.color("accent", 0), pressed.color("accent", 0));
        } catch (Exception e) {
            throw new RuntimeException(e);
        }
    }

    // ══════════════════════════════════════════════════════
    // 4. 缓存
    // ══════════════════════════════════════════════════════

    @Test
    public void cache_returnsSameInstance() {
        setDoc("{\"bg\":\"#F6F2E9\"}");
        ResolvedStyle a = SkinEngine.resolve("page", null,
                SkinEngine.STATE_DEFAULT, null);
        ResolvedStyle b = SkinEngine.resolve("page", null,
                SkinEngine.STATE_DEFAULT, null);
        assertTrue("同参数应命中缓存", a == b);
    }

    @Test
    public void cache_clearedOnSetDocument() {
        setDoc("{\"bg\":\"#F6F2E9\"}");
        ResolvedStyle a = SkinEngine.resolve("page", null,
                SkinEngine.STATE_DEFAULT, null);
        setDoc("{\"bg\":\"#000000\"}");
        ResolvedStyle b = SkinEngine.resolve("page", null,
                SkinEngine.STATE_DEFAULT, null);
        assertNotEquals("换文档后要重算",
                a.color("background", 0), b.color("background", 0));
    }

    @Test
    public void cache_bounded() {
        setDoc("{\"bg\":\"#F6F2E9\"}");
        // 塞 200 个不同的 componentId
        for (int i = 0; i < 200; i++) {
            SkinEngine.resolve("comp" + i, null, SkinEngine.STATE_DEFAULT, null);
        }
        assertTrue("缓存要有上限（LRU 128）", SkinEngine.cacheSize() <= 128);
    }

    @Test
    public void invalidateCache_works() {
        setDoc("{\"bg\":\"#F6F2E9\"}");
        SkinEngine.resolve("page", null, SkinEngine.STATE_DEFAULT, null);
        assertTrue(SkinEngine.cacheSize() > 0);
        SkinEngine.invalidateCache();
        assertEquals(0, SkinEngine.cacheSize());
    }

    // ══════════════════════════════════════════════════════
    // 5. 深浅
    // ══════════════════════════════════════════════════════

    @Test
    public void darkFlag_readBack() {
        try {
            JSONObject root = new JSONObject();
            root.put("tokens", new JSONObject("{\"background\":\"#000000\"}"));
            SkinDocument doc = SkinDocument.fromJson(root);
            SkinEngine.setDocument(doc, doc.tokens, true);
            assertTrue("深色标志要能读回", SkinEngine.isDark());
        } catch (Exception e) {
            throw new RuntimeException(e);
        }
    }

    @Test
    public void lightFlag_readBack() {
        setDoc("{\"bg\":\"#FFFFFF\"}");
        assertTrue("浅色标志要能读回", !SkinEngine.isDark());
    }

    // ══════════════════════════════════════════════════════
    // 6. 监听器
    // ══════════════════════════════════════════════════════

    @Test
    public void listener_notifiedOnSetDocument() {
        final int[] count = {0};
        SkinEngine.SkinListener l = rev -> count[0]++;
        SkinEngine.addListener(l);
        try {
            setDoc("{\"bg\":\"#F6F2E9\"}");
            assertTrue("换文档要通知监听器", count[0] > 0);
        } finally {
            SkinEngine.removeListener(l);
        }
    }

    @Test
    public void listener_removed() {
        final int[] count = {0};
        SkinEngine.SkinListener l = rev -> count[0]++;
        SkinEngine.addListener(l);
        SkinEngine.removeListener(l);
        int before = count[0];
        setDoc("{\"bg\":\"#000000\"}");
        assertEquals("移除后不该再收到通知", before, count[0]);
    }

    // ══════════════════════════════════════════════════════
    // 7. 文档
    // ══════════════════════════════════════════════════════

    @Test
    public void document_fromNull_isEmpty() {
        SkinDocument d = SkinDocument.fromJson(null);
        assertNotNull(d);
        assertNotNull(d.tokens);
        assertEquals(0, d.tokens.length());
    }

    @Test
    public void document_copy_isIndependent() {
        try {
            JSONObject root = new JSONObject();
            JSONObject tokens = new JSONObject();
            tokens.put("color", new JSONObject("{\"accent\":\"#C8EF6A\"}"));
            root.put("tokens", tokens);
            JSONObject comps = new JSONObject();
            comps.put("x", new JSONObject("{\"a\":1}"));
            root.put("components", comps);
            SkinDocument d = SkinDocument.fromJson(root);

            SkinDocument c = d.copy();
            // 改拷贝的 components，原文档不该变
            c.components.put("y", new JSONObject("{\"b\":2}"));
            assertEquals("拷贝改组件不能影响原文档", 1, d.components.length());
            assertEquals("拷贝自己有新组件", 2, c.components.length());
        } catch (Exception e) {
            throw new RuntimeException(e);
        }
    }
}
