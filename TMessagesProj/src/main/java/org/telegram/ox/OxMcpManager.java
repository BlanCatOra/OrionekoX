package org.telegram.ox;

import android.content.Context;
import android.net.Uri;

import org.json.JSONArray;
import org.json.JSONObject;

import java.io.BufferedReader;
import java.io.File;
import java.io.FileOutputStream;
import java.io.InputStreamReader;
import java.net.HttpURLConnection;
import java.net.URL;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.Collection;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.UUID;
import java.util.concurrent.ConcurrentHashMap;

/**
 * Remote MCP (Model Context Protocol) client + tool bridge, compatible with the servers of
 * the Operit/Operit2 plugin ecosystem. Speaks the Streamable HTTP transport (JSON-RPC 2.0
 * over POST, responses as JSON or SSE); each configured server's tools are merged into the
 * agent tool registry next to the built-ins, so any agent can call them through the normal
 * permission-gated tool loop.
 */
public class OxMcpManager {

    public static class McpServer {
        public String id;
        public String name;
        public String url;
        public boolean enabled = true;
        public String headersJson = "";   // optional extra headers, e.g. {"Authorization":"Bearer x"}
        /**
         * 传输方式：{@code http}（默认，Streamable HTTP）或 {@code stdio}
         * （容器内常驻子进程）。
         */
        public String transport = "http";
        /** stdio 传输要执行的容器内命令；http 传输忽略。 */
        public String command = "";
        // runtime state
        public volatile String sessionId;
        public volatile int toolCount = -1;      // -1 = never refreshed
        public volatile String lastError;

        public McpServer() {}

        public McpServer(String name, String url) {
            this.id = "mcp" + UUID.randomUUID().toString().substring(0, 8);
            this.name = name;
            this.url = url;
        }

        JSONObject toJson() throws Exception {
            JSONObject o = new JSONObject();
            o.put("id", id);
            o.put("name", name);
            o.put("url", url);
            o.put("enabled", enabled);
            // L-02：headers 里常有 Authorization: Bearer xxx，明文落盘等于把
            // token 交给任何能读 files/ 的人（root、备份、adb pull）。
            // 用 OxVault（Android Keystore 里的 AES-256/GCM）包一层，
            // 存成 "ox1:..."。已经包过的不重复包。
            String headers = headersJson == null ? "" : headersJson;
            if (!headers.isEmpty() && !OxVault.isWrapped(headers)) {
                // OxVault.wrap 失败时返回 null（它自己 catch 了异常），
                // 不会抛。所以要判 null，否则 o.put 会把 null 写成字符串
                // "null"，下次 fromJson 读出来是个坏 JSON。
                String wrapped = OxVault.wrap(headers);
                if (wrapped == null) {
                    // Keystore 不可用（极少数机型/降级场景）时宁可不存，
                    // 也不要退回明文。
                    OxRuntime.w("OxMcp: vault unavailable, headers not persisted", null);
                    wrapped = "";
                }
                headers = wrapped;
            }
            o.put("headers", headers);
            // transport 和 command 必须一起存。
            //
            // 原来这两项只存在内存里：保存后重启，transport 退回默认 http，
            // 然后拿 stdio:// 去 new URL() —— 报 "unknown protocol: stdio"，
            // 用户看到的是「失败」两个字，配置看起来没错但永远连不上。
            o.put("transport", transport == null || transport.isEmpty() ? "http" : transport);
            o.put("command", command == null ? "" : command);
            return o;
        }

        static McpServer fromJson(JSONObject o) throws Exception {
            McpServer s = new McpServer();
            s.id = o.optString("id");
            s.name = o.optString("name");
            s.url = o.optString("url");
            s.enabled = o.optBoolean("enabled", true);
            // L-02：解封。旧版本存的是明文（没有 ox1: 前缀），照原样读，
            // 下次 persist 时会自动升级成加密形式。
            String storedHeaders = o.optString("headers", "");
            if (OxVault.isWrapped(storedHeaders)) {
                try {
                    storedHeaders = OxVault.unwrap(storedHeaders);
                } catch (Exception vaultUnavailable) {
                    OxRuntime.w("OxMcp: vault unavailable, headers dropped", null);
                    storedHeaders = "";
                }
            }
            s.headersJson = storedHeaders;
            s.transport = o.optString("transport", "http");
            if (s.transport == null || s.transport.isEmpty()) s.transport = "http";
            s.command = o.optString("command", "");
            return s;
        }
    }

