package org.telegram.ox.memory;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

/**
 * P1-4：L2 / L3 读写。
 *
 * <p>验收：单测覆盖 L3 超限淘汰。
 *
 * <p>纯 JVM 跑不了真 SQLite，这里测：
 * <ul>
 *   <li>预算常量（20 条 / 2000 token）</li>
 *   <li>token 估算</li>
 *   <li>淘汰顺序（重要度低先走）</li>
 *   <li>源码级：CRUD 方法齐全、带 provenance / status</li>
 * </ul>
 */
public class OxNotePromotedStoreTest {

    // ── 1. L3 预算常量 ──

    @Test
    public void l3BudgetIs20Entries() {
        // P1-4 明确：超过 20 条淘汰。
        assertEquals("L3 最多 20 条", 20, OxPromotedStore.MAX_ENTRIES);
    }

    @Test
    public void l3BudgetIs2000Tokens() {
        // P1-4 明确：超过 2k token 淘汰。
        assertEquals("L3 最多 2000 token", 2000, OxPromotedStore.MAX_TOKENS);
    }

    // ── 2. token 估算 ──

    @Test
    public void estimateTokensForChinese() {
        // 中文按 1 字 ≈ 1 token。
        assertEquals("5 个汉字 ≈ 5 token", 5,
                OxPromotedStore.estimateTokens("你好世界啊"));
    }

    @Test
    public void estimateTokensForEnglish() {
        // 英文按 4 字符 ≈ 1 token。
        assertEquals("8 字符 ≈ 2 token", 2,
                OxPromotedStore.estimateTokens("abcdefgh"));
        assertEquals("4 字符 ≈ 1 token", 1,
                OxPromotedStore.estimateTokens("abcd"));
    }

    @Test
    public void estimateTokensForMixed() {
        // 混排：中文按字 + 英文按 4 字符。
        int t = OxPromotedStore.estimateTokens("你好 world");
        // 2 汉字 + " world"（6 字符）→ 2 + 2 = 4
        assertTrue("混排应在 3-5 之间，实际 " + t, t >= 3 && t <= 5);
    }

    @Test
    public void estimateTokensHandlesEmpty() {
        assertEquals("null 应是 0", 0, OxPromotedStore.estimateTokens(null));
        assertEquals("空串应是 0", 0, OxPromotedStore.estimateTokens(""));
    }

    @Test
    public void estimateTokensIsMonotonic() {
        // 更长文本 token 不该更少。
        int a = OxPromotedStore.estimateTokens("短");
        int b = OxPromotedStore.estimateTokens("这是一段更长的文本内容");
        assertTrue("更长应 token 更多", b > a);
    }

    // ── 3. 淘汰顺序（重要度低先走）──

    @Test
    public void evictionOrderIsByImportanceAscending() {
        // P1-4：按重要度淘汰，低的先走。
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/memory/OxPromotedStore.java");
        assertTrue("淘汰应按 importance ASC 排序",
                src.contains("importance ASC, promoted_at ASC"));
    }

    @Test
    public void evictionTieBreaksByPromotedAt() {
        // 重要度相同时，先晋级的先走。
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/memory/OxPromotedStore.java");
        assertTrue("应有 promoted_at 作为次级排序",
                src.contains("promoted_at ASC"));
    }

    @Test
    public void enforceBudgetChecksBothLimits() {
        // 两条规则都要检查。
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/memory/OxPromotedStore.java");
        int at = src.indexOf("public static int enforceBudget(");
        assertTrue("应有 enforceBudget", at > 0);
        String body = src.substring(at, Math.min(at + 900, src.length()));
        assertTrue("应检查条数", body.contains("count(agentId) > MAX_ENTRIES"));
        assertTrue("应检查 token", body.contains("totalTokens(agentId) > MAX_TOKENS"));
        assertTrue("应循环淘汰", body.contains("evictLowest"));
    }

    @Test
    public void promoteTriggersBudgetCheck() {
        // 晋级后自动做预算校验。
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/memory/OxPromotedStore.java");
        int at = src.indexOf("public static long promote(");
        String body = src.substring(at, Math.min(at + 900, src.length()));
        assertTrue("晋级后应调 enforceBudget", body.contains("enforceBudget(note.agentId)"));
    }

