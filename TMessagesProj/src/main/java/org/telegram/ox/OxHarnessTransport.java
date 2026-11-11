package org.telegram.ox;


import androidx.annotation.NonNull;

import org.json.JSONArray;
import org.json.JSONObject;

import java.io.BufferedReader;
import java.io.ByteArrayOutputStream;
import java.io.InputStream;
import java.io.File;
import java.io.FileInputStream;
import java.io.InputStreamReader;
import java.io.OutputStream;
import java.net.HttpURLConnection;
import java.net.Proxy;
import java.net.URL;
import java.nio.charset.StandardCharsets;
import java.util.Map;
import java.util.concurrent.ConcurrentHashMap;

/**
 * Client for tools/ox-harness-bridge.py. The bridge owns the external harness
 * process and its native session; this class only moves normalized events into
 * the chat. No local model call and no local compact are involved for external
 * harnesses. If the bridge is missing or unreachable the caller must show that
 * as an error, never as a successful turn.
 */
public class OxHarnessTransport {

    public interface Callback {
        default void onText(String piece) {}
        /** Raw normalized events retain server IDs; never synthesize OpenAI tool protocol. */
        default void onEvent(JSONObject event) {
            if ("tool_call".equals(event.optString("type"))) onToolCall(event.optString("name", "tool"), event.optString("arguments", ""));
            else if ("tool_result".equals(event.optString("type"))) onToolResult(event.optString("name", "tool"), event.optString("content", ""), event.optBoolean("is_error"));
        }
        default void onToolCall(String name, String args) {}
        default void onToolResult(String name, String content, boolean error) {}
        default void onStatus(String state, String message) {}
        default void onAttachment(String url, String kind) {}
        default void onContext(JSONObject context) {}
        default void onSession(String nativeSession) {}
        void onError(String message);
        void onDone(String text, String nativeSession);
    }

    public interface HealthCallback {
        /**
         * @param capability 本次握手的**实际**能力；没配置/没探测到就是
         *                   UNCONFIGURED / FAILED，不拿静态枚举冒充
         */
        void onResult(boolean ok, String message, @NonNull OxHarnessCapability capability);
    }

    public interface ContextCallback {
        void onResult(boolean ok, String message);
    }

    private static final Map<String, JSONObject> LAST_CONTEXT = new ConcurrentHashMap<>();
    private static final Map<String, Long> LAST_COMPACT_AT = new ConcurrentHashMap<>();
    private static final int CONNECT_TIMEOUT_MS = 10_000;
    private static final int TURN_READ_TIMEOUT_MS = 900_000;
    private static final int COMPACT_READ_TIMEOUT_MS = 300_000;

    /**
     * 这个 harness 能不能走 host bridge。
     *
     * <p><b>2026-11-12 修</b>：原来只列 4 个（claude / commandcode /
     * opencode / openclaw），但 bridge 侧已经扩到 9 个。结果用户在
     * Agent 里选 hermes / codebuddy / dsh / pi / generic 时，App 报
     * 「还没有可用的接入方式」——bridge 明明支持，App 不认。
     *
     * <p>模拟器实测发现的：把 agent.harness 设成 fake 发消息，
     * 回的是「「fake」还没有可用的接入方式」。
     *
     * <p>现在跟 bridge 的 {@code HARNESSES} 对齐：
     * claude / commandcode / opencode / openclaw /
     * hermes / codebuddy / dsh / pi / generic / fake。
     *
     * <p>不进 bridge 的 4 个（各有通道）：
     * {@code api}（OpenAI 直连）、{@code lan}（内网服务）、
     * {@code oxlinux}（容器 shell）、{@code device}（需传输层）。
     */
    public static boolean supports(String harness) {
        if (harness == null) return false;
        switch (harness) {
            // 原生 CLI harness（各写一个 turn 函数）
            case OxHarnessAdapter.CLAUDE:
            case OxHarnessAdapter.COMMANDCODE:
            case OxHarnessAdapter.OPENCODE:
            case OxHarnessAdapter.OPENCLAW:
            // 通用 CLI 模板 harness（2026-11-12 新增）
            case OxHarnessAdapter.HERMES:
            case OxHarnessAdapter.CODEBUDDY:
            case OxHarnessAdapter.DSH:
            case OxHarnessAdapter.PI:
            case OxHarnessAdapter.GENERIC:
                return true;
            default:
                // fake 是 bridge 的测试 harness，只在 --enable-fake 时可用。
                // App 侧允许它走 bridge——bridge 没开 fake 会返回明确错误，
                // 比 App 直接拒绝好（用户能看到真实原因）。
                return "fake".equals(harness);
        }
    }