    /** A remote MCP tool surfaced as a local OxTool. */
    public static class McpTool extends OxTool.Completing {
        public final McpServer server;
        public final String toolName;
        public final String desc;
        public final JSONObject inputSchema;

        McpTool(McpServer server, String name, String desc, JSONObject schema) {
            this.server = server;
            this.toolName = name;
            this.desc = desc == null ? "" : desc;
            this.inputSchema = schema == null ? new JSONObject() : schema;
        }

        @Override public String name() { return toolName; }
        @Override public String description() {
            return desc.isEmpty() ? ("MCP tool from " + server.name) : desc;
        }
        @Override public String defaultPolicy() { return POLICY_ASK; }
        @Override public JSONObject parameters() { return inputSchema; }
        @Override public String execute(JSONObject args) throws Exception {
            return callTool(server, toolName, args == null ? new JSONObject() : args);
        }
        @Override public OxToolResult executeResultWithAgent(JSONObject args,OxAgent agent) {
            return callToolResult(server, toolName, args == null ? new JSONObject() : args);
        }
    }

    private static final Object IO_LOCK = new Object();
    private static final List<McpServer> servers = new ArrayList<>();
    private static final Map<String, OxTool> mcpTools = new ConcurrentHashMap<>();
    /** stdio 传输的常驻会话，按 server id 复用。 */
    private static final Map<String, OxStdioSession> stdioSessions = new ConcurrentHashMap<>();
    private static volatile boolean loaded;

    // ---------------- store ----------------

    private static File storeFile() {
        return new File(new File(OxRuntime.app().getFilesDir(), "oxmcp"), "servers.json");
    }

    public static synchronized List<McpServer> getServers() {
        loadIfNeeded();
        return servers;
    }

    /** Writes {mcpServers:{name:{type,url,isActive}}} without headers or secrets. */
    public static int exportJson(Context ctx, Uri uri) throws Exception {
        if (ctx == null || uri == null) throw new IllegalArgumentException("missing uri");
        List<McpServer> list = getServers();
        JSONObject map = new JSONObject();
        java.util.HashSet<String> used = new java.util.HashSet<>();
        int count = 0;
        for (McpServer s : list) {
            if (s == null || s.url == null || !s.url.startsWith("http")) continue;
            String base = s.name == null ? "" : s.name.trim();
            if (base.isEmpty()) base = "MCP";
            String key = base;
            int n = 2;
            while (!used.add(key)) key = base + " " + (n++);
            JSONObject c = new JSONObject();
            c.put("type", "streamableHttp");
            c.put("url", s.url);
            c.put("isActive", s.enabled);
            map.put(key, c);
            count++;
        }
        if (count == 0) throw new IllegalStateException("no servers to export");
        JSONObject root = new JSONObject();
        root.put("mcpServers", map);
        java.io.OutputStream out = ctx.getContentResolver().openOutputStream(uri);
        if (out == null) throw new IllegalStateException("cannot open output");
        try {
            out.write(root.toString().getBytes(StandardCharsets.UTF_8));
        } finally {
            out.close();
        }
        return count;
    }

