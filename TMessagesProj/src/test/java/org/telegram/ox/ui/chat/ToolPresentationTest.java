package org.telegram.ox.ui.chat;

import org.json.JSONObject;
import org.junit.Test;
import org.telegram.ox.OxChatEntry;

import static org.junit.Assert.*;

/**
 * 工具调用/结果/错误的视觉状态区分（B05.6 / B05.6.2）。
 *
 * <p>核心原则（源码注释原文）：<b>Body punctuation is not a status</b>——
 * 不能靠正文里的标点或措辞猜状态，只认协议事实（harness_event 的 type、
 * wire 的 tool_calls / role=tool、OxToolResult 的 state）。
 *
 * <p>另一条：历史 API 的 e 字段是从输出文本猜的，保留在盘上但<b>不能</b>
 * 升级成确认结果。
 */
public class ToolPresentationTest {

    private static OxChatEntry entry(String payload, String contextMessage, String content) {
        OxChatEntry e = new OxChatEntry("tool", content, 0);
        e.payload = payload;
        e.contextMessage = contextMessage;
        return e;
    }

    /**
     * 用 OxToolResult 自己的 metadata() 生成合法 payload。
     *
     * <p>手搓 JSON 过不了 fromMetadata 的校验——它要求 version=1、call_id
     * 匹配、output_sha256 和 model_content_sha256 都对得上、tool 非空、
     * matchesModelContent 通过。用官方方法生成才不会假失败。
     */
    private static String toolPayload(org.telegram.ox.OxToolResult.State state,
                                      String name, String callId, String output) {
        try {
            org.telegram.ox.OxToolResult r = org.telegram.ox.OxToolResult.of(state, output, "tool_contract");
            JSONObject meta = r.metadata(name, callId);
            JSONObject p = new JSONObject();
            p.put("b", output);
            p.put("result", meta);
            return p.toString();
        } catch (Exception e) { throw new RuntimeException(e); }
    }

    /**
     * wire 的 content 必须是 modelContent 的 JSON 串。
     *
     * <p>{@code fromMetadata(meta, callId, output, modelContent)} 的第四个
     * 参数是 modelContent，而 ToolPresentation 传的是 wire 的 content——
     * 所以 content 得是 {@code {"version":1,"status":...,"source":...,"output":...}}。
     * 传纯文本 "ok" 会让 matchesModelContent 失败，状态回落 UNVERIFIED。
     */
    private static String toolWire(org.telegram.ox.OxToolResult.State state,
                                   String callId, String output) {
        try {
            org.telegram.ox.OxToolResult r = org.telegram.ox.OxToolResult.of(state, output, "tool_contract");
            JSONObject wire = new JSONObject();
            wire.put("role", "tool");
            wire.put("tool_call_id", callId);
            wire.put("content", r.modelContent());
            return wire.toString();
        } catch (Exception e) { throw new RuntimeException(e); }
    }

    private static String event(String type, String name, String extra) {
        try {
            JSONObject o = new JSONObject();
            o.put("type", type);
            o.put("name", name);
            if (extra != null) o.put("arguments", extra);
            JSONObject p = new JSONObject();
            p.put("harness_event", o);
            return p.toString();
        } catch (Exception e) { throw new RuntimeException(e); }
    }

    // ---------- harness_event ----------

    /** tool_call → CALL，标签「调用请求」，mark ↗。 */
    @Test public void harnessToolCallIsCall() {
        ToolPresentation p = ToolPresentation.of(entry(event("tool_call", "read_file", "{\"p\":1}"), null, ""));
        assertEquals(ToolPresentation.State.CALL, p.state);
        assertEquals("调用请求", p.label());
        assertEquals("↗", p.mark());
        assertEquals("参数", p.section());
        assertFalse("调用请求不算失败", p.failure());
    }

    /** tool_result 且 is_error=false → RESULT，标签「返回结果」，mark ↳。 */
    @Test public void harnessToolResultSuccessIsResult() {
        ToolPresentation p = ToolPresentation.of(entry(event("tool_result", "read_file", null), null, ""));
        assertEquals(ToolPresentation.State.RESULT, p.state);
        assertEquals("返回结果", p.label());
        assertEquals("↳", p.mark());
        assertFalse(p.failure());
    }

    /** tool_result 且 is_error=true → FAILED，标签「执行失败」，mark !。 */
    @Test public void harnessToolResultErrorIsFailed() {
        String payload;
        try {
            JSONObject ev = new JSONObject();
            ev.put("type", "tool_result");
            ev.put("name", "read_file");
            ev.put("is_error", true);
            JSONObject p = new JSONObject();
            p.put("harness_event", ev);
            payload = p.toString();
        } catch (Exception e) { throw new RuntimeException(e); }

        ToolPresentation p = ToolPresentation.of(entry(payload, null, ""));
        assertEquals(ToolPresentation.State.FAILED, p.state);
        assertEquals("执行失败", p.label());
        assertEquals("!", p.mark());
        assertTrue("执行失败算失败", p.failure());
    }

    /** 未知 harness_event type → EVENT，不猜成调用或结果。 */
    @Test public void unknownHarnessEventTypeIsEvent() {
        ToolPresentation p = ToolPresentation.of(entry(event("progress", "x", null), null, ""));
        assertEquals(ToolPresentation.State.EVENT, p.state);
        assertEquals("工具事件", p.label());
        assertEquals("事件内容", p.section());
    }

    // ---------- wire tool_calls ----------