    public static boolean isConfigured(OxAgent agent) {
        return agent != null && agent.harnessEndpoint != null
                && !agent.harnessEndpoint.trim().isEmpty();
    }

    @NonNull
    public static OxTransportPolicy.Transport transportOf(@NonNull OxAgent agent) {
        OxTransportPolicy.Transport explicit = null;
        String t = agent.harnessTransport;
        if (t != null && !t.trim().isEmpty()) {
            explicit = OxTransportPolicy.Transport.fromKey(t);
        }
        return OxTransportPolicy.choose(agent.harnessEndpoint, explicit);
    }

    private static String endpoint(OxAgent agent) {
        String base = agent.harnessEndpoint == null ? "" : agent.harnessEndpoint.trim();
        if (!base.startsWith("http://") && !base.startsWith("https://")) {
            base = "http://" + base;
        }
        while (base.endsWith("/")) base = base.substring(0, base.length() - 1);
        return base;
    }

    /**
     * B-08：从 agent 读出鉴权配置。
     *
     * <p>老配置只有 {@code harnessToken}，{@code harnessAuthType} 为空或
     * 未知时按 bearer 处理——行为与改造前一致。
     */
    @NonNull
    static OxAuthConfig authOf(@NonNull OxAgent agent) {
        OxAuthConfig c = new OxAuthConfig();
        String type = agent.harnessAuthType == null
                ? "bearer" : agent.harnessAuthType.trim().toLowerCase(java.util.Locale.ROOT);
        switch (type) {
            case "header":
                c.type = OxAuthConfig.Type.HEADER;
                break;
            case "custom":
                c.type = OxAuthConfig.Type.CUSTOM;
                break;
            case "none":
                c.type = OxAuthConfig.Type.NONE;
                break;
            case "bearer":
            default:
                c.type = OxAuthConfig.Type.BEARER;
                break;
        }
        c.token = agent.harnessToken == null ? "" : agent.harnessToken.trim();
        c.headerName = agent.harnessHeaderName;
        // A-08：key 池。逗号或换行分隔，非空时轮询用池里的 key。
        if (agent.harnessKeyPool != null && !agent.harnessKeyPool.trim().isEmpty()) {
            for (String part : agent.harnessKeyPool.split("[,\n\r]+")) {
                String k = part.trim();
                if (!k.isEmpty()) c.keyPool.add(k);
            }
        }
        // custom headers 存的是 JSON 对象字符串。
        if (agent.harnessCustomHeaders != null && !agent.harnessCustomHeaders.trim().isEmpty()) {
            try {
                org.json.JSONObject o = new org.json.JSONObject(agent.harnessCustomHeaders);
                java.util.Iterator<String> keys = o.keys();
                while (keys.hasNext()) {
                    String k = keys.next();
                    c.customHeaders.put(k, o.optString(k, ""));
                }
            } catch (Throwable ignored) {
                // JSON 坏了就当没有自定义头，validate() 会报出来。
            }
        }
        return c;
    }

    private static HttpURLConnection open(OxAgent agent, String path, String method, int readTimeout)
            throws Exception {
        HttpURLConnection conn = (HttpURLConnection) new URL(endpoint(agent) + path)
                .openConnection(Proxy.NO_PROXY);
        conn.setRequestMethod(method);
        conn.setConnectTimeout(CONNECT_TIMEOUT_MS);
        conn.setReadTimeout(readTimeout);
        conn.setRequestProperty("Accept", "application/x-ndjson, application/json");
        conn.setRequestProperty("Content-Type", "application/json");
        // B-08：按 agent 的鉴权配置组装头，不再硬编码 Bearer。
        //
        // 支持 bearer / header / custom / none 四种；老配置（只有
        // harnessToken）走 bearer，行为不变。
        for (java.util.Map.Entry<String, String> e : authOf(agent).headers().entrySet()) {
            conn.setRequestProperty(e.getKey(), e.getValue());
        }
        if (!"GET".equals(method) && !"DELETE".equals(method)) {
            conn.setDoOutput(true);
        }
        return conn;
    }