    /**
     * 从一份 {mcpServers:{name:{type,url,isActive,headers}}} 的 JSON 导入服务器。
     *
     * <p>逻辑原本写在 Telegram 侧的 OxMcpActivity 里。L3 会删掉那个页面，
     * 所以搬到这里，界面层只负责选文件。
     *
     * <p>跳过规则：
     * <ul>
     *   <li>{@code type=stdio} 或只有 {@code command} 没有 url —— 本地进程型，
     *       本 app 跑不了</li>
     *   <li>url 不是 http(s) —— 不支持的传输</li>
     *   <li>url 已存在 —— 去重</li>
     * </ul>
     *
     * @return 实际新增的条数
     */
    public static int importJson(Context ctx, Uri uri) throws Exception {
        if (ctx == null || uri == null) throw new IllegalArgumentException("missing uri");
        java.io.InputStream in = ctx.getContentResolver().openInputStream(uri);
        if (in == null) throw new IllegalStateException("cannot open input");
        String raw;
        try {
            java.io.ByteArrayOutputStream bos = new java.io.ByteArrayOutputStream();
            byte[] buf = new byte[8192];
            int n;
            while ((n = in.read(buf)) > 0 && bos.size() < 256 * 1024) {
                bos.write(buf, 0, Math.min(n, 256 * 1024 - bos.size()));
            }
            raw = new String(bos.toByteArray(), StandardCharsets.UTF_8);
        } finally {
            in.close();
        }

        List<McpServer> add = new ArrayList<>();
        java.util.HashSet<String> urls = new java.util.HashSet<>();
        for (McpServer s : getServers()) {
            if (s.url != null) urls.add(s.url);
        }

        JSONObject root = new JSONObject(raw);
        JSONObject servers = root.optJSONObject("mcpServers");
        if (servers == null) servers = root;

        java.util.Iterator<String> keys = servers.keys();
        while (keys.hasNext()) {
            String name = keys.next();
            JSONObject c = servers.optJSONObject(name);
            if (c == null) continue;
            String type = c.optString("type", "").toLowerCase();
            String url = c.optString("url", c.optString("baseUrl", "")).trim();
            if (type.equals("stdio") || (type.isEmpty() && c.has("command") && url.isEmpty())) {
                continue;
            }
            if (!(url.startsWith("http://") || url.startsWith("https://"))) continue;
            if (!urls.add(url)) continue;
            McpServer s = new McpServer(name, url);
            JSONObject headers = c.optJSONObject("headers");
            if (headers != null) s.headersJson = headers.toString();
            s.enabled = !c.optBoolean("disabled", false) && c.optBoolean("isActive", true);
            add.add(s);
        }

        int added = 0;
        for (McpServer s : add) {
            saveServer(s);
            added++;
        }
        return added;
    }

    private static void loadIfNeeded() {
        if (loaded) return;
        synchronized (OxMcpManager.class) {
            if (loaded) return;
            loaded = true;
            try {
                File f = storeFile();
                if (!f.exists()) return;
                JSONArray arr = new JSONArray(readFile(f));
                for (int i = 0; i < arr.length(); i++) {
                    McpServer s = McpServer.fromJson(arr.getJSONObject(i));
                    // stdio 服务器没有 http url，只有 command；按 transport 判断
                    // 该有什么，不要一律要求 url。
                    boolean usable = s.id != null && !s.id.isEmpty()
                            && ("stdio".equals(s.transport)
                                ? s.command != null && !s.command.trim().isEmpty()
                                : s.url != null && !s.url.isEmpty());
                    if (usable) servers.add(s);
                }
            } catch (Exception e) {
                OxRuntime.e("OxMcp", e);
            }
        }
    }

    public static void saveServer(McpServer s) {
        loadIfNeeded();
        synchronized (servers) {
            boolean found = false;
            for (int i = 0; i < servers.size(); i++) {
                if (servers.get(i).id.equals(s.id)) {
                    servers.set(i, s);
                    found = true;
                    break;
                }
            }
            if (!found) servers.add(s);
        }
        persist();
    }

    public static void deleteServer(String id) {
        loadIfNeeded();
        synchronized (servers) {
            servers.removeIf(s -> s.id.equals(id));
        }
        persist();
        synchronized (mcpTools) {
            mcpTools.values().removeIf(t -> t instanceof McpTool && ((McpTool) t).server.id.equals(id));
        }
    }

    private static void persist() {
        try {
            File f = storeFile();
            f.getParentFile().mkdirs();
            JSONArray arr = new JSONArray();
            synchronized (servers) {
                for (McpServer s : servers) arr.put(s.toJson());
            }
            try (FileOutputStream out = new FileOutputStream(f)) {
                out.write(arr.toString().getBytes(StandardCharsets.UTF_8));
            }
        } catch (Exception e) {
            OxRuntime.e("OxMcp", e);
        }
    }

    // ---------------- refresh (initialize + tools/list) ----------------

