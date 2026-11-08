package org.telegram.ox.ui.skin;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertNull;
import static org.junit.Assert.assertTrue;

import org.json.JSONObject;
import org.junit.Test;

/** {@link SkinDocument} 和 {@link ScopeKey} 的单测。 */
public class SkinDocumentTest {

    @Test
    public void roundTripPreservesAllFields() throws Exception {
        SkinDocument d = new SkinDocument();
        d.target = SkinDocument.TARGET_TELEGRAM;
        d.meta = new JSONObject("{\"id\":\"test\",\"name\":\"测试\"}");
        d.tokens = new JSONObject("{\"color\":{\"bg\":\"#FFF\"}}");
        d.components = new JSONObject("{\"button.primary\":{\"height\":48}}");
        d.shell = new JSONObject("{\"nav\":{\"form\":\"bottom\"}}");
        d.terminal = new JSONObject("{\"fontSize\":14}");
        d.scopes = new JSONObject("{\"dialog\":{\"d1\":{}}}");
        d.instances = new JSONObject("{\"message\":{\"m1\":{}}}");
        d.extensions = new JSONObject("{\"kelivo\":{\"x\":1}}");

        SkinDocument back = SkinDocument.fromJson(d.toJson());

        assertEquals(SkinDocument.TARGET_TELEGRAM, back.target);
        assertEquals("test", back.id());
        assertEquals("测试", back.name());
        assertTrue(back.tokens.has("color"));
        assertTrue(back.components.has("button.primary"));
        assertTrue(back.shell.has("nav"));
        assertTrue(back.terminal.has("fontSize"));
        assertTrue(back.scopes.has("dialog"));
        assertTrue(back.instances.has("message"));
        assertTrue(back.extensions.has("kelivo"));
    }

    @Test
    public void fromNullGivesEmptyDocument() {
        SkinDocument d = SkinDocument.fromJson(null);
        assertNotNull(d);
        assertEquals(SkinDocument.SCHEMA_VERSION, d.schema);
        assertEquals(SkinDocument.TARGET_OXUI, d.target);
        assertEquals(0, d.tokens.length());
    }

    @Test
    public void unknownTargetFallsBackToOxui() throws Exception {
        SkinDocument d = SkinDocument.fromJson(new JSONObject("{\"target\":\"wechat\"}"));
        assertEquals(SkinDocument.TARGET_OXUI, d.target);
    }

    @Test
    public void basedOnAndOverlaysParsed() throws Exception {
        SkinDocument d = SkinDocument.fromJson(new JSONObject(
                "{\"meta\":{\"basedOn\":[\"base\",\"mid\"],\"overlays\":[\"dark\"]}}"));
        assertEquals(2, d.basedOn().size());
        assertEquals("base", d.basedOn().get(0));
        assertEquals(1, d.overlays().size());
    }

    @Test
    public void isDarkFromMeta() throws Exception {
        assertTrue(SkinDocument.fromJson(new JSONObject("{\"meta\":{\"mode\":\"dark\"}}")).isDark());
        assertFalse(SkinDocument.fromJson(new JSONObject("{\"meta\":{\"mode\":\"light\"}}")).isDark());
        assertFalse(SkinDocument.fromJson(new JSONObject("{}")).isDark());
    }

    @Test
    public void copyIsDeep() throws Exception {
        SkinDocument d = new SkinDocument();
        d.tokens = new JSONObject("{\"color\":{\"bg\":\"#FFF\"}}");
        SkinDocument c = d.copy();
        c.tokens.getJSONObject("color").put("bg", "#000");

        assertEquals("#FFF", d.tokens.getJSONObject("color").getString("bg"));
    }

    // ---------- 作用域 ----------

    @Test
    public void dialogScopeLookup() throws Exception {
        SkinDocument d = new SkinDocument();
        d.scopes = new JSONObject("{\"dialog\":{\"d1\":{\"components\":{\"x\":1}}}}");
        assertNotNull(d.dialogScope("d1"));
        assertNull(d.dialogScope("d2"));
        assertNull(d.dialogScope(null));
    }

