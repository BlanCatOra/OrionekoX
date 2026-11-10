package org.telegram.ox.ui.chat;

import org.json.JSONObject;
import org.junit.Test;
import org.telegram.ox.OxChatEntry;
import org.telegram.ox.OxToolResult;

import static org.junit.Assert.*;

/**
 * 工具调用 arguments 字符串回放 + 权限取消后回传拒绝（F06.1）。
 *
 * <p>两条硬要求：
 * <ul>
 *   <li><b>arguments 原样回放</b>——模型发的是字符串，回放时必须一字不差，
 *       不能解析成对象再序列化（键顺序、空格、转义都会变），也不能截断</li>
 *   <li><b>权限取消后回传拒绝并继续对话</b>——DENIED 是一个正常结果，
 *       不是错误中断；对话要继续，模型要能看到「被拒绝」这个事实</li>
 * </ul>
 */
public class ToolArgumentsReplayTest {

    private static OxChatEntry entry(String payload, String contextMessage, String content) {
        OxChatEntry e = new OxChatEntry("tool", content, 0);
        e.payload = payload;
        e.contextMessage = contextMessage;
        return e;
    }

    private static String harnessCall(String name, String arguments) {
        try {
            JSONObject ev = new JSONObject();
            ev.put("type", "tool_call");
            ev.put("name", name);
            ev.put("arguments", arguments);
            JSONObject p = new JSONObject();
            p.put("harness_event", ev);
            return p.toString();
        } catch (Exception e) { throw new RuntimeException(e); }
    }

    // ---------- arguments 原样回放 ----------

    /** harness_event 的 arguments 字符串原样回放，一字不差。 */
    @Test public void harnessArgumentsReplayVerbatim() {
        String args = "{\"path\":\"/a/b.txt\",\"mode\":\"r\"}";
        ToolPresentation p = ToolPresentation.of(entry(harnessCall("read_file", args), null, ""));
        assertEquals(ToolPresentation.State.CALL, p.state);
        assertEquals("arguments 应一字不差", args, p.body);
    }

    /** 键顺序不能变——解析再序列化会重排。 */
    @Test public void keyOrderIsPreserved() {
        String args = "{\"z\":1,\"a\":2,\"m\":3}";
        ToolPresentation p = ToolPresentation.of(entry(harnessCall("t", args), null, ""));
        assertEquals("键顺序应保持原样", args, p.body);
    }

    /** 空格和缩进不能变。 */
    @Test public void whitespaceIsPreserved() {
        String args = "{ \"a\" : 1 ,  \"b\" : 2 }";
        ToolPresentation p = ToolPresentation.of(entry(harnessCall("t", args), null, ""));
        assertEquals("空格应保持原样", args, p.body);
    }

    /** 转义序列不能变。 */
    @Test public void escapesArePreserved() {
        String args = "{\"s\":\"line1\\nline2\\t\\\"quoted\\\"\"}";
        ToolPresentation p = ToolPresentation.of(entry(harnessCall("t", args), null, ""));
        assertEquals("转义应保持原样", args, p.body);
    }

    /** 非 JSON 的 arguments（纯文本）也要原样保留。 */
    @Test public void nonJsonArgumentsArePreserved() {
        String args = "just a plain string, not json";
        ToolPresentation p = ToolPresentation.of(entry(harnessCall("t", args), null, ""));
        assertEquals(ToolPresentation.State.CALL, p.state);
        assertEquals("非 JSON 参数也应原样", args, p.body);
    }

    /** 空 arguments：不崩，body 为空串。 */
    @Test public void emptyArgumentsDoNotThrow() {
        ToolPresentation p = ToolPresentation.of(entry(harnessCall("t", ""), null, ""));
        assertEquals(ToolPresentation.State.CALL, p.state);
        assertEquals("", p.body);
    }

    /** 超长 arguments：不截断。 */
    @Test public void longArgumentsAreNotTruncated() {
        StringBuilder sb = new StringBuilder("{\"data\":\"");
        for (int i = 0; i < 2000; i++) sb.append('x');
        sb.append("\"}");
        String args = sb.toString();
        ToolPresentation p = ToolPresentation.of(entry(harnessCall("t", args), null, ""));
        assertEquals("超长参数不该被截断", args.length(), p.body.length());
        assertEquals(args, p.body);
    }