    /** Blocking network call - run off the UI thread. Returns a human-readable status. */
    public static String refreshServer(McpServer s) {
        try {
            JSONObject initParams = new JSONObject();
            initParams.put("protocolVersion", "2025-03-26");
            initParams.put("capabilities", new JSONObject());
            JSONObject clientInfo = new JSONObject();
            clientInfo.put("name", "OrionekoX");
            clientInfo.put("version", "0.2.0");
            initParams.put("clientInfo", clientInfo);
            JSONObject init = rpc(s, "initialize", initParams, 15_000, 20_000);
            JSONObject serverInfo = init.optJSONObject("serverInfo");
            String serverName = serverInfo == null ? "?" : serverInfo.optString("name", "?");
            try {
                rpcNotify(s, "notifications/initialized", 10_000);
            } catch (Exception t) {
                org.telegram.ox.OxLog.e("OxMcpManager", "解析 JSON 失败", t);
                // some servers accept initialize without the notification; ignore failures
            }
            JSONObject toolsRes = rpc(s, "tools/list", new JSONObject(), 15_000, 30_000);
            JSONArray tools = toolsRes.optJSONArray("tools");
            int n = tools == null ? 0 : tools.length();

            List<OxTool> found = new ArrayList<>();
            for (int i = 0; i < n; i++) {
                JSONObject t = tools.getJSONObject(i);
                String name = t.optString("name", "");
                if (name.isEmpty()) continue;
                found.add(new McpTool(s, name, t.optString("description", ""), t.optJSONObject("inputSchema")));
            }
            synchronized (mcpTools) {
                mcpTools.values().removeIf(t -> t instanceof McpTool && ((McpTool) t).server.id.equals(s.id));
                for (OxTool t : found) mcpTools.put(uniqueName(t.name()), t);
            }
            s.toolCount = found.size();
            s.lastError = null;
            return s.name + " (" + serverName + "): " + found.size() + " tools";
        } catch (Exception e) {
            s.lastError = e.getMessage() == null ? e.getClass().getSimpleName() : e.getMessage();
            s.toolCount = 0;
            return "error: " + s.lastError;
        }
    }

    private static String uniqueName(String base) {
        if (!mcpTools.containsKey(base) && !OxBuiltinTools.ALL.containsKey(base)) return base;
        int i = 2;
        while (mcpTools.containsKey(base + "_" + i)) i++;
        return base + "_" + i;
    }

    private static void rebuildToolMap() {
        // reserved for future bulk invalidation
    }

    /** Once per process: background-refresh enabled servers so their tools exist
     *  without the user having to open the MCP page first. */
    private static volatile boolean autoRefreshStarted;

    public static void ensureRefreshedAsync() {
        loadIfNeeded();
        if (autoRefreshStarted) return;
        synchronized (OxMcpManager.class) {
            if (autoRefreshStarted) return;
            autoRefreshStarted = true;
            boolean any = false;
            synchronized (servers) {
                for (McpServer s : servers) {
                    if (s.enabled) any = true;
                }
            }
            if (!any) return;
            new Thread(() -> {
                for (McpServer s : getServers()) {
                    if (s.enabled) refreshServer(s);
                }
            }, "ox-mcp-refresh").start();
        }
    }

    public static boolean hasEnabledServers() {
        loadIfNeeded();
        synchronized (servers) {
            for (McpServer s : servers) {
                if (s.enabled) return true;
            }
        }
        return false;
    }

    /** Blocking refresh of every enabled server. Call from a worker thread only. */
    public static void refreshEnabledServersSync() {
        loadIfNeeded();
        for (McpServer s : getServers()) {
            if (s.enabled) refreshServer(s);
        }
    }

    // ---------------- tool call ----------------

    static String callTool(McpServer s, String tool, JSONObject args) throws Exception {
        OxToolResult result = callToolResult(s, tool, args);
        if (result.failed()) throw new IllegalStateException(result.output);
        return result.output;
    }

    /**
     * 按 MCP 规范执行工具，保留协议事实。
     *
     * <p>三件事以前是错的：
     * <ul>
     *   <li>{@code isError} 被转成异常，状态和结构化内容一起丢了。现在它是
     *       FAILED，正文保留服务端原文。</li>
     *   <li>{@code contentToText} 只取 {@code type=text}，image/resource
     *       被静默丢掉。现在非文本内容保留成可读占位，并记下类型。</li>
     *   <li>{@code structuredContent} 只在文本为空时才用。现在它总是保留，
     *       文本和结构化并列，不互相覆盖。</li>
     * </ul>
     *
     * <p>客户端的 {@code _meta} 不发给模型：那是客户端与服务端之间的
     * 元数据，不是模型该看到的内容。
     */
    static OxToolResult callToolResult(McpServer s, String tool, JSONObject args) {
        JSONObject params = new JSONObject();
        try {
            params.put("name", tool);
            params.put("arguments", args == null ? new JSONObject() : args);
            JSONObject res = rpc(s, "tools/call", params, 15_000, 120_000);
            String text = contentToText(res);
            String structured = structuredToText(res);
            String body = text;
            if (!structured.isEmpty()) {
                body = body.isEmpty() ? structured : body + "\n" + structured;
            }
            if (body.isEmpty()) body = "(empty result)";
            boolean isError = res.has("isError") && res.optBoolean("isError");
            if (isError) {
                // 服务端明确说这是错误：状态是 FAILED，正文保留原文，
                // 不能因为正文看起来正常就当成成功。
                return OxToolResult.failed(body, "mcp_isError");
            }
            return OxToolResult.succeeded(body);
        } catch (Throwable failure) {
            // 传输/协议层失败与「服务端说这是错误」是两回事，来源分开记。
            return OxToolResult.failed("error: MCP 调用失败: " + failure, "mcp_transport");
        }
    }