    /** Cancels this HTTP turn locally; external tool side effects may already have happened. */
    public static final class Call {
        private volatile boolean cancelled;
        private HttpURLConnection connection;
        private Thread worker;
        public synchronized void cancel() {
            cancelled = true;
            if (worker != null) worker.interrupt();
            if (connection != null) connection.disconnect();
        }
        private synchronized void attach(HttpURLConnection value) throws java.io.InterruptedIOException {
            if (cancelled) { value.disconnect(); throw new java.io.InterruptedIOException("Harness请求已取消"); }
            connection = value;
        }
        private synchronized void detach(HttpURLConnection value) { if (connection == value) connection = null; }
        private void check() throws java.io.InterruptedIOException {
            if (cancelled) throw new java.io.InterruptedIOException("Harness请求已取消");
        }
    }

    public static Call turn(final OxAgent agent, final String owner, final String userId,
            final JSONArray transcript, final String system, final Map<String,OxHarnessAttachment> files, final Callback callback) {
        Call call = new Call();
        call.worker = new Thread(() -> {
            try { runTurn(call, agent, owner, userId, transcript, system, files, callback); }
            catch (Throwable t) {
                if (!call.cancelled) {
                    OxRuntime.e("OxHarnessTransport", t);
                    callback.onError(t.getMessage() == null ? t.getClass().getSimpleName() : t.getMessage());
                }
            }
        }, "ox-harness-turn");
        call.worker.start();
        return call;
    }

    private static void runTurn(Call call, OxAgent agent, String owner, String userId,
            JSONArray transcript, String system, Map<String,OxHarnessAttachment> files, Callback callback) throws Exception {
        if (!isConfigured(agent)) throw new IllegalStateException("Harness 桥接地址未配置");
        boolean retried = false;
        while (true) {
            call.check();
            OxHarnessSessions.Prepared prepared = OxHarnessSessions.prepare(owner, agent, transcript, userId, system);
            String bridge = prepared.bridge;
            if (bridge.isEmpty()) {
                JSONObject session = createSession(call, agent, system);
                bridge = session.getString("session_id");
                OxHarnessSessions.bind(owner, agent, userId, prepared.attempt, bridge, session.optString("native_session", ""));
            }
            call.check();
            if(!files.isEmpty()){
                HttpURLConnection scope=open(agent,"/v1/sessions/"+bridge,"GET",30_000);call.attach(scope);int scopeCode;
                try{scopeCode=scope.getResponseCode();call.check();}
                finally{call.detach(scope);scope.disconnect();}
                if(scopeCode==404&&!retried){OxHarnessSessions.expired(owner,agent,bridge);retried=true;continue;}
                if(scopeCode!=200)throw new java.io.IOException("桥接会话不可用 HTTP "+scopeCode);
            }
            HttpURLConnection conn = open(agent, "/v1/sessions/" + bridge + "/turns", "POST", TURN_READ_TIMEOUT_MS);
            call.attach(conn);
            try {
                JSONObject body=new JSONObject().put("text",prepared.prompt).put("timeout",600);
                JSONArray attached=new JSONArray(),historyFiles=new JSONArray();
                for(int i=0;i<prepared.inputRows.length();i++){
                    String rowId=prepared.inputRows.getString(i);OxHarnessAttachment file=files.get(rowId);
                    if(file==null)continue;
                    if(!rowId.equals(file.messageId)||!OxHarnessConversation.hash(owner+"\0"+rowId).equals(file.source))throw new java.io.IOException("附件消息的对话归属已改变，未继续发送");
                    upload(call,agent,bridge,file,callback);
                    (userId.equals(rowId)?attached:historyFiles).put(new JSONObject().put("id",file.id));
                }
                if(attached.length()>0)body.put("attachments",attached);
                if(historyFiles.length()>0)body.put("history_attachments",historyFiles);
                call.attach(conn); // Upload exchanges have their own handle; the turn now owns cancellation.
                write(conn,body.toString());
                int code = conn.getResponseCode();
                call.check();
                if (code == 404 && !retried) {
                    OxHarnessSessions.expired(owner, agent, bridge);
                    retried = true;
                    continue;
                }
                if (code != 200) throw new java.io.IOException("桥接 HTTP " + code + ": " + clip(readAll(
                        code >= 400 ? conn.getErrorStream() : conn.getInputStream()), 600));
                parseEvents(conn.getInputStream(), owner, agent, userId, prepared.attempt, bridge, call, callback);
                return;
            } finally { call.detach(conn); conn.disconnect(); }
        }
    }

