package org.telegram.ox;

import org.json.JSONArray;
import org.junit.Test;

import java.util.ArrayList;
import java.util.HashSet;
import java.util.List;
import java.util.Set;

import static org.junit.Assert.*;

/**
 * 稳定消息 id 的派生（F06.2）。
 *
 * <p>旧数据没有 {@code id} 字段，读入时要按 {@link OxChatEntry#deriveId}
 * 补一个<b>确定性</b>的 id——同一条消息不管读多少次、在哪个进程读，
 * 派出来的 id 必须一样，否则「按稳定消息恢复」就断了（皮肤覆盖、
 * 引用回复、书签全都对不上）。
 *
 * <p>规则：{@code role + "|" + ts + "|" + content 前 64 字} 的 SHA-1
 * 前 8 字节，转 16 个十六进制字符。
 */
public class OxChatEntryDeriveIdTest {

    // ---------- 确定性 ----------

    /** 同样的输入永远派同样的 id。 */
    @Test public void sameInputAlwaysDerivesSameId() {
        String a = OxChatEntry.deriveId("user", 1700000000000L, "内容");
        String b = OxChatEntry.deriveId("user", 1700000000000L, "内容");
        assertEquals("同样输入应派同样 id", a, b);
    }

    /** 跨「进程」（重新调用）也一致——不依赖任何实例状态。 */
    @Test public void derivationIsStateless() {
        String first = OxChatEntry.deriveId("assistant", 123L, "x");
        for (int i = 0; i < 5; i++) {
            assertEquals("第 " + i + " 次调用应一致", first,
                    OxChatEntry.deriveId("assistant", 123L, "x"));
        }
    }

    /** 格式：16 个十六进制字符。 */
    @Test public void idIsSixteenHexChars() {
        String id = OxChatEntry.deriveId("user", 1L, "x");
        assertEquals("应是 16 个字符", 16, id.length());
        assertTrue("应全是十六进制：" + id, id.matches("[0-9a-f]{16}"));
    }

    // ---------- 区分度 ----------

    /** 角色不同 → id 不同。 */
    @Test public void differentRoleGivesDifferentId() {
        assertNotEquals(OxChatEntry.deriveId("user", 1L, "x"),
                OxChatEntry.deriveId("assistant", 1L, "x"));
    }

    /** 时间戳不同 → id 不同。 */
    @Test public void differentTimestampGivesDifferentId() {
        assertNotEquals(OxChatEntry.deriveId("user", 1L, "x"),
                OxChatEntry.deriveId("user", 2L, "x"));
    }

    /** 内容不同 → id 不同。 */
    @Test public void differentContentGivesDifferentId() {
        assertNotEquals(OxChatEntry.deriveId("user", 1L, "a"),
                OxChatEntry.deriveId("user", 1L, "b"));
    }

    /** 一批不同消息派出的 id 不重复。 */
    @Test public void batchOfDistinctMessagesHasNoCollisions() {
        Set<String> seen = new HashSet<>();
        for (int i = 0; i < 200; i++) {
            String id = OxChatEntry.deriveId(i % 2 == 0 ? "user" : "assistant", i, "消息" + i);
            assertTrue("第 " + i + " 条 id 撞了：" + id, seen.add(id));
        }
        assertEquals(200, seen.size());
    }

    // ---------- 前 64 字截断 ----------

    /** 前 64 字相同、后面不同 → id 相同（这是设计：只取前 64 字）。 */
    @Test public void onlyFirst64CharsAffectId() {
        StringBuilder head = new StringBuilder();
        for (int i = 0; i < 64; i++) head.append('a');
        String a = OxChatEntry.deriveId("user", 1L, head + "TAIL-A");
        String b = OxChatEntry.deriveId("user", 1L, head + "TAIL-B");
        assertEquals("前 64 字相同应派同样 id", a, b);
    }

    /** 第 64 字不同 → id 不同。 */
    @Test public void charAt64ChangesId() {
        StringBuilder a = new StringBuilder();
        StringBuilder b = new StringBuilder();
        for (int i = 0; i < 63; i++) { a.append('a'); b.append('a'); }
        a.append('X');
        b.append('Y');
        assertNotEquals(OxChatEntry.deriveId("user", 1L, a.toString()),
                OxChatEntry.deriveId("user", 1L, b.toString()));
    }