    /**
     * 把 content 数组转成文本。
     *
     * <p>文本原样保留；图片、音频、资源这类非文本内容写成带类型的占位，
     * 让模型知道「这里有一张图」而不是以为什么都没有。占位里带上 MIME
     * 和大小，不塞原始 base64（会撑爆上下文）。
     */
    private static String contentToText(JSONObject result) {
        StringBuilder sb = new StringBuilder();
        JSONArray content = result.optJSONArray("content");
        if (content == null) return "";
        for (int i = 0; i < content.length(); i++) {
            JSONObject c = content.optJSONObject(i);
            if (c == null) continue;
            String type = c.optString("type", "");
            if (sb.length() > 0) sb.append('\n');
            if ("text".equals(type)) {
                sb.append(c.optString("text", ""));
            } else if ("image".equals(type)) {
                sb.append("[image ").append(c.optString("mimeType", "unknown"));
                String data = c.optString("data", "");
                if (!data.isEmpty()) sb.append(", base64 ").append(data.length()).append(" chars");
                sb.append(']');
            } else if ("audio".equals(type)) {
                sb.append("[audio ").append(c.optString("mimeType", "unknown")).append(']');
            } else if ("resource".equals(type)) {
                JSONObject resource = c.optJSONObject("resource");
                sb.append("[resource ");
                if (resource != null) {
                    sb.append(resource.optString("uri", ""));
                    String mime = resource.optString("mimeType", "");
                    if (!mime.isEmpty()) sb.append(", ").append(mime);
                }
                sb.append(']');
            } else if ("resource_link".equals(type)) {
                sb.append("[resource_link ").append(c.optString("uri", "")).append(']');
            } else {
                // 未知类型不丢：把类型名和原始 JSON 保留下来。
                sb.append('[').append(type.isEmpty() ? "unknown" : type).append("] ");
                sb.append(c.toString());
            }
        }
        return sb.toString();
    }

    /** structuredContent 总是保留，不与文本互相覆盖。 */
    private static String structuredToText(JSONObject result) {
        JSONObject structured = result.optJSONObject("structuredContent");
        if (structured == null) return "";
        return "structuredContent: " + structured.toString();
    }

    /**
     * stdio 传输的 JSON-RPC。
     *
     * <p>会话按 server id 复用：同一个 MCP 服务不该每次调用都重启进程。
     * 进程死了就丢掉重建一次，重建还失败就明确报错。
     */
    /**
     * N-03：stdio 进程崩溃后最多自动重启几次。
     *
     * <p>3 次是任务要求的上限。超过就标记「连接失败」，不再无限重试——
     * 无限重试会把一个坏掉的命令变成 CPU 炸弹。
     */
    private static final int MAX_STDIO_RESTARTS = 3;

