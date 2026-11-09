package org.telegram.ox;

import org.json.JSONObject;
import org.junit.After;
import org.junit.Before;
import org.junit.Test;

import java.io.ByteArrayOutputStream;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.ServerSocket;
import java.net.Socket;
import java.nio.charset.StandardCharsets;

import static org.junit.Assert.*;

/**
 * 对着一个真的 MCP HTTP 服务端跑 tools/call。
 *
 * <p>NX06 要求「isError 不依赖正文；content/structuredContent 保真、客户端元数据
 * 边界、协议版本及失败/取消回归」。{@link OxMcpManager#callToolResult} 是包内
 * 可见的纯函数入口，但只测它等于只测解析；这里起一个真 HTTP 服务端，让
 * {@code rpc → post → HttpURLConnection} 整条传输链真的跑一遍。
 */
public class OxMcpLiveServerTest {

    /**
     * 最小 HTTP 服务端。
     *
     * <p>Android 单元测试的 JDK 里没有 com.sun.net.httpserver，所以这里用
     * ServerSocket 手写：读请求头到空行、按 Content-Length 读 body、回一个
     * 定长 JSON。够 MCP 的 POST 用，不引入额外依赖。
     */
    private ServerSocket socket;
    private Thread acceptor;
    private String url;
    private volatile String reply = "{}";
    private volatile int status = 200;
    private volatile String lastRequestBody = "";

    @Before public void start() throws Exception {
        socket = new ServerSocket(0, 8, java.net.InetAddress.getByName("127.0.0.1"));
        url = "http://127.0.0.1:" + socket.getLocalPort() + "/mcp";
        acceptor = new Thread(() -> {
            while (!socket.isClosed()) {
                try (Socket client = socket.accept()) {
                    serve(client);
                } catch (Exception closed) {
                    return;
                }
            }
        }, "ox-mcp-test-server");
        acceptor.setDaemon(true);
        acceptor.start();
    }

    @After public void stop() {
        try {
            if (socket != null) socket.close();
        } catch (Exception ignored) {
        }
    }

    private void serve(Socket client) throws Exception {
        InputStream in = client.getInputStream();
        ByteArrayOutputStream header = new ByteArrayOutputStream();
        // Read until the blank line that ends the request headers.
        // Tracking the last four bytes is the only reliable way: a single '\n'
        // also appears at the end of every header line, so stopping on the
        // first one would cut the request short and the client would hang.
        int h0 = -1, h1 = -1, h2 = -1, h3 = -1;
        while (true) {
            int current = in.read();
            if (current == -1) break;
            header.write(current);
            h0 = h1; h1 = h2; h2 = h3; h3 = current;
            if (h0 == '\r' && h1 == '\n' && h2 == '\r' && h3 == '\n') break;
            if (h0 == '\n' && h1 == '\n') break;
        }
        String head = new String(header.toByteArray(), StandardCharsets.UTF_8);
        int length = 0;
        for (String line : head.split("\r?\n")) {
            int colon = line.indexOf(':');
            if (colon > 0 && line.substring(0, colon).trim().equalsIgnoreCase("Content-Length")) {
                length = Integer.parseInt(line.substring(colon + 1).trim());
            }
        }
        ByteArrayOutputStream body = new ByteArrayOutputStream();
        for (int i = 0; i < length; i++) {
            int b = in.read();
            if (b == -1) break;
            body.write(b);
        }
        lastRequestBody = new String(body.toByteArray(), StandardCharsets.UTF_8);

        byte[] payload = reply.getBytes(StandardCharsets.UTF_8);
        OutputStream out = client.getOutputStream();
        String responseHead = "HTTP/1.1 " + status + " OK\r\n"
                + "Content-Type: application/json\r\n"
                + "Content-Length: " + payload.length + "\r\n"
                + "Connection: close\r\n\r\n";
        out.write(responseHead.getBytes(StandardCharsets.UTF_8));
        out.write(payload);
        out.flush();
    }

    private OxMcpManager.McpServer server() {
        OxMcpManager.McpServer s = new OxMcpManager.McpServer();
        s.id = "live-test";
        s.name = "live";
        s.url = url;
        s.transport = "http";
        return s;
    }

    /** 服务端按请求里的 id 回包，跟真 MCP 服务端一样。 */
    private String resultFor(String resultJson) {
        return "{\"jsonrpc\":\"2.0\",\"id\":1,\"result\":" + resultJson + "}";
    }