    private static boolean stagingInitialized;
    public static synchronized File stagingDirectory()throws Exception{
        File root=new File(OxRuntime.app().getFilesDir().getCanonicalFile(),"ox-harness-upload-staging");
        if(!root.equals(root.getCanonicalFile()))throw new java.io.IOException("附件暂存目录位置无效");
        if(!stagingInitialized){
            if(root.exists()){
                File[] files=root.listFiles();if(files==null)throw new java.io.IOException("无法检查附件暂存目录");
                for(File file:files){
                    if(file.getName().startsWith("ox-group-input-")&&file.getName().endsWith(".part")){
                        if(!file.equals(file.getCanonicalFile())||!file.isDirectory())throw new java.io.IOException("上次成员附件暂存目录无效");
                        File[] contents=file.listFiles();if(contents==null)throw new java.io.IOException("无法检查成员附件暂存目录");
                        for(File part:contents)if(!part.isFile()||!part.equals(part.getCanonicalFile())||!part.getName().matches("input\\.[a-z0-9]{1,12}|ox-upload-.*\\.part"))throw new java.io.IOException("成员附件暂存目录包含未知内容，未删除");
                        for(File part:contents)if(!part.delete())throw new java.io.IOException("无法清理成员附件暂存副本");
                        if(!file.delete())throw new java.io.IOException("无法清理成员附件暂存目录");
                    }
                    if(file.getName().startsWith("ox-upload-")&&file.getName().endsWith(".part")){
                    if(Thread.currentThread().isInterrupted())throw new java.io.InterruptedIOException("已取消附件准备");
                    if(!file.isFile()||!file.equals(file.getCanonicalFile())||!file.delete())throw new java.io.IOException("无法清理上次中断的附件暂存副本");
                    }
                }
            }
            stagingInitialized=true;
        }
        return root;
    }

    private static void verifyUpload(JSONObject receipt,OxHarnessAttachment expected)throws Exception{
        if(receipt==null||!expected.id.equals(receipt.optString("id"))||!expected.sha256.equals(receipt.optString("sha256"))
                ||!expected.source.equals(receipt.optString("source"))||!expected.name.equals(receipt.optString("name"))
                ||!expected.mime.equals(receipt.optString("mime"))||!expected.kind.equals(receipt.optString("kind"))
                ||expected.bytes!=receipt.optLong("bytes",-1))throw new java.io.IOException("桥接附件校验回执不一致，未继续发送");
    }

    private static void upload(Call call,OxAgent agent,String bridge,OxHarnessAttachment file,Callback callback)throws Exception{
        String path="/v1/sessions/"+bridge+"/attachments/"+file.id;
        HttpURLConnection existing=open(agent,path,"GET",30_000);call.attach(existing);
        try{
            int code=existing.getResponseCode();call.check();
            if(code==200){verifyUpload(new JSONObject(readAll(existing.getInputStream())).optJSONObject("attachment"),file);return;}
            if(code!=404&&code!=409)throw new java.io.IOException("读取桥接附件回执失败 HTTP "+code);
        }finally{call.detach(existing);existing.disconnect();}
        call.check();
        File staged=file.stage(stagingDirectory());HttpURLConnection conn=null;
        try{
            call.check();callback.onStatus("uploading","正在传输附件："+file.name);
            conn=open(agent,path,"PUT",120_000);conn.setFixedLengthStreamingMode(file.bytes);
            conn.setRequestProperty("Content-Type","application/octet-stream");
            conn.setRequestProperty("X-Ox-SHA256",file.sha256);conn.setRequestProperty("X-Ox-Name",file.encodedName());
            conn.setRequestProperty("X-Ox-Mime",file.mime);conn.setRequestProperty("X-Ox-Kind",file.kind);conn.setRequestProperty("X-Ox-Source",file.source);
            call.attach(conn);
            try(InputStream in=new FileInputStream(staged);OutputStream out=conn.getOutputStream()){
                byte[] buffer=new byte[16384];int n;while((n=in.read(buffer))!=-1){call.check();out.write(buffer,0,n);}
            }
            int code=conn.getResponseCode();call.check();
            if(code!=200&&code!=201){
                String detail=clip(readAll(code>=400?conn.getErrorStream():conn.getInputStream()),300);
                if(code==501||code==405)throw new java.io.IOException("当前桥接尚不支持附件流式传输，请更新所连接的桥接程序；原附件已保留。");
                throw new java.io.IOException("桥接附件传输失败 HTTP "+code+"："+detail);
            }
            verifyUpload(new JSONObject(readAll(conn.getInputStream())).optJSONObject("attachment"),file);
        }finally{
            if(conn!=null){call.detach(conn);conn.disconnect();}staged.delete();
        }
    }