    private static JSONObject rpcStdio(McpServer s, String method, JSONObject params, int readTimeout)
            throws Exception {
        if (s.command == null || s.command.trim().isEmpty()) {
            throw new IllegalStateException("stdio MCP 服务没有配置命令");
        }
        long timeout = readTimeout > 0 ? readTimeout : OxStdioSession.DEFAULT_TIMEOUT_MS;
        Exception lastFailure = null;

        // N-03：崩溃 → 自动重启（最多 3 次）→ 仍失败则标记连接失败。
        for (int attempt = 0; attempt <= MAX_STDIO_RESTARTS; attempt++) {
            OxStdioSession session = stdioSessions.get(s.id);
            if (session == null || !session.alive()) {
                if (session != null) {
                    session.close();
                    stdioSessions.remove(s.id);
                }
                try {
                    session = OxStdioSession.start(s.command, OxStdioSession.DEFAULT_TIMEOUT_MS);
                    stdioSessions.put(s.id, session);
                    mcpLog("start " + s.id + " attempt=" + attempt);
                } catch (Exception startFailure) {
                    lastFailure = startFailure;
                    mcpLog("start-failed " + s.id + " attempt=" + attempt
                            + " err=" + startFailure.getMessage());
                    if (attempt >= MAX_STDIO_RESTARTS) break;
                    continue;
                }
            }
            try {
                JSONObject result = session.call(method, params, timeout);
                mcpLog("ok " + s.id + " " + method + " attempt=" + attempt);
                return result;
            } catch (java.io.IOException failure) {
                // 会话坏了：关掉，下一轮重建。
                lastFailure = failure;
                mcpLog("io-failed " + s.id + " " + method + " attempt=" + attempt
                        + " err=" + failure.getMessage());
                session.close();
                stdioSessions.remove(s.id);
                if (attempt >= MAX_STDIO_RESTARTS) break;
            }
        }

        // 重试用尽：标记连接失败，不再重试。
        s.lastError = "连接失败（已重试 " + MAX_STDIO_RESTARTS + " 次）："
                + (lastFailure == null ? "未知错误" : lastFailure.getMessage());
        mcpLog("gave-up " + s.id + " " + method + " err=" + s.lastError);
        if (lastFailure instanceof Exception) throw lastFailure;
        throw new java.io.IOException(s.lastError);
    }

    /**
     * N-03：MCP 请求/响应日志。
     *
     * <p>写到 {@code files/logs/mcp.log}。失败不影响主流程——
     * 日志写不进去不该让 MCP 调用也失败。
     */
    private static void mcpLog(String line) {
        try {
            java.io.File dir = new java.io.File(OxRuntime.app().getFilesDir(), "logs");
            if (!dir.exists()) dir.mkdirs();
            java.io.File f = new java.io.File(dir, "mcp.log");
            // 超过 1MB 就滚一次，避免无限增长
            if (f.exists() && f.length() > 1024 * 1024) {
                java.io.File old = new java.io.File(dir, "mcp.log.1");
                if (old.exists()) old.delete();
                f.renameTo(old);
            }
            String stamp = new java.text.SimpleDateFormat("yyyy-MM-dd HH:mm:ss",
                    java.util.Locale.US).format(new java.util.Date());
            try (java.io.FileOutputStream out = new java.io.FileOutputStream(f, true)) {
                out.write((stamp + " " + line + "\n").getBytes("UTF-8"));
            }
        } catch (Throwable ignored) {
            // 日志失败不影响调用
        }
    }

    /** 关掉所有 stdio 会话。进程退出或用户停用服务时调用。 */
    public static void closeStdioSessions() {
        for (OxStdioSession session : stdioSessions.values()) {
            try {
                session.close();
            } catch (Throwable ignored) {
            }
        }
        stdioSessions.clear();
    }

    // ---------------- JSON-RPC over Streamable HTTP ----------------

    private static JSONObject rpc(McpServer s, String method, JSONObject params, int connectTimeout, int readTimeout) throws Exception {
        if ("stdio".equals(s.transport)) {
            return rpcStdio(s, method, params, readTimeout);
        }
        int id = nextId();
        JSONObject req = new JSONObject();
        req.put("jsonrpc", "2.0");
        req.put("id", id);
        req.put("method", method);
        req.put("params", params);
        JSONObject resp = post(s, req, connectTimeout, readTimeout);
        if (resp.has("error")) {
            JSONObject err = resp.getJSONObject("error");
            throw new IllegalStateException("MCP " + method + " error " + err.opt("code") + ": " + err.opt("message"));
        }
        JSONObject result=resp.optJSONObject("result");
        if(result==null)throw new IllegalStateException("MCP "+method+" response has no result object");
        return result;
    }

    private static void rpcNotify(McpServer s, String method, int timeout) throws Exception {
        JSONObject req = new JSONObject();
        req.put("jsonrpc", "2.0");
        req.put("method", method);
        post(s, req, timeout, timeout);
    }

    private static final java.util.concurrent.atomic.AtomicInteger IDS = new java.util.concurrent.atomic.AtomicInteger(1);

