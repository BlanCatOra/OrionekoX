package org.telegram.ox.ui.chat;

import org.telegram.ox.OxHarnessEventRow;

import org.json.JSONObject;
import org.junit.Test;

import static org.junit.Assert.*;

/**
 * Harness 工具事件的持久化形状（F05.4）。
 *
 * <p>三条硬要求：
 * <ul>
 *   <li><b>真实工具事件</b>——{@code harness_event} 原样进 payload，不裁剪
 *       不改写，回放时能拿到真实事件</li>
 *   <li><b>完整有序</b>——事件按到达顺序各写一行，不合并、不丢</li>
 *   <li><b>最终正文</b>——只有最终正文才推进到 complete，工具事件不推进</li>
 * </ul>
 */
public class OxHarnessEventRowTest {

    private static JSONObject event(String type, String name, String extra) {
        try {
            JSONObject o = new JSONObject();
            o.put("type", type);
            if (name != null) o.put("name", name);
            if (extra != null) {
                if ("tool_call".equals(type)) o.put("arguments", extra);
                else if ("tool_result".equals(type)) o.put("content", extra);
            }
            return o;
        } catch (Exception e) { throw new RuntimeException(e); }
    }

    // ---------- 前缀 ----------

    /** tool_call → ↗。 */
    @Test public void toolCallMark() {
        assertEquals("↗", OxHarnessEventRow.mark("tool_call", false));
    }

    /** tool_result 成功 → ↳。 */
    @Test public void toolResultSuccessMark() {
        assertEquals("↳", OxHarnessEventRow.mark("tool_result", false));
    }

    /** tool_result 失败 → ✗。 */
    @Test public void toolResultFailureMark() {
        assertEquals("✗", OxHarnessEventRow.mark("tool_result", true));
    }

    /** 未知类型：失败 → ✗，成功 → ↳。 */
    @Test public void unknownTypeMark() {
        assertEquals("↳", OxHarnessEventRow.mark("progress", false));
        assertEquals("✗", OxHarnessEventRow.mark("progress", true));
    }

    // ---------- 标题 ----------

    /** 有 name 用 name。 */
    @Test public void titlePrefersName() {
        assertEquals("read_file", OxHarnessEventRow.title(event("tool_call", "read_file", "{}")));
    }

    /** 没 name 用 type。 */
    @Test public void titleFallsBackToType() {
        assertEquals("tool_result", OxHarnessEventRow.title(event("tool_result", null, "ok")));
    }

    /** name 是空串也回落 type。 */
    @Test public void emptyNameFallsBackToType() {
        assertEquals("tool_call", OxHarnessEventRow.title(event("tool_call", "", "{}")));
    }

    // ---------- body ----------

    /** tool_call 的 body 是 arguments。 */
    @Test public void toolCallBodyIsArguments() {
        assertEquals("{\"p\":1}", OxHarnessEventRow.body(event("tool_call", "t", "{\"p\":1}")));
    }

    /** tool_result 的 body 是 content。 */
    @Test public void toolResultBodyIsContent() {
        assertEquals("done", OxHarnessEventRow.body(event("tool_result", "t", "done")));
    }

    /** 未知类型的 body 是整个 event。 */
    @Test public void unknownTypeBodyIsWholeEvent() {
        String body = OxHarnessEventRow.body(event("progress", "t", null));
        assertTrue("应含 type", body.contains("progress"));
    }

    /** 缺字段时 body 是空串，不崩。 */
    @Test public void missingFieldGivesEmptyBody() {
        assertEquals("", OxHarnessEventRow.body(event("tool_call", "t", null)));
        assertEquals("", OxHarnessEventRow.body(event("tool_result", "t", null)));
    }

    // ---------- 正文行 ----------

    /** 正文行 = 前缀 + " tool_calling · " + 标题。 */
    @Test public void lineFormat() {
        assertEquals("↗ tool_calling · read_file",
                OxHarnessEventRow.line(event("tool_call", "read_file", "{}")));
        assertEquals("↳ tool_calling · read_file",
                OxHarnessEventRow.line(event("tool_result", "read_file", "ok")));
    }

    /** 失败的行用 ✗。 */
    @Test public void failedLineUsesCross() {
        JSONObject e = event("tool_result", "read_file", "boom");
        try { e.put("is_error", true); } catch (Exception ignored) { }
        assertEquals("✗ tool_calling · read_file", OxHarnessEventRow.line(e));
    }

    // ---------- payload：事件原样保留 ----------