    @Test
    public void agentScopeLookup() throws Exception {
        SkinDocument d = new SkinDocument();
        d.scopes = new JSONObject("{\"agent\":{\"a1\":{\"components\":{\"x\":1}}}}");
        assertNotNull(d.agentScope("a1"));
        assertNull(d.agentScope("a2"));
    }

    @Test
    public void instanceScopeLookup() throws Exception {
        SkinDocument d = new SkinDocument();
        d.instances = new JSONObject(
                "{\"message\":{\"m1\":{\"components\":{\"bubble.out\":{\"background\":\"#F00\"}}}}}");
        JSONObject s = d.instanceScope("m1");
        assertNotNull(s);
        assertTrue(s.has("bubble.out"));
        assertNull(d.instanceScope("m2"));
    }

    @Test
    public void scopeChainOrderIsDialogAgentInstance() throws Exception {
        SkinDocument d = new SkinDocument();
        d.scopes = new JSONObject(
                "{\"dialog\":{\"d1\":{\"a\":1}},\"agent\":{\"a1\":{\"b\":2}}}");
        d.instances = new JSONObject("{\"message\":{\"m1\":{\"components\":{\"c\":3}}}}");

        java.util.List<JSONObject> chain = d.scopeChain(
                ScopeKey.ofMessage("d1", "a1", "m1"));

        assertEquals(3, chain.size());
        assertTrue(chain.get(0).getJSONObject("components").has("a"));
        assertTrue(chain.get(1).getJSONObject("components").has("b"));
        assertTrue(chain.get(2).getJSONObject("components").has("c"));
    }

    @Test
    public void scopeChainSkipsMissingScopes() throws Exception {
        SkinDocument d = new SkinDocument();
        d.scopes = new JSONObject("{\"dialog\":{\"d1\":{\"a\":1}}}");

        java.util.List<JSONObject> chain = d.scopeChain(ScopeKey.ofMessage("d1", "nope", "nope"));
        assertEquals(1, chain.size());
    }

    @Test
    public void globalScopeGivesEmptyChain() {
        SkinDocument d = new SkinDocument();
        assertEquals(0, d.scopeChain(ScopeKey.GLOBAL).size());
        assertEquals(0, d.scopeChain(null).size());
    }

    // ---------- ScopeKey ----------

    @Test
    public void deriveMessageIdIsStable() {
        String a = ScopeKey.deriveMessageId("user", 1000L, "hello");
        String b = ScopeKey.deriveMessageId("user", 1000L, "hello");
        assertEquals(a, b);
    }

    @Test
    public void deriveMessageIdDiffersByRole() {
        String a = ScopeKey.deriveMessageId("user", 1000L, "hello");
        String b = ScopeKey.deriveMessageId("assistant", 1000L, "hello");
        assertFalse(a.equals(b));
    }

    @Test
    public void deriveMessageIdDiffersByTs() {
        String a = ScopeKey.deriveMessageId("user", 1000L, "hello");
        String b = ScopeKey.deriveMessageId("user", 2000L, "hello");
        assertFalse(a.equals(b));
    }

    @Test
    public void deriveMessageIdTruncatesContent() {
        StringBuilder sb = new StringBuilder();
        for (int i = 0; i < 200; i++) sb.append('x');
        String longContent = sb.toString();

        // 前 64 字相同，后面的差异不影响 id
        String a = ScopeKey.deriveMessageId("user", 1L, longContent);
        String b = ScopeKey.deriveMessageId("user", 1L, longContent + "DIFFERENT");
        assertEquals(a, b);
    }

    @Test
    public void deriveMessageIdHandlesNullContent() {
        assertNotNull(ScopeKey.deriveMessageId("user", 1L, null));
    }

    @Test
    public void scopeKeyEquality() {
        assertEquals(ScopeKey.ofMessage("d", "a", "m"), ScopeKey.ofMessage("d", "a", "m"));
        assertFalse(ScopeKey.ofMessage("d", "a", "m").equals(ScopeKey.ofMessage("d", "a", "m2")));
        assertEquals(ScopeKey.GLOBAL, ScopeKey.GLOBAL);
    }

    @Test
    public void cacheKeyDiffersPerScope() {
        assertFalse(ScopeKey.GLOBAL.cacheKey().equals(ScopeKey.ofDialog("d1").cacheKey()));
    }
}