    private static int nextId() {
        return IDS.getAndIncrement();
    }

    private static JSONObject post(McpServer s, JSONObject body, int connectTimeout, int readTimeout) throws Exception {
        synchronized (IO_LOCK) {  // keep per-server sessions coherent; volume is tiny
            HttpURLConnection conn = null;
            try {
                conn = (HttpURLConnection) new URL(s.url).openConnection();
                conn.setRequestMethod("POST");
                conn.setRequestProperty("Content-Type", "application/json");
                conn.setRequestProperty("Accept", "application/json, text/event-stream");
                if (s.sessionId != null) {
                    conn.setRequestProperty("Mcp-Session-Id", s.sessionId);
                }
                if (s.headersJson != null && !s.headersJson.trim().isEmpty()) {
                    JSONObject hs = new JSONObject(s.headersJson);
                    for (java.util.Iterator<String> it = hs.keys(); it.hasNext(); ) {
                        String k = it.next();
                        conn.setRequestProperty(k, hs.optString(k, ""));
                    }
                }
                conn.setConnectTimeout(connectTimeout);
                conn.setReadTimeout(readTimeout);
                conn.setDoOutput(true);
                conn.getOutputStream().write(body.toString().getBytes(StandardCharsets.UTF_8));
                int code = conn.getResponseCode();
                if (code >= 300) {
                    String err = readAll(conn.getErrorStream());
                    throw new IllegalStateException("HTTP " + code + (err.isEmpty() ? "" : " " + err.substring(0, Math.min(err.length(), 200))));
                }
                String sid = conn.getHeaderField("Mcp-Session-Id");
                if (sid != null && !sid.isEmpty()) {
                    s.sessionId = sid;
                }
                String ctype = conn.getHeaderField("Content-Type");
                String raw = readAll(conn.getInputStream());
                if (raw.isEmpty()) {
                    return new JSONObject();   // notification / 202 accepted
                }
                if (ctype != null && ctype.contains("text/event-stream")) {
                    // take the first JSON data: line that carries an id/result/error
                    for (String line : raw.split("\n")) {
                        if (!line.startsWith("data:")) continue;
                        String payload = line.substring(5).trim();
                        if (payload.isEmpty()) continue;
                        JSONObject o = new JSONObject(payload);
                        if (o.has("result") || o.has("error") || o.has("method")) return o;
                    }
                    throw new IllegalStateException("SSE response without a result frame");
                }
                return new JSONObject(raw);
            } finally {
                if (conn != null) conn.disconnect();
            }
        }
    }

    // ---------------- unified registry (builtin + MCP) ----------------

    /**
     * 当前 Agent 能看到的全部工具：内置 + 已启用的 MCP 远端。
     *
     * <p>原来这里按「有没有登录 Telegram」过滤 {@code tg_*} 系列。
     * L3 之后没有 Telegram 会话也没有 tg_* 工具，过滤条件一并去掉。
     */
    public static Collection<OxTool> tools() {
        loadIfNeeded();
        Map<String, OxTool> out = new LinkedHashMap<>();
        for (OxTool t : OxBuiltinTools.ALL.values()) {
            out.put(t.name(), t);
        }
        synchronized (mcpTools) {
            for (OxTool t : mcpTools.values()) out.put(t.name(), t);
        }
        return out.values();
    }

    public static OxTool lookup(String name) {
        for (OxTool t : tools()) {
            if (t.name().equals(name)) return t;
        }
        return null;
    }

    public static int mcpToolCount() {
        synchronized (mcpTools) {
            return mcpTools.size();
        }
    }

    // ---------------- io ----------------

    private static String readFile(File f) throws Exception {
        try (BufferedReader r = new BufferedReader(new InputStreamReader(new java.io.FileInputStream(f), StandardCharsets.UTF_8))) {
            StringBuilder sb = new StringBuilder();
            String line;
            while ((line = r.readLine()) != null) sb.append(line);
            return sb.toString();
        }
    }

    private static String readAll(java.io.InputStream in) {
        if (in == null) return "";
        try (BufferedReader r = new BufferedReader(new InputStreamReader(in, StandardCharsets.UTF_8))) {
            StringBuilder sb = new StringBuilder();
            String line;
            while ((line = r.readLine()) != null) sb.append(line).append('\n');
            return sb.toString();
        } catch (Exception e) {
            return "";
        }
    }
}