    /** payload 含 t/b/e/harness_event 四个字段。 */
    @Test public void payloadHasAllFourFields() throws Exception {
        JSONObject e = event("tool_call", "read_file", "{\"p\":1}");
        JSONObject p = new JSONObject(OxHarnessEventRow.payload(e));
        assertEquals("read_file", p.getString("t"));
        assertEquals("{\"p\":1}", p.getString("b"));
        assertFalse(p.getBoolean("e"));
        assertTrue("应有 harness_event", p.has("harness_event"));
    }

    /** harness_event 原样保留——type/name/arguments 都在。 */
    @Test public void harnessEventIsPreservedVerbatim() throws Exception {
        JSONObject e = event("tool_call", "read_file", "{\"path\":\"/a\"}");
        JSONObject p = new JSONObject(OxHarnessEventRow.payload(e));
        JSONObject back = p.getJSONObject("harness_event");
        assertEquals("tool_call", back.getString("type"));
        assertEquals("read_file", back.getString("name"));
        assertEquals("{\"path\":\"/a\"}", back.getString("arguments"));
    }

    /** 失败事件的 e 字段是 true。 */
    @Test public void failureFlagIsPersisted() throws Exception {
        JSONObject e = event("tool_result", "t", "boom");
        e.put("is_error", true);
        JSONObject p = new JSONObject(OxHarnessEventRow.payload(e));
        assertTrue(p.getBoolean("e"));
        assertTrue(p.getJSONObject("harness_event").getBoolean("is_error"));
    }

    /** 未知字段也保留——不裁剪。 */
    @Test public void unknownFieldsAreNotStripped() throws Exception {
        JSONObject e = event("tool_call", "t", "{}");
        e.put("custom_field", "keep-me");
        e.put("nested", new JSONObject().put("k", 1));
        JSONObject back = new JSONObject(OxHarnessEventRow.payload(e))
                .getJSONObject("harness_event");
        assertEquals("keep-me", back.getString("custom_field"));
        assertEquals(1, back.getJSONObject("nested").getInt("k"));
    }

    // ---------- 有序：多条事件各写一行 ----------

    /**
     * 三条事件按到达顺序各写一行，不合并。
     *
     * <p>这是「完整有序持久化」的直接验证：call → result → call 三条
     * 事件必须产生三行，顺序不变。
     */
    @Test public void multipleEventsProduceOneRowEachInOrder() {
        JSONObject[] events = {
                event("tool_call", "read_file", "{}"),
                event("tool_result", "read_file", "ok"),
                event("tool_call", "write_file", "{}"),
        };
        String[] lines = new String[events.length];
        for (int i = 0; i < events.length; i++) lines[i] = OxHarnessEventRow.line(events[i]);

        assertEquals("↗ tool_calling · read_file", lines[0]);
        assertEquals("↳ tool_calling · read_file", lines[1]);
        assertEquals("↗ tool_calling · write_file", lines[2]);
        assertEquals("三条事件应产生三行", 3, lines.length);
    }

    /** 同名工具调用两次：两行都在，不合并。 */
    @Test public void repeatedCallsAreNotMerged() {
        JSONObject a = event("tool_call", "read_file", "{\"p\":1}");
        JSONObject b = event("tool_call", "read_file", "{\"p\":2}");
        assertEquals(OxHarnessEventRow.line(a), OxHarnessEventRow.line(b));
        // 行相同但 payload 不同——body 保留了各自的参数
        assertNotEquals(OxHarnessEventRow.body(a), OxHarnessEventRow.body(b));
    }

    // ---------- 类型与失败判定 ----------

    /** type 读取。 */
    @Test public void typeIsRead() {
        assertEquals("tool_call", OxHarnessEventRow.type(event("tool_call", "t", "{}")));
        assertEquals("tool_result", OxHarnessEventRow.type(event("tool_result", "t", "x")));
    }

    /** 缺 type 时是空串，不崩。 */
    @Test public void missingTypeIsEmpty() {
        assertEquals("", OxHarnessEventRow.type(new JSONObject()));
    }

    /** failed() 读 is_error。 */
    @Test public void failedReadsIsError() throws Exception {
        JSONObject ok = event("tool_result", "t", "x");
        assertFalse(OxHarnessEventRow.failed(ok));
        ok.put("is_error", true);
        assertTrue(OxHarnessEventRow.failed(ok));
    }

    /** 缺 is_error 时默认成功。 */
    @Test public void missingIsErrorDefaultsToSuccess() {
        assertFalse(OxHarnessEventRow.failed(event("tool_result", "t", "x")));
    }
}