    /** wire tool_calls 的 arguments 也原样回放。 */
    @Test public void wireArgumentsReplayVerbatim() {
        String args = "{\"q\":\"搜索词\",\"n\":5}";
        String wire;
        try {
            JSONObject fn = new JSONObject();
            fn.put("name", "search");
            fn.put("arguments", args);
            JSONObject call = new JSONObject();
            call.put("id", "c1");
            call.put("function", fn);
            org.json.JSONArray calls = new org.json.JSONArray();
            calls.put(call);
            JSONObject w = new JSONObject();
            w.put("tool_calls", calls);
            wire = w.toString();
        } catch (Exception e) { throw new RuntimeException(e); }

        ToolPresentation p = ToolPresentation.of(entry(null, wire, ""));
        assertEquals(ToolPresentation.State.CALL, p.state);
        assertEquals("wire arguments 应一字不差", args, p.body);
    }

    // ---------- 权限取消后回传拒绝 ----------

    /** DENIED 是正常结果，不是错误中断——failure() 为真但状态可用。 */
    @Test public void deniedIsAValidOutcome() {
        OxToolResult r = OxToolResult.denied("用户拒绝了权限请求", "permission");
        assertEquals(OxToolResult.State.DENIED, r.state);
        assertTrue("DENIED 算失败", r.failed());
        assertEquals("用户拒绝了权限请求", r.output);
        assertEquals("permission", r.source);
    }

    /** DENIED 的 metadata 能正常生成——说明它是一条完整的结果记录。 */
    @Test public void deniedProducesValidMetadata() throws Exception {
        OxToolResult r = OxToolResult.denied("用户拒绝", "permission");
        JSONObject meta = r.metadata("read_file", "call-1");
        assertEquals(1, meta.getInt("version"));
        assertEquals("denied", meta.getString("status"));
        assertEquals("read_file", meta.getString("tool"));
        assertEquals("call-1", meta.getString("call_id"));
    }

    /** DENIED 能往返：写盘再读回仍是 DENIED，对话可以继续。 */
    @Test public void deniedRoundTripsThroughMetadata() throws Exception {
        OxToolResult r = OxToolResult.denied("用户拒绝", "permission");
        JSONObject meta = r.metadata("read_file", "call-1");
        OxToolResult back = OxToolResult.fromMetadata(meta, "call-1", r.output, r.modelContent());
        assertNotNull("DENIED 应能读回", back);
        assertEquals(OxToolResult.State.DENIED, back.state);
        assertEquals("用户拒绝", back.output);
    }

    /** DENIED 在 ToolPresentation 里映射成「已拒绝」，mark 是 !。 */
    @Test public void deniedShowsAsRejectedInUi() throws Exception {
        OxToolResult r = OxToolResult.denied("用户拒绝", "permission");
        JSONObject meta = r.metadata("read_file", "call-1");
        JSONObject payload = new JSONObject();
        payload.put("b", r.output);
        payload.put("result", meta);
        JSONObject wire = new JSONObject();
        wire.put("role", "tool");
        wire.put("tool_call_id", "call-1");
        wire.put("content", r.modelContent());

        ToolPresentation p = ToolPresentation.of(
                entry(payload.toString(), wire.toString(), r.output));
        assertEquals(ToolPresentation.State.DENIED, p.state);
        assertEquals("已拒绝", p.label());
        assertEquals("!", p.mark());
        assertTrue("已拒绝算失败态", p.failure());
    }

    /** DENIED 之后对话继续：下一条 user 消息能正常序列化往返。 */
    @Test public void conversationContinuesAfterDenial() throws Exception {
        java.util.List<OxChatEntry> conv = new java.util.ArrayList<>();
        conv.add(new OxChatEntry("user", "帮我读文件", 1000L));

        OxChatEntry denial = new OxChatEntry("tool", "用户拒绝", 2000L);
        denial.turnId = "turn-1";
        conv.add(denial);

        conv.add(new OxChatEntry("assistant", "好的，那我换个方式。", 3000L));

        org.json.JSONArray json = OxChatEntry.toJsonArray(conv);
        java.util.List<OxChatEntry> back = OxChatEntry.fromJsonArray(json);

        assertEquals("拒绝后对话应继续", 3, back.size());
        assertEquals("帮我读文件", back.get(0).content);
        assertEquals("用户拒绝", back.get(1).content);
        assertEquals("turn-1", back.get(1).turnId);
        assertEquals("好的，那我换个方式。", back.get(2).content);
    }
}