    private static void parseEvents(InputStream in, String owner, OxAgent agent, String userId, String attempt, String bridge,
            Call call, Callback callback) throws Exception {
        String nativeSession = "";
        try (BufferedReader reader = new BufferedReader(new InputStreamReader(in, StandardCharsets.UTF_8))) {
            String line;
            while (true) {
                call.check();line=reader.readLine();if(line==null)break;call.check();
                if (line.trim().isEmpty()) continue;
                JSONObject event = new JSONObject(line); // Malformed events cannot silently lose tool history.
                String eventBridge = event.optString("session_id", bridge);
                if (!bridge.equals(eventBridge)) throw new java.io.IOException("Harness事件会话归属不匹配");
                String type = event.optString("type", "");
                if ("session".equals(type)) {
                    nativeSession = event.optString("native_session", nativeSession);
                    OxHarnessSessions.nativeId(owner, agent, bridge, nativeSession);
                    callback.onSession(nativeSession);
                } else if ("text".equals(type)) {
                    String piece = event.optString("text", "");
                    if (!piece.isEmpty()) callback.onText(piece);
                } else if ("tool_call".equals(type) || "tool_result".equals(type)
                        || "command_output".equals(type) || "attachment".equals(type)) {
                    callback.onEvent(event);
                } else if ("status".equals(type)) {
                    callback.onStatus(event.optString("state", ""), event.optString("message", ""));
                } else if ("error".equals(type)) {
                    callback.onError(event.optString("message", "harness error"));
                    return;
                } else if ("done".equals(type)) {
                    nativeSession = event.optString("native_session", nativeSession);
                    OxHarnessSessions.nativeId(owner, agent, bridge, nativeSession);
                    JSONObject ctx = event.optJSONObject("context");
                    if (ctx != null) { LAST_CONTEXT.put(owner + ":" + OxHarnessConversation.binding(agent), ctx); callback.onContext(ctx); }
                    call.check();
                    OxHarnessSessions.generated(owner, agent, userId, attempt, bridge, event.optString("text", ""));
                    call.check();
                    callback.onDone(event.optString("text", ""), nativeSession);
                    return; // done is the terminal boundary, even when the peer keeps the socket open.
                }
            }
        }
        call.check();
        callback.onError("Harness 事件流在 done 之前结束");
    }

    /** True when the harness itself reported that its context should be compacted. */
    public static boolean shouldCompact(String agentId) {
        JSONObject ctx = LAST_CONTEXT.get(agentId);
        if (ctx == null || !ctx.optBoolean("should_compact", false)) return false;
        long last = LAST_COMPACT_AT.getOrDefault(agentId, 0L);
        if (System.currentTimeMillis() - last < 60_000L) return false;
        LAST_COMPACT_AT.put(agentId, System.currentTimeMillis());
        return true;
    }

    public static void context(OxAgent agent, ContextCallback callback) {
        if (!isConfigured(agent)) {
            callback.onResult(false, "未填写桥接地址");
            return;
        }
        new Thread(() -> {
            HttpURLConnection conn = null;
            try {
                String bridge = OxHarnessSessions.read("agent:" + agent.id, agent).bridge;
                if (bridge.isEmpty()) { callback.onResult(false, "暂无私聊会话，请先发一条消息"); return; }
                conn = open(agent, "/v1/sessions/" + bridge + "/context",
                        "GET", 20_000);
                int code = conn.getResponseCode();
                String raw = readAll(code >= 400 ? conn.getErrorStream() : conn.getInputStream());
                if (code != 200) {
                    callback.onResult(false, "HTTP " + code + " · " + clip(raw, 200));
                    return;
                }
                JSONObject obj = new JSONObject(raw);
                JSONObject ctx = obj.optJSONObject("context");
                if (ctx == null || ctx.length() == 0) {
                    callback.onResult(false, "暂无上下文数据，请先发一条消息");
                    return;
                }
                LAST_CONTEXT.put("agent:" + agent.id + ":" + OxHarnessConversation.binding(agent), ctx);
                callback.onResult(true, contextSummary(ctx));
            } catch (Throwable t) {
                OxRuntime.e("OxHarnessTransport", t);
                callback.onResult(false, t.getMessage() == null
                        ? t.getClass().getSimpleName() : t.getMessage());
            } finally {
                if (conn != null) conn.disconnect();
            }
        }, "ox-harness-context").start();
    }