    /** 短于 64 字：整段参与。 */
    @Test public void shortContentUsesWholeString() {
        assertNotEquals(OxChatEntry.deriveId("user", 1L, "短"),
                OxChatEntry.deriveId("user", 1L, "也短"));
    }

    // ---------- 边界 ----------

    /** null 内容：不崩，当空串处理。 */
    @Test public void nullContentDoesNotThrow() {
        String id = OxChatEntry.deriveId("user", 1L, null);
        assertNotNull(id);
        assertEquals(16, id.length());
        assertEquals("null 与空串应等价",
                OxChatEntry.deriveId("user", 1L, ""), id);
    }

    /** null 角色：不崩，当 "unknown"。 */
    @Test public void nullRoleFallsBackToUnknown() {
        String id = OxChatEntry.deriveId(null, 1L, "x");
        assertNotNull(id);
        assertEquals("null 角色应等同于 unknown",
                OxChatEntry.deriveId("unknown", 1L, "x"), id);
    }

    /** 空内容 + 空角色：仍能派出 id。 */
    @Test public void emptyEverythingStillDerives() {
        String id = OxChatEntry.deriveId(null, 0L, null);
        assertEquals(16, id.length());
        assertTrue(id.matches("[0-9a-f]{16}"));
    }

    /** 负时间戳：不崩。 */
    @Test public void negativeTimestampDoesNotThrow() {
        assertNotNull(OxChatEntry.deriveId("user", -1L, "x"));
    }

    // ---------- 与读入路径一致 ----------

    /**
     * 旧数据（没有 id）读入后应补上 deriveId 的结果。
     *
     * <p>这是「按稳定消息恢复」的直接验证：写盘时没 id，读回来有 id，
     * 且这个 id 等于 deriveId 算出来的。
     */
    @Test public void legacyEntryWithoutIdGetsDerivedIdOnRead() throws Exception {
        String json = "[{\"role\":\"user\",\"content\":\"旧消息\",\"ts\":1700000000000}]";
        List<OxChatEntry> back = OxChatEntry.fromJsonArray(new JSONArray(json));
        assertEquals(1, back.size());
        String expected = OxChatEntry.deriveId("user", 1700000000000L, "旧消息");
        assertEquals("读入时应补上派生 id", expected, back.get(0).id);
    }

    /** 已有 id 的消息读入后保持原 id，不被重新派生。 */
    @Test public void existingIdIsNotOverwritten() throws Exception {
        String json = "[{\"role\":\"user\",\"content\":\"新消息\",\"ts\":1700000000000,\"id\":\"fixed-id-123\"}]";
        List<OxChatEntry> back = OxChatEntry.fromJsonArray(new JSONArray(json));
        assertEquals("已有 id 应保持", "fixed-id-123", back.get(0).id);
    }

    /** 同一批旧数据读两次，id 一致——跨重建稳定。 */
    @Test public void legacyIdsAreStableAcrossReads() throws Exception {
        String json = "[{\"role\":\"user\",\"content\":\"旧消息\",\"ts\":1700000000000}]";
        String first = OxChatEntry.fromJsonArray(new JSONArray(json)).get(0).id;
        String second = OxChatEntry.fromJsonArray(new JSONArray(json)).get(0).id;
        assertEquals("两次读入应派同样 id", first, second);
    }

    /** 旧数据往返一次后再读，id 不变（已写盘）。 */
    @Test public void derivedIdSurvivesRoundTrip() throws Exception {
        List<OxChatEntry> src = new ArrayList<>();
        src.add(new OxChatEntry("user", "旧消息", 1700000000000L));
        // 第一次读入补 id
        List<OxChatEntry> once = OxChatEntry.fromJsonArray(OxChatEntry.toJsonArray(src));
        String derived = once.get(0).id;
        assertNotNull(derived);
        // 再往返一次
        List<OxChatEntry> twice = OxChatEntry.fromJsonArray(OxChatEntry.toJsonArray(once));
        assertEquals("往返后 id 应稳定", derived, twice.get(0).id);
    }
}