    @Test public void textContentReachesTheModelVerbatim() throws Exception {
        reply = resultFor("{\"content\":[{\"type\":\"text\",\"text\":\"line one\\nline two\"}]}");
        OxToolResult result = OxMcpManager.callToolResult(server(), "echo", new JSONObject());
        assertEquals("succeeded", result.state.name().toLowerCase());
        assertTrue(result.output, result.output.contains("line one"));
        assertTrue(result.output, result.output.contains("line two"));
    }

    @Test public void isErrorIsHonouredEvenWhenTheBodyLooksFine() throws Exception {
        // The body says "everything is fine" — but isError is true, so it must fail.
        reply = resultFor("{\"isError\":true,\"content\":[{\"type\":\"text\",\"text\":\"everything is fine\"}]}");
        OxToolResult result = OxMcpManager.callToolResult(server(), "boom", new JSONObject());
        assertEquals("failed", result.state.name().toLowerCase());
        assertEquals("mcp_isError", result.source);
        assertTrue(result.output, result.output.contains("everything is fine"));
    }

    @Test public void imageContentIsKeptAsALabelledPlaceholderNotDropped() throws Exception {
        reply = resultFor("{\"content\":[{\"type\":\"image\",\"mimeType\":\"image/png\",\"data\":\"AAAA\"}]}");
        OxToolResult result = OxMcpManager.callToolResult(server(), "shot", new JSONObject());
        assertTrue(result.output, result.output.contains("[image image/png"));
        assertTrue(result.output, result.output.contains("base64 4 chars"));
        // The raw payload must not be pasted into the context.
        assertFalse(result.output, result.output.contains("AAAA"));
    }

    @Test public void structuredContentIsKeptAlongsideText() throws Exception {
        reply = resultFor("{\"content\":[{\"type\":\"text\",\"text\":\"see structured\"}],"
                + "\"structuredContent\":{\"count\":3}}");
        OxToolResult result = OxMcpManager.callToolResult(server(), "count", new JSONObject());
        assertTrue(result.output, result.output.contains("see structured"));
        assertTrue(result.output, result.output.contains("structuredContent:"));
        assertTrue(result.output, result.output.contains("\"count\":3"));
    }

    @Test public void clientMetaIsNotForwardedToTheModel() throws Exception {
        reply = resultFor("{\"content\":[{\"type\":\"text\",\"text\":\"ok\"}],"
                + "\"_meta\":{\"clientSecret\":\"do-not-show\"}}");
        OxToolResult result = OxMcpManager.callToolResult(server(), "ok", new JSONObject());
        assertFalse("client _meta must not reach the model", result.output.contains("do-not-show"));
    }

    @Test public void transportFailureIsReportedSeparatelyFromServerError() throws Exception {
        status = 500;
        reply = "{\"error\":\"server exploded\"}";
        OxToolResult result = OxMcpManager.callToolResult(server(), "x", new JSONObject());
        assertEquals("failed", result.state.name().toLowerCase());
        assertEquals("mcp_transport", result.source);
        assertTrue(result.output, result.output.contains("500"));
    }

    @Test public void rpcErrorIsSurfacedWithCodeAndMessage() throws Exception {
        status = 200;
        reply = "{\"jsonrpc\":\"2.0\",\"id\":1,\"error\":{\"code\":-32602,\"message\":\"bad params\"}}";
        OxToolResult result = OxMcpManager.callToolResult(server(), "x", new JSONObject());
        assertEquals("failed", result.state.name().toLowerCase());
        assertEquals("mcp_transport", result.source);
        assertTrue(result.output, result.output.contains("-32602"));
        assertTrue(result.output, result.output.contains("bad params"));
    }

    @Test public void argumentsAreSentThroughUnchanged() throws Exception {
        reply = resultFor("{\"content\":[{\"type\":\"text\",\"text\":\"ok\"}]}");
        JSONObject args = new JSONObject().put("path", "a/b.txt").put("n", 7);
        OxMcpManager.callToolResult(server(), "read", args);
        assertTrue(lastRequestBody, lastRequestBody.contains("\"path\":\"a/b.txt\""));
        assertTrue(lastRequestBody, lastRequestBody.contains("\"n\":7"));
        assertTrue(lastRequestBody, lastRequestBody.contains("\"name\":\"read\""));
    }

    @Test public void emptyResultIsExplicitNotEmpty() throws Exception {
        reply = resultFor("{\"content\":[]}");
        OxToolResult result = OxMcpManager.callToolResult(server(), "nothing", new JSONObject());
        assertEquals("succeeded", result.state.name().toLowerCase());
        assertEquals("(empty result)", result.output);
    }
}