    private static String contextSummary(JSONObject ctx) {
        StringBuilder sb = new StringBuilder();
        long prompt = ctx.optLong("prompt_tokens", -1);
        long budget = ctx.optLong("context_budget", -1);
        if (prompt >= 0 && budget > 0) {
            sb.append(prompt).append(" / ").append(budget).append(" tok");
        } else {
            JSONObject usage = ctx.optJSONObject("usage");
            long in = usage == null ? -1 : firstLong(usage, "input_tokens", "inputTokens", "input");
            long out = usage == null ? -1 : firstLong(usage, "output_tokens", "outputTokens", "output");
            if (in >= 0 || out >= 0) {
                sb.append("in ").append(Math.max(0, in))
                        .append(" · out ").append(Math.max(0, out));
            }
        }
        if (ctx.has("should_compact")) {
            if (sb.length() > 0) sb.append(" · ");
            sb.append(ctx.optBoolean("should_compact") ? "建议 compact" : "无需 compact");
        }
        return sb.length() == 0 ? "已读取，Harness 未提供 token 统计" : sb.toString();
    }

    private static long firstLong(JSONObject o, String... keys) {
        for (String k : keys) {
            if (o.has(k) && !o.isNull(k)) return o.optLong(k, -1);
        }
        return -1;
    }

    private static JSONObject createSession(Call call, OxAgent agent, String system) throws Exception {
        HttpURLConnection conn = null;
        try {
            conn = open(agent, "/v1/sessions", "POST", 30_000);
            call.attach(conn);
            JSONObject body = new JSONObject();
            body.put("harness", agent.harness);
            if (agent.harnessCwd != null && !agent.harnessCwd.trim().isEmpty()) {
                body.put("cwd", agent.harnessCwd.trim());
            }
            if (agent.harnessModel != null && !agent.harnessModel.trim().isEmpty()) {
                body.put("model", agent.harnessModel.trim());
            }
            if (agent.harnessAgent != null && !agent.harnessAgent.trim().isEmpty()) {
                body.put("agent", agent.harnessAgent.trim());
            }
            if (system != null && !system.trim().isEmpty()) {
                body.put("system", system);
            }
            write(conn, body.toString());
            int code = conn.getResponseCode();
            String raw = readAll(code >= 400 ? conn.getErrorStream() : conn.getInputStream());
            if (code != 201 && code != 200) {
                throw new IllegalStateException("创建 Harness 会话失败 HTTP " + code
                        + ": " + clip(raw, 600));
            }
            JSONObject session = new JSONObject(raw).optJSONObject("session");
            if (session == null) throw new IllegalStateException("桥接未返回会话");
            String sid = session.optString("session_id", "");
            if (sid.isEmpty()) throw new IllegalStateException("桥接会话 id 为空");
            call.check();
            return session;
        } finally {
            if (conn != null) { call.detach(conn); conn.disconnect(); }
        }
    }

    /** Runs the harness-native compact through the bridge. Blocking; call from a worker. */
    public static String compact(OxAgent agent) {
        if (!isConfigured(agent) || !supports(agent.harness)) return "transport-not-connected";
        HttpURLConnection conn = null;
        try {
            String bridge = OxHarnessSessions.read("agent:" + agent.id, agent).bridge;
            if (bridge.isEmpty()) return "no active private harness session";
            conn = open(agent, "/v1/sessions/" + bridge + "/compact",
                    "POST", COMPACT_READ_TIMEOUT_MS);
            write(conn, "{}");
            int code = conn.getResponseCode();
            String raw = readAll(code >= 400 ? conn.getErrorStream() : conn.getInputStream());
            JSONObject obj = new JSONObject(raw);
            String label = OxHarnessAdapter.label(agent.harness);
            if (obj.optBoolean("ok", false)) {
                return "「" + label + "」原生压缩完成：" + clip(obj.optString("result", ""), 2000);
            }
            return "「" + label + "」原生压缩失败：" + clip(obj.optString("error", "未知错误"), 1200);
        } catch (Throwable t) {
            OxRuntime.e("OxHarnessTransport", t);
            return "「" + OxHarnessAdapter.label(agent.harness) + "」compact 请求失败："
                    + (t.getMessage() == null ? t.getClass().getSimpleName() : t.getMessage());
        } finally {
            if (conn != null) conn.disconnect();
        }
    }

