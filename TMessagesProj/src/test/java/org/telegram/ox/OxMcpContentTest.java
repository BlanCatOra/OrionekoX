package org.telegram.ox;

import org.json.JSONArray;
import org.json.JSONObject;
import org.junit.Test;

import java.lang.reflect.Method;

import static org.junit.Assert.*;

/**
 * NX06：MCP 结果保真。
 *
 * <p>只测纯函数部分（content 数组 → 文本、structuredContent 保留）。真正的
 * HTTP 往返需要服务端，由受控联调覆盖。
 */
public class OxMcpContentTest {

    private static String contentToText(JSONObject result) throws Exception {
        Method m = OxMcpManager.class.getDeclaredMethod("contentToText", JSONObject.class);
        m.setAccessible(true);
        return (String) m.invoke(null, result);
    }

    private static String structuredToText(JSONObject result) throws Exception {
        Method m = OxMcpManager.class.getDeclaredMethod("structuredToText", JSONObject.class);
        m.setAccessible(true);
        return (String) m.invoke(null, result);
    }

    private static JSONObject withContent(JSONArray content) throws Exception {
        return new JSONObject().put("content", content);
    }

    @Test public void textContentIsPreservedVerbatim() throws Exception {
        JSONArray content = new JSONArray()
                .put(new JSONObject().put("type", "text").put("text", "第一行\n第二行"));
        assertEquals("第一行\n第二行", contentToText(withContent(content)));
    }

    @Test public void multipleTextBlocksAreJoinedInOrder() throws Exception {
        JSONArray content = new JSONArray()
                .put(new JSONObject().put("type", "text").put("text", "a"))
                .put(new JSONObject().put("type", "text").put("text", "b"));
        assertEquals("a\nb", contentToText(withContent(content)));
    }

    @Test public void imageContentIsNotSilentlyDropped() throws Exception {
        JSONArray content = new JSONArray()
                .put(new JSONObject().put("type", "image")
                        .put("mimeType", "image/png").put("data", "AAAA"));
        String text = contentToText(withContent(content));
        assertTrue("图片必须留下痕迹", text.contains("[image"));
        assertTrue(text.contains("image/png"));
        // 原始 base64 不能塞进上下文。
        assertFalse(text.contains("AAAA"));
    }

    @Test public void audioAndResourceAreLabelled() throws Exception {
        JSONArray content = new JSONArray()
                .put(new JSONObject().put("type", "audio").put("mimeType", "audio/wav"))
                .put(new JSONObject().put("type", "resource")
                        .put("resource", new JSONObject().put("uri", "file:///a.txt")
                                .put("mimeType", "text/plain")))
                .put(new JSONObject().put("type", "resource_link").put("uri", "file:///b.txt"));
        String text = contentToText(withContent(content));
        assertTrue(text.contains("[audio audio/wav]"));
        assertTrue(text.contains("file:///a.txt"));
        assertTrue(text.contains("text/plain"));
        assertTrue(text.contains("[resource_link file:///b.txt]"));
    }

    @Test public void unknownContentTypeKeepsRawJson() throws Exception {
        JSONArray content = new JSONArray()
                .put(new JSONObject().put("type", "future_thing").put("payload", 42));
        String text = contentToText(withContent(content));
        assertTrue(text.contains("future_thing"));
        assertTrue(text.contains("42"));
    }

    @Test public void structuredContentIsAlwaysKept() throws Exception {
        JSONObject result = withContent(new JSONArray()
                .put(new JSONObject().put("type", "text").put("text", "human readable")))
                .put("structuredContent", new JSONObject().put("rows", 3));
        String structured = structuredToText(result);
        assertTrue("文本非空时 structuredContent 也不能丢", structured.contains("rows"));
        assertTrue(structured.contains("3"));
    }

    @Test public void missingContentIsEmptyNotCrash() throws Exception {
        assertEquals("", contentToText(new JSONObject()));
        assertEquals("", structuredToText(new JSONObject()));
    }

    @Test public void mcpToolDeclaresItsOwnOutcomeContract() throws Exception {
        // McpTool 必须覆盖 executeResultWithAgent，不能落回 legacy UNKNOWN。
        Class<?> cls = Class.forName("org.telegram.ox.OxMcpManager$McpTool");
        Method m = cls.getMethod("executeResultWithAgent", JSONObject.class, OxAgent.class);
        assertNotEquals("McpTool 仍走 legacy 默认实现", OxTool.class, m.getDeclaringClass());
        assertEquals(cls, m.getDeclaringClass());
    }
}