    /** 单个 tool_call → CALL，名字和参数从 function 里取。 */
    @Test public void singleWireToolCallIsCall() {
        String wire = "{\"tool_calls\":[{\"id\":\"c1\",\"function\":{\"name\":\"search\",\"arguments\":\"{\\\"q\\\":\\\"x\\\"}\"}}]}";
        ToolPresentation p = ToolPresentation.of(entry(null, wire, ""));
        assertEquals(ToolPresentation.State.CALL, p.state);
        assertEquals("search", p.name);
        assertEquals("c1", p.identity);
        assertTrue("参数应含 q", p.body.contains("q"));
        assertFalse("单个调用不是 multiple", p.multiple);
    }

    /** 多个 tool_call → CALL + multiple，名字是「N 个工具请求」，不合并 ID。 */
    @Test
    public void multipleWireToolCallsStayTogether() {
        String wire = "{\"tool_calls\":[{\"id\":\"c1\",\"function\":{\"name\":\"a\"}},{\"id\":\"c2\",\"function\":{\"name\":\"b\"}}]}";
        ToolPresentation p = ToolPresentation.of(entry(null, wire, ""));
        assertEquals(ToolPresentation.State.CALL, p.state);
        assertTrue("多个调用应标 multiple", p.multiple);
        assertEquals("2 个工具请求", p.name);
        assertEquals("调用内容", p.section());
        assertEquals("复制请求", p.copyLabel());
    }

    // ---------- wire role=tool ----------

    /** role=tool 且 OxToolResult 是 SUCCEEDED → RESULT。 */
    @Test public void wireToolRoleWithSuccessIsResult() {
        String wire = toolWire(org.telegram.ox.OxToolResult.State.SUCCEEDED, "c1", "ok");
        String payload = toolPayload(org.telegram.ox.OxToolResult.State.SUCCEEDED, "read_file", "c1", "ok");
        ToolPresentation p = ToolPresentation.of(entry(payload, wire, ""));
        assertEquals(ToolPresentation.State.RESULT, p.state);
        assertEquals("c1", p.identity);
    }

    /** role=tool 但 OxToolResult 读不出来 → UNVERIFIED，不猜成功。 */
    @Test public void wireToolRoleWithoutOutcomeIsUnverified() {
        String wire = "{\"role\":\"tool\",\"tool_call_id\":\"c1\",\"content\":\"???\"}";
        ToolPresentation p = ToolPresentation.of(entry(null, wire, "???"));
        assertEquals(ToolPresentation.State.UNVERIFIED, p.state);
        assertEquals("状态未确认", p.label());
        assertEquals("?", p.mark());
    }

    // ---------- 正文标点不是状态 ----------

    /**
     * 正文里写「error」「失败」「Error:」都不影响状态——没有协议事实就是 UNKNOWN。
     *
     * <p>这是源码注释「Body punctuation is not a status」的直接验证。
     */
    @Test public void bodyTextNeverDecidesState() {
        for (String body : new String[]{"error", "失败", "Error: something", "✓ 成功", "exit 1"}) {
            ToolPresentation p = ToolPresentation.of(entry(null, null, body));
            assertEquals("正文「" + body + "」不该被当成状态", ToolPresentation.State.UNKNOWN, p.state);
            assertEquals("工具记录", p.label());
        }
    }

    /** 空 entry：UNKNOWN，不崩。 */
    @Test public void emptyEntryIsUnknown() {
        ToolPresentation p = ToolPresentation.of(entry(null, null, ""));
        assertEquals(ToolPresentation.State.UNKNOWN, p.state);
        assertEquals("工具记录", p.label());
        assertEquals("记录内容", p.section());
    }

    /** 坏 JSON：不崩，回落 UNKNOWN。 */
    @Test public void malformedJsonDoesNotThrow() {
        ToolPresentation p = ToolPresentation.of(entry("{not json", "{also bad", "x"));
        assertEquals(ToolPresentation.State.UNKNOWN, p.state);
    }

    // ---------- 失败态集合 ----------

    /** FAILED / DENIED / TIMED_OUT 都算失败，mark 都是 !。 */
    @Test public void failureStatesShareMark() {
        org.telegram.ox.OxToolResult.State[] states = {
                org.telegram.ox.OxToolResult.State.FAILED,
                org.telegram.ox.OxToolResult.State.DENIED,
                org.telegram.ox.OxToolResult.State.TIMED_OUT};
        for (org.telegram.ox.OxToolResult.State s : states) {
            String wire = toolWire(s, "c1", "x");
            String payload = toolPayload(s, "read_file", "c1", "x");
            ToolPresentation p = ToolPresentation.of(entry(payload, wire, "x"));
            assertTrue(s + " 应算失败", p.failure());
            assertEquals(s + " 的 mark 应是 !", "!", p.mark());
        }
    }

    /** ACCEPTED 不算失败，标签「已提交」。 */
    @Test public void acceptedIsNotFailure() {
        String wire = toolWire(org.telegram.ox.OxToolResult.State.ACCEPTED, "c1", "x");
        String payload = toolPayload(org.telegram.ox.OxToolResult.State.ACCEPTED, "read_file", "c1", "x");
        ToolPresentation p = ToolPresentation.of(entry(payload, wire, "x"));
        assertEquals(ToolPresentation.State.ACCEPTED, p.state);
        assertEquals("已提交", p.label());
        assertFalse("已提交不算失败", p.failure());
    }
}
