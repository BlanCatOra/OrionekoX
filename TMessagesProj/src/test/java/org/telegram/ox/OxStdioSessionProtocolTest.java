package org.telegram.ox;

import org.json.JSONArray;
import org.json.JSONObject;
import org.junit.Test;

import java.io.File;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.util.ArrayList;
import java.util.List;

import static org.junit.Assert.*;

/**
 * 用真实子进程跑 MCP stdio 协议。
 *
 * <p>NX05 要求「运行时与命令真实可用；会话握手、标准流、版本、超时、退出和
 * owned 进程清理」。{@link OxStdioSession#start} 需要 proot 和已解包的 rootfs，
 * 模拟器上容器没装就跑不了；但协议层本身跟 proot 无关，所以这里用一个 Python
 * 假服务端起真进程，把六条要求逐条验掉。
 *
 * <p>假服务端故意做三件真服务端会做的事：握手前先打一行 banner（非 JSON）、
 * 响应里带 MCP 协议版本、收到未知方法回 JSON-RPC error。
 */
public class OxStdioSessionProtocolTest {

    /** 假 MCP 服务端：按行读 JSON-RPC，按行回。 */
    private static final String SERVER = String.join("\n",
            "import json, sys",
            "print('mcp-server starting', flush=True)   # banner on stdout, not JSON",
            "for line in sys.stdin:",
            "    line = line.strip()",
            "    if not line:",
            "        continue",
            "    try:",
            "        req = json.loads(line)",
            "    except Exception:",
            "        print('bad json', flush=True)",
            "        continue",
            "    method = req.get('method')",
            "    rid = req.get('id')",
            "    if rid is None:",
            "        continue   # notification: no response",
            "    if method == 'initialize':",
            "        print(json.dumps({'jsonrpc':'2.0','id':rid,'result':{",
            "            'protocolVersion':'2024-11-05',",
            "            'serverInfo':{'name':'fake-mcp','version':'9.9.9'},", 
            "            'capabilities':{'tools':{}}}}), flush=True)",
            "    elif method == 'tools/list':",
            "        print(json.dumps({'jsonrpc':'2.0','id':rid,'result':{'tools':[",
            "            {'name':'echo','description':'echo back','inputSchema':{'type':'object'}}]}}), flush=True)",
            "    elif method == 'tools/call':",
            "        args = (req.get('params') or {}).get('arguments') or {}",
            "        print(json.dumps({'jsonrpc':'2.0','id':rid,'result':{",
            "            'content':[{'type':'text','text':'echo:' + str(args.get('text',''))}]}}), flush=True)",
            "    else:",
            "        print(json.dumps({'jsonrpc':'2.0','id':rid,'error':{",
            "            'code':-32601,'message':'method not found: ' + str(method)}}), flush=True)",
            "");

    private static File writeServer() throws IOException {
        File dir = Files.createTempDirectory("ox-stdio").toFile();
        File script = new File(dir, "server.py");
        Files.write(script.toPath(), SERVER.getBytes(StandardCharsets.UTF_8));
        return script;
    }

    private static Process spawn(File script) throws IOException {
        List<String> argv = new ArrayList<>();
        argv.add("python3");
        argv.add(script.getAbsolutePath());
        ProcessBuilder pb = new ProcessBuilder(argv);
        pb.redirectErrorStream(false);   // stderr must not pollute the JSON stream
        return pb.start();
    }

    private static boolean pythonAvailable() {
        try {
            Process p = new ProcessBuilder("python3", "--version").redirectErrorStream(true).start();
            return p.waitFor() == 0;
        } catch (Exception unavailable) {
            return false;
        }
    }

    @Test public void handshakeReturnsRealProtocolVersionAndServerInfo() throws Exception {
        if (!pythonAvailable()) return;   // no python on this host: nothing to prove here
        File script = writeServer();
        try (OxStdioSession session = OxStdioSession.attach(spawn(script))) {
            JSONObject params = new JSONObject()
                    .put("protocolVersion", "2024-11-05")
                    .put("clientInfo", new JSONObject().put("name", "ox").put("version", "1.0.5"))
                    .put("capabilities", new JSONObject());
            JSONObject result = session.call("initialize", params, 10_000);

            // Version comes from the server's answer, not from a constant we invented.
            assertEquals("2024-11-05", result.getString("protocolVersion"));
            assertEquals("fake-mcp", result.getJSONObject("serverInfo").getString("name"));
            assertEquals("9.9.9", result.getJSONObject("serverInfo").getString("version"));
            assertTrue(result.getJSONObject("capabilities").has("tools"));
        }
    }

    @Test public void bannerLineOnStdoutIsSkippedNotTreatedAsProtocol() throws Exception {
        if (!pythonAvailable()) return;
        File script = writeServer();
        try (OxStdioSession session = OxStdioSession.attach(spawn(script))) {
            // The server prints "mcp-server starting" before any JSON. If the
            // session treated that as a response it would fail to parse or hang.
            JSONObject result = session.call("initialize",
                    new JSONObject().put("protocolVersion", "2024-11-05"), 10_000);
            assertEquals("2024-11-05", result.getString("protocolVersion"));
        }
    }

