package org.telegram.ox;

import org.json.JSONArray;
import org.junit.Test;

import java.util.ArrayList;
import java.util.List;

import static org.junit.Assert.*;

/**
 * 会话条目的持久化往返（F06.4）。
 *
 * <p>四条硬要求：原文、全部分段、绝对交付时间，一次持久化，跨重建/进程
 * 恢复后都要在。任何一条在 toJsonArray → fromJsonArray 往返里丢掉，
 * 重建后模型上下文就断了。
 *
 * <p>字段对应：
 * <ul>
 *   <li>原文 → {@code content}</li>
 *   <li>模型原始上下文（切句前）→ {@code contextMessage} / {@code context_message}</li>
 *   <li>分段归属 → {@code turnId} / {@code turn_id}</li>
 *   <li>绝对交付时间 → {@code availableAt} / {@code available_at}</li>
 * </ul>
 */
public class OxChatEntryPersistenceTest {

    private static OxChatEntry roundTrip(OxChatEntry in) throws Exception {
        List<OxChatEntry> src = new ArrayList<>();
        src.add(in);
        JSONArray json = OxChatEntry.toJsonArray(src);
        List<OxChatEntry> back = OxChatEntry.fromJsonArray(json);
        assertEquals("往返后条数应一致", 1, back.size());
        return back.get(0);
    }

    /** 原文往返不丢。 */
    @Test public void contentSurvivesRoundTrip() throws Exception {
        OxChatEntry e = new OxChatEntry("assistant", "这是完整的原文，包含标点。", 1700000000000L);
        assertEquals("这是完整的原文，包含标点。", roundTrip(e).content);
    }

    /** 模型原始上下文往返不丢——切句前的整段。 */
    @Test public void contextMessageSurvivesRoundTrip() throws Exception {
        OxChatEntry e = new OxChatEntry("assistant", "第一段", 1700000000000L);
        e.contextMessage = "第一段。第二段。第三段。";
        assertEquals("第一段。第二段。第三段。", roundTrip(e).contextMessage);
    }

    /** 分段归属（turnId）往返不丢——同一轮的多段共享一个 turnId。 */
    @Test public void turnIdSurvivesRoundTrip() throws Exception {
        OxChatEntry e = new OxChatEntry("assistant", "第二段", 1700000000000L);
        e.turnId = "turn-abc-123";
        assertEquals("turn-abc-123", roundTrip(e).turnId);
    }

    /** 绝对交付时间往返不丢。 */
    @Test public void availableAtSurvivesRoundTrip() throws Exception {
        OxChatEntry e = new OxChatEntry("assistant", "x", 1700000000000L);
        e.availableAt = 1700000123456L;
        assertEquals(1700000123456L, roundTrip(e).availableAt);
    }

    /** 四个字段同时存在时一起往返。 */
    @Test public void allFourFieldsTogetherSurvive() throws Exception {
        OxChatEntry e = new OxChatEntry("assistant", "第二段正文", 1700000000000L);
        e.contextMessage = "第一段正文。第二段正文。";
        e.turnId = "turn-1";
        e.availableAt = 1700000999000L;

        OxChatEntry back = roundTrip(e);
        assertEquals("第二段正文", back.content);
        assertEquals("第一段正文。第二段正文。", back.contextMessage);
        assertEquals("turn-1", back.turnId);
        assertEquals(1700000999000L, back.availableAt);
    }

    /** 多段共享同一 turnId：往返后仍能按 turnId 归组。 */
    @Test public void multipleSegmentsKeepSharedTurnId() throws Exception {
        List<OxChatEntry> src = new ArrayList<>();
        String turn = "turn-shared";
        String[] parts = {"第一段。", "第二段。", "第三段。"};
        for (String p : parts) {
            OxChatEntry e = new OxChatEntry("assistant", p, 1700000000000L);
            e.turnId = turn;
            e.contextMessage = "第一段。第二段。第三段。";
            src.add(e);
        }

        JSONArray json = OxChatEntry.toJsonArray(src);
        List<OxChatEntry> back = OxChatEntry.fromJsonArray(json);

        assertEquals("三段都应在", 3, back.size());
        for (int i = 0; i < 3; i++) {
            assertEquals("第 " + i + " 段原文", parts[i], back.get(i).content);
            assertEquals("第 " + i + " 段 turnId", turn, back.get(i).turnId);
            assertEquals("第 " + i + " 段的原始上下文应一致",
                    "第一段。第二段。第三段。", back.get(i).contextMessage);
        }
    }

    /** 未设 availableAt（0）时不写字段，读回仍是 0。 */
    @Test public void zeroAvailableAtStaysZero() throws Exception {
        OxChatEntry e = new OxChatEntry("user", "x", 1700000000000L);
        assertEquals(0L, roundTrip(e).availableAt);
    }

    /** 未设 contextMessage 时不写字段，读回是 null。 */
    @Test public void absentContextMessageStaysNull() throws Exception {
        OxChatEntry e = new OxChatEntry("user", "x", 1700000000000L);
        assertNull(roundTrip(e).contextMessage);
    }

    /** 未设 turnId 时不写字段，读回是 null。 */
    @Test public void absentTurnIdStaysNull() throws Exception {
        OxChatEntry e = new OxChatEntry("user", "x", 1700000000000L);
        assertNull(roundTrip(e).turnId);
    }

    /** 时间戳往返不丢。 */
    @Test public void timestampSurvivesRoundTrip() throws Exception {
        OxChatEntry e = new OxChatEntry("user", "x", 1700000123456L);
        assertEquals(1700000123456L, roundTrip(e).ts);
    }

    /** 空列表往返：不崩，返回空。 */
    @Test public void emptyListRoundTrips() throws Exception {
        JSONArray json = OxChatEntry.toJsonArray(new ArrayList<>());
        assertEquals(0, OxChatEntry.fromJsonArray(json).size());
    }

    /** 长正文（含换行和代码）往返不丢。 */
    @Test public void longContentWithNewlinesSurvives() throws Exception {
        String content = "第一行\n\n```java\nint x = 1;\n```\n\n最后一行。";
        OxChatEntry e = new OxChatEntry("assistant", content, 1700000000000L);
        assertEquals(content, roundTrip(e).content);
    }

    /** 含 emoji 和中文的原文往返不丢。 */
    @Test public void unicodeContentSurvives() throws Exception {
        String content = "🎉 中文 mixed English 混排，标点：。！？";
        OxChatEntry e = new OxChatEntry("assistant", content, 1700000000000L);
        assertEquals(content, roundTrip(e).content);
    }

    /** 多条混合角色一起往返，顺序不变。 */
    @Test public void mixedRolesKeepOrder() throws Exception {
        List<OxChatEntry> src = new ArrayList<>();
        src.add(new OxChatEntry("user", "问题", 1000L));
        src.add(new OxChatEntry("assistant", "回答", 2000L));
        src.add(new OxChatEntry("user", "追问", 3000L));

        List<OxChatEntry> back = OxChatEntry.fromJsonArray(OxChatEntry.toJsonArray(src));
        assertEquals(3, back.size());
        assertEquals("user", back.get(0).role);
        assertEquals("问题", back.get(0).content);
        assertEquals("assistant", back.get(1).role);
        assertEquals("回答", back.get(1).content);
        assertEquals("user", back.get(2).role);
        assertEquals("追问", back.get(2).content);
    }
}