    /**
     * 探测桥接，并把**这次握手实际谈成的能力**一起交回。
     *
     * <p>NX07 要求「连接/鉴权/恢复/能力协商逐项有真实状态；不以枚举值冒充
     * 适配完成」。所以这里不返回 {@link OxHarnessAdapter.Capabilities}（那是
     * 静态声明），而是 {@link OxHarnessCapability}——只认桥接真实说了什么，
     * 没说的按不支持。
     */
    public static void health(OxAgent agent, HealthCallback callback) {
        if (!isConfigured(agent)) {
            callback.onResult(false, "未填写桥接地址",
                    OxHarnessCapability.unconfigured(agent.harness));
            return;
        }
        new Thread(() -> {
            HttpURLConnection conn = null;
            try {
                conn = open(agent, "/v1/health", "GET", 15_000);
                int code = conn.getResponseCode();
                String raw = readAll(code >= 400 ? conn.getErrorStream() : conn.getInputStream());
                if (code == 401) {
                    callback.onResult(false, "桥接拒绝访问（401，检查令牌）",
                            OxHarnessCapability.failed(agent.harness, "401 令牌被拒"));
                    return;
                }
                if (code != 200) {
                    callback.onResult(false, "HTTP " + code + " · " + clip(raw, 200),
                            OxHarnessCapability.failed(agent.harness, "HTTP " + code));
                    return;
                }
                JSONObject obj = new JSONObject(raw);
                JSONObject harness = obj.optJSONObject("harnesses") == null ? null
                        : obj.getJSONObject("harnesses").optJSONObject(agent.harness);
                String version = obj.optString("version", "?");
                if (harness == null) {
                    callback.onResult(false, "桥接 " + version + " 不认识 "
                                    + OxHarnessAdapter.label(agent.harness),
                            OxHarnessCapability.failed(agent.harness,
                                    "桥接不认识 " + OxHarnessAdapter.label(agent.harness)));
                    return;
                }
                boolean found = harness.optBoolean("found", false);
                String bin = harness.optString("version", "");
                String transport = harness.optString("transport", "");
                if (!found) {
                    callback.onResult(false, "桥接 " + version + " · "
                                    + OxHarnessAdapter.label(agent.harness) + " 未安装",
                            OxHarnessCapability.failed(agent.harness, "后端未安装"));
                    return;
                }
                // 能力从桥接自己报的字段取。桥接没报 compact/resume 就不算支持。
                callback.onResult(true, "桥接 " + version + " · "
                                + OxHarnessAdapter.label(agent.harness) + " "
                                + (bin.isEmpty() ? "已安装" : bin)
                                + (transport.isEmpty() ? "" : " · " + transport),
                        OxHarnessCapability.ready(agent.harness, harness));
            } catch (Throwable t) {
                OxRuntime.e("OxHarnessTransport", t);
                String message = t.getMessage() == null ? t.getClass().getSimpleName() : t.getMessage();
                callback.onResult(false, message,
                        OxHarnessCapability.failed(agent.harness, message));
            } finally {
                if (conn != null) conn.disconnect();
            }
        }, "ox-harness-health").start();
    }

    private static void write(HttpURLConnection conn, String body) throws Exception {
        try (OutputStream out = conn.getOutputStream()) {
            out.write(body.getBytes(StandardCharsets.UTF_8));
        }
    }

    private static String readAll(InputStream in) throws Exception {
        if (in == null) return "";
        ByteArrayOutputStream bos = new ByteArrayOutputStream();
        byte[] buf = new byte[8192];
        int n;
        while ((n = in.read(buf)) > 0) {
            bos.write(buf, 0, n);
            if (bos.size() > 1_000_000) break;
        }
        return bos.toString("UTF-8");
    }

    private static String clip(String s, int max) {
        if (s == null) return "";
        return s.length() <= max ? s : s.substring(0, max) + "…";
    }
}