    @Test public void toolsListAndCallRoundTripOverRealPipes() throws Exception {
        if (!pythonAvailable()) return;
        File script = writeServer();
        try (OxStdioSession session = OxStdioSession.attach(spawn(script))) {
            session.call("initialize", new JSONObject().put("protocolVersion", "2024-11-05"), 10_000);

            JSONObject listed = session.call("tools/list", new JSONObject(), 10_000);
            JSONArray tools = listed.getJSONArray("tools");
            assertEquals(1, tools.length());
            assertEquals("echo", tools.getJSONObject(0).getString("name"));

            JSONObject called = session.call("tools/call",
                    new JSONObject().put("name", "echo")
                            .put("arguments", new JSONObject().put("text", "hello")), 10_000);
            assertEquals("echo:hello",
                    called.getJSONArray("content").getJSONObject(0).getString("text"));
        }
    }

    @Test public void unknownMethodSurfacesAsRpcErrorNotSilentSuccess() throws Exception {
        if (!pythonAvailable()) return;
        File script = writeServer();
        try (OxStdioSession session = OxStdioSession.attach(spawn(script))) {
            session.call("initialize", new JSONObject().put("protocolVersion", "2024-11-05"), 10_000);
            try {
                session.call("no/such/method", new JSONObject(), 10_000);
                fail("unknown method must throw, not return an empty result");
            } catch (IOException expected) {
                assertTrue(expected.getMessage(), expected.getMessage().contains("-32601"));
                assertTrue(expected.getMessage(), expected.getMessage().contains("method not found"));
            }
        }
    }

    @Test public void timeoutIsReportedInsteadOfHangingForever() throws Exception {
        // A server that reads but never answers.
        File dir = Files.createTempDirectory("ox-stdio-silent").toFile();
        File script = new File(dir, "silent.py");
        Files.write(script.toPath(),
                "import sys\nfor line in sys.stdin:\n    pass\n".getBytes(StandardCharsets.UTF_8));
        if (!pythonAvailable()) return;
        try (OxStdioSession session = OxStdioSession.attach(spawn(script))) {
            long started = System.currentTimeMillis();
            try {
                session.call("initialize", new JSONObject(), 1_200);
                fail("a silent server must time out");
            } catch (IOException expected) {
                assertTrue(expected.getMessage(), expected.getMessage().contains("timeout"));
            }
            long elapsed = System.currentTimeMillis() - started;
            assertTrue("timed out too fast: " + elapsed, elapsed >= 1_000);
            assertTrue("did not respect the deadline: " + elapsed, elapsed < 15_000);
        }
    }

    @Test public void serverExitIsReportedWithStderrHint() throws Exception {
        File dir = Files.createTempDirectory("ox-stdio-die").toFile();
        File script = new File(dir, "die.py");
        Files.write(script.toPath(),
                ("import sys\nsys.stderr.write('boom: cannot start\\n')\nsys.stderr.flush()\nsys.exit(3)\n")
                        .getBytes(StandardCharsets.UTF_8));
        if (!pythonAvailable()) return;
        try (OxStdioSession session = OxStdioSession.attach(spawn(script))) {
            try {
                session.call("initialize", new JSONObject(), 5_000);
                fail("a dead server must not answer");
            } catch (IOException expected) {
                String message = expected.getMessage();
                assertTrue(message, message.contains("server exited")
                        || message.contains("server closed stdout"));
                // stderr is carried into the error so the cause is visible.
                assertTrue(message, message.contains("boom"));
            }
        }
    }

    @Test public void closeReleasesTheOwnedProcess() throws Exception {
        if (!pythonAvailable()) return;
        File script = writeServer();
        Process process = spawn(script);
        OxStdioSession session = OxStdioSession.attach(process);
        session.call("initialize", new JSONObject().put("protocolVersion", "2024-11-05"), 10_000);
        assertTrue(session.alive());

        session.close();
        assertFalse(session.alive());
        assertTrue("process must be gone after close", process.waitFor(5, java.util.concurrent.TimeUnit.SECONDS));
        assertFalse(process.isAlive());

        // Closing twice must not throw.
        session.close();
    }

    @Test public void closedSessionRefusesFurtherCalls() throws Exception {
        if (!pythonAvailable()) return;
        File script = writeServer();
        OxStdioSession session = OxStdioSession.attach(spawn(script));
        session.call("initialize", new JSONObject().put("protocolVersion", "2024-11-05"), 10_000);
        session.close();
        try {
            session.call("tools/list", new JSONObject(), 5_000);
            fail("a closed session must refuse calls");
        } catch (IOException expected) {
            assertTrue(expected.getMessage(), expected.getMessage().contains("closed"));
        }
    }
}