    @Test
    public void isOverBudgetChecksBoth() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/memory/OxPromotedStore.java");
        int at = src.indexOf("public static boolean isOverBudget(");
        String body = src.substring(at, Math.min(at + 300, src.length()));
        assertTrue("应检查条数", body.contains("count(agentId) > MAX_ENTRIES"));
        assertTrue("应检查 token", body.contains("totalTokens(agentId) > MAX_TOKENS"));
    }

    // ── 4. L2 CRUD ──

    @Test
    public void noteStoreHasCrud() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/memory/OxNoteStore.java");
        assertTrue("应有 insert", src.contains("public static long insert("));
        assertTrue("应有 findById", src.contains("public static Note findById("));
        assertTrue("应有 findByPublicId", src.contains("public static Note findByPublicId("));
        assertTrue("应有 listActive", src.contains("public static List<Note> listActive("));
        assertTrue("应有 update", src.contains("public static int update("));
        assertTrue("应有 delete", src.contains("public static int delete("));
    }

    @Test
    public void noteHasProvenanceAndStatus() {
        // P1-4 明确：带 provenance、status。
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/memory/OxNoteStore.java");
        assertTrue("Note 应有 provenance", src.contains("public String provenance"));
        assertTrue("Note 应有 status", src.contains("public String status"));
        assertTrue("应有 STATUS_ACTIVE", src.contains("STATUS_ACTIVE"));
        assertTrue("应有 STATUS_SUPERSEDED", src.contains("STATUS_SUPERSEDED"));
        assertTrue("应有 STATUS_ARCHIVED", src.contains("STATUS_ARCHIVED"));
    }

    @Test
    public void noteSupportsSupersede() {
        // 记忆修正：新笔记替代旧笔记。
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/memory/OxNoteStore.java");
        assertTrue("应有 supersede 方法", src.contains("public static int supersede("));
        assertTrue("应写 invalid_at", src.contains("v.put(\"invalid_at\""));
    }

    @Test
    public void noteTableNameIsCorrect() {
        assertEquals("L2 表名应是 ox_memory_notes", "ox_memory_notes",
                OxNoteStore.TABLE);
    }

    @Test
    public void promotedTableNameIsCorrect() {
        assertEquals("L3 表名应是 ox_promoted", "ox_promoted",
                OxPromotedStore.TABLE);
    }

    // ── 5. L3 晋级 / 撤下 ──

    @Test
    public void promotedStoreHasPromoteAndDemote() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/memory/OxPromotedStore.java");
        assertTrue("应有 promote", src.contains("public static long promote("));
        assertTrue("应有 demote", src.contains("public static int demote("));
        assertTrue("应有 remove", src.contains("public static int remove("));
        assertTrue("应有 clear", src.contains("public static int clear("));
    }

    @Test
    public void promoteCopiesImportance() {
        // 晋级时保留重要度——淘汰要靠它排序。
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/memory/OxPromotedStore.java");
        int at = src.indexOf("public static long promote(");
        String body = src.substring(at, Math.min(at + 700, src.length()));
        assertTrue("应写 importance", body.contains("v.put(\"importance\""));
        assertTrue("应写 tokens", body.contains("v.put(\"tokens\""));
    }

    // ── 6. JSON 数组解析 ──

    @Test
    public void parseArrayHandlesValidJson() {
        java.util.List<String> out = OxNoteStore.parseArray("[\"张三\",\"李四\"]");
        assertEquals("应解析出 2 个", 2, out.size());
        assertEquals("第一个是张三", "张三", out.get(0));
        assertEquals("第二个是李四", "李四", out.get(1));
    }

    @Test
    public void parseArrayHandlesInvalid() {
        assertTrue("null 返回空", OxNoteStore.parseArray(null).isEmpty());
        assertTrue("空串返回空", OxNoteStore.parseArray("").isEmpty());
        assertTrue("非法 JSON 返回空", OxNoteStore.parseArray("not json").isEmpty());
        assertTrue("空数组返回空", OxNoteStore.parseArray("[]").isEmpty());
    }

    // ── 7. 数据类序列化 ──

    @Test
    public void noteToJsonHasAllFields() {
        OxNoteStore.Note n = new OxNoteStore.Note();
        n.id = 1;
        n.agentId = "a";
        n.publicId = "p1";
        n.text = "内容";
        n.provenance = "chat";
        n.status = OxNoteStore.STATUS_ACTIVE;
        org.json.JSONObject o = n.toJson();
        assertNotNull("应有 JSON", o);
        assertEquals("id 应正确", 1, o.optLong("id"));
        assertEquals("provenance 应正确", "chat", o.optString("provenance"));
        assertEquals("status 应正确", "active", o.optString("status"));
    }

    @Test
    public void promotedToJsonHasAllFields() {
        OxPromotedStore.Promoted p = new OxPromotedStore.Promoted();
        p.id = 2;
        p.agentId = "a";
        p.publicId = "p2";
        p.text = "内容";
        p.importance = 0.9;
        p.tokens = 10;
        org.json.JSONObject o = p.toJson();
        assertNotNull("应有 JSON", o);
        assertEquals("id 应正确", 2, o.optLong("id"));
        assertEquals("importance 应正确", 0.9, o.optDouble("importance"), 1e-9);
        assertEquals("tokens 应正确", 10, o.optInt("tokens"));
    }

    private String read(String rel) {
        for (String base : new String[]{"", "../", "../../"}) {
            try {
                return new String(java.nio.file.Files.readAllBytes(
                        java.nio.file.Paths.get(base + rel)),
                        java.nio.charset.StandardCharsets.UTF_8);
            } catch (Throwable ignored) {
                // 试下一个 base
            }
        }
        return "";
    }
}
