package org.telegram.ox;



import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.json.JSONArray;
import org.json.JSONObject;

import java.util.ArrayList;
import java.util.List;

/**
 * OxUI 的 agent 运行时。三种接入统一到一个入口。
 *
 * <p>三种形态（用户 2026-11-03 定义）：
 * <ol>
 *   <li><b>API 直连</b> —— 填 baseUrl + apiKey + model，直接打 OpenAI 兼容接口。
 *       走 {@link OxModelHub}，本地驱动多轮 tool-calling 循环。</li>
 *   <li><b>OxLinux + harness</b> —— 容器里装好 Claude Code / OpenCode 这些，
 *       在 harness 里用 API 或账号登录。走 {@link OxHarnessTransport}，
 *       上下文、工具、compact 全归 harness 自己管。</li>
 *   <li><b>局域网/云端其他设备的 Agent</b> —— 走 SSH / 自定义传输。
 *       当前未实现，调用会明确报错，不假装成功。</li>
 * </ol>
 *
 * <p>为什么不复用 OxAgentsBridge：那个类绑死了 Telegram 的
 * dialog / SendMessagesHelper / MessageObject 那一套，OxUI 用自己的消息模型。
 * 这里只复用下层的 OxModelHub 和 OxHarnessTransport。
 */
public class OxAgentRuntime {

    private static final String TAG = "OxAgentRuntime";
    private static final int MAX_TOOL_ROUNDS = 6;

    /** 运行时往界面推的事件。 */
    public interface Sink {
        /** 正文增量。 */
        default void onDelta(@NonNull String piece) {}

        /** 一轮结束，没有工具调用了，这是最终回答。 */
        default void onFinal(@NonNull String text) {}

        /** 要执行工具了。 */
        default void onToolCall(@NonNull String name, @NonNull String args) {}

        /** 工具执行完了。 */
        default void onToolResult(@NonNull String name, @NonNull String content, boolean error) {}

        /** 状态变化。 */
        default void onStatus(@NonNull String state) {}

        /** 出错。 */
        void onError(@NonNull String message);
    }

    /** 工具执行前的确认回调。 */
    public interface PermissionGate {
        void ask(@NonNull String toolName, @NonNull String args, @NonNull Decision sink);

        interface Decision {
            void onDecision(boolean granted);
        }
    }

    private final OxAgent agent;
    private final Sink sink;
    @Nullable private final PermissionGate gate;

    /** 对话历史，OpenAI messages 形态。 */
    private final JSONArray messages = new JSONArray();
    private int depth;
    private volatile boolean cancelled;
    private volatile OxModelHub.Call activeCall;
    private volatile OxHarnessTransport.Call harnessCall;
    private volatile Thread activeToolThread;
    private String harnessOwner,harnessUser;
    private JSONArray harnessTranscript;
    private java.util.Map<String,OxHarnessAttachment> harnessFiles=java.util.Collections.emptyMap();
    public void setHarnessConversation(String owner,String user,JSONArray transcript){setHarnessConversation(owner,user,transcript,java.util.Collections.emptyMap());}
    public void setHarnessConversation(String owner,String user,JSONArray transcript,java.util.Map<String,OxHarnessAttachment> files){harnessOwner=owner;harnessUser=user;harnessTranscript=transcript;harnessFiles=java.util.Collections.unmodifiableMap(new java.util.LinkedHashMap<>(files));}
    public interface Checkpoint { void append(JSONObject message,@Nullable OxToolResult outcome,@Nullable String toolName,PermissionGate.Decision saved); }
    @Nullable private Checkpoint checkpoint;

    private volatile boolean unattended;

    /** M6.5 / D08：标记当前轮次是否为后台无人值守运行（执行层硬拦截高危与跨应用无障碍动作）。 */
    public void setUnattended(boolean value) {
        this.unattended = value;
    }

    public boolean isUnattended() {
        return unattended;
    }

    public void setCheckpoint(@Nullable Checkpoint value){checkpoint=value;}
    public void startPrepared(@NonNull JSONArray prepared){
        if(cancelled)return;
        while(messages.length()>0)messages.remove(0);
        try{for(int i=0;i<prepared.length();i++)messages.put(prepared.get(i));}
        catch(Exception error){sink.onError("恢复会话失败："+error.getMessage());return;}
        depth=0;route();
    }
    public void cancel(){cancelled=true;OxModelHub.Call call=activeCall;if(call!=null)call.cancel();OxHarnessTransport.Call external=harnessCall;if(external!=null)external.cancel();Thread local=activeToolThread;if(local!=null)local.interrupt();}
    private void record(JSONObject message,Runnable next){
        record(message,null,null,next);
    }
    private void record(JSONObject message,@Nullable OxToolResult outcome,@Nullable String toolName,Runnable next){
        if(cancelled)return;
        messages.put(message);
        if(checkpoint==null){next.run();return;}
        checkpoint.append(message,outcome,toolName,saved->OxRuntime.runOnUi(()->{
            if(cancelled)return;
            if(saved)next.run();else{cancel();sink.onError("会话记录保存失败，已停止本轮后续操作。");}
        }));
    }

    public OxAgentRuntime(@NonNull OxAgent agent, @NonNull Sink sink,
                          @Nullable PermissionGate gate) {
        this.agent = agent;
        this.sink = sink;
        this.gate = gate;
    }

    /**
     * 设置 system prompt。空串等于不设。
     *
     * <p><b>替换而不是追加</b>：每轮对话前都要按当前用户输入重建记忆召回，
     * 所以这个方法会被反复调用。原来是直接 {@code messages.put(...)}，
     * 调几次就有几条 system 消息叠在 JSONArray 里，模型看到的是几份互相
     * 矛盾的人格与记忆摘要。这里先把旧的 system 全部摘掉再放新的。
     */
    public void setSystem(@Nullable String system) {
        try {
            JSONArray kept = new JSONArray();
            for (int i = 0; i < messages.length(); i++) {
                JSONObject m = messages.optJSONObject(i);
                if (m != null && "system".equals(m.optString("role"))) continue;
                kept.put(m == null ? messages.get(i) : m);
            }
            while (messages.length() > 0) messages.remove(0);
            for (int i = 0; i < kept.length(); i++) messages.put(kept.get(i));
            if (system != null && !system.trim().isEmpty()) {
                JSONArray out = new JSONArray();
                out.put(new JSONObject().put("role", "system").put("content", system));
                for (int i = 0; i < messages.length(); i++) out.put(messages.get(i));
                while (messages.length() > 0) messages.remove(0);
                for (int i = 0; i < out.length(); i++) messages.put(out.get(i));
            }
        } catch (Exception t) {
            org.telegram.ox.OxLog.e("OxAgentRuntime", "设置 system prompt 失败", t);
        }
    }

    /**
     * 发一轮带图片的用户消息。
     *
     * <p>图片走 OpenAI 兼容的 {@code content} 数组形式：
     * {@code [{"type":"text",...},{"type":"image_url",...}]}。
     * P6 前这段在 {@code OxAgentsBridge.visionContent} 里，
     * 桥接类删掉之后附件就只能弹「暂不可用」。
     *
     * @param text      文字，可空（空时用一句占位提示）
     * @param imagePath 本地图片绝对路径，读不出就退回纯文字
     */
    public void send(@NonNull String text, @Nullable String imagePath) {
        Object content = text;
        if (imagePath != null && !imagePath.trim().isEmpty()) {
            try {
                java.io.File f = new java.io.File(imagePath);
                if (f.isFile() && f.length() > 0 && f.length() <= 16L * 1024 * 1024) {
                    byte[] data = new byte[(int) f.length()];
                    java.io.FileInputStream in = new java.io.FileInputStream(f);
                    try {
                        int off = 0;
                        while (off < data.length) {
                            int n = in.read(data, off, data.length - off);
                            if (n <= 0) break;
                            off += n;
                        }
                    } finally {
                        in.close();
                    }
                    String b64 = android.util.Base64.encodeToString(data, android.util.Base64.NO_WRAP);
                    String mime = guessMime(f.getName());
                    JSONArray parts = new JSONArray();
                    parts.put(new JSONObject().put("type", "text")
                            .put("text", text == null || text.trim().isEmpty()
                                    ? "（看这张图片）" : text));
                    parts.put(new JSONObject().put("type", "image_url")
                            .put("image_url", new JSONObject()
                                    .put("url", "data:" + mime + ";base64," + b64)));
                    content = parts;
                }
            } catch (Throwable t) {
                org.telegram.ox.OxRuntime.w("OxAgentRuntime.attachImage", t);
            }
        }
        try {
            messages.put(new JSONObject().put("role", "user").put("content", content));
        } catch (Exception e) {
            sink.onError("构造消息失败：" + e.getMessage());
            return;
        }
        depth = 0;
        route();
    }

    /** 按扩展名猜 MIME。猜不到按 jpeg 发，多数服务端能接受。 */
    @NonNull
    private static String guessMime(@Nullable String name) {
        if (name == null) return "image/jpeg";
        String n = name.toLowerCase(java.util.Locale.ROOT);
        if (n.endsWith(".png")) return "image/png";
        if (n.endsWith(".webp")) return "image/webp";
        if (n.endsWith(".gif")) return "image/gif";
        if (n.endsWith(".heic") || n.endsWith(".heif")) return "image/heic";
        return "image/jpeg";
    }

    /** 发一轮用户消息。 */
    public void sendImageData(@NonNull String text,@NonNull String dataUrl) {
        try {
            JSONArray parts=new JSONArray();
            parts.put(new JSONObject().put("type","text").put("text",text.trim().isEmpty()?"（看这张图片）":text));
            parts.put(new JSONObject().put("type","image_url").put("image_url",new JSONObject().put("url",dataUrl)));
            messages.put(new JSONObject().put("role","user").put("content",parts));
        } catch(Exception error) { sink.onError("构造图片消息失败："+error.getMessage());return; }
        depth=0;route();
    }

    /** 发一轮用户消息。 */
    public void send(@NonNull String text) {
        try {
            messages.put(new JSONObject().put("role", "user").put("content", text));
        } catch (Exception e) {
            sink.onError("构造消息失败：" + e.getMessage());
            return;
        }
        depth = 0;
        route();
    }

    /**
     * 按 agent 的 harness 字段分流。这是三种接入的唯一分叉点。
     */
    private void route() {
        if(cancelled)return;
        String harness = agent.harness == null ? OxHarnessAdapter.API : agent.harness;

        if (OxHarnessAdapter.API.equals(harness) || harness.isEmpty()) {
            runApiRound();
            return;
        }

        if (OxHarnessTransport.supports(harness)) {
            runHarnessRound();
            return;
        }

        if (OxHarnessAdapter.DEVICE.equals(harness)) {
            sink.onError("「其他设备 Agent」还没接上。"
                    + "需要在 Agent 设置里填设备地址，并实现 SSH 或自定义传输层。");
            return;
        }

        sink.onError("「" + OxHarnessAdapter.label(harness) + "」还没有可用的接入方式。"
                + "当前支持：API 直连、OxLinux harness（Claude Code / OpenCode / CommandCode / OpenClaw）。");
    }

    // ── 形态一：API 直连 ──────────────────────────────────

    private void runApiRound() {
        if (depth >= MAX_TOOL_ROUNDS) {
            sink.onError("工具调用轮数达到上限（" + MAX_TOOL_ROUNDS + "），已停止。");
            return;
        }

        if(cancelled)return;
        activeCall=OxModelHub.completeRound(agent, messages, true, new OxModelHub.RoundCallback() {
            @Override
            public void onDelta(String piece) {
                OxRuntime.runOnUi(() -> {if(!cancelled)sink.onDelta(piece);});
            }

            @Override
            public void onRound(OxModelHub.Round round) {
                OxRuntime.runOnUi(() -> {if(!cancelled)handleApiRound(round);});
            }

            @Override
            public void onError(String message) {
                OxRuntime.runOnUi(() -> {if(!cancelled)sink.onError(message);});
            }
        });
        if(cancelled)activeCall.cancel();
    }

    private void handleApiRound(@NonNull OxModelHub.Round round) {
        if (!round.hasToolCalls()) {
            String text = round.content == null ? "" : round.content;
            if(text.trim().isEmpty()){sink.onError("Agent 没有返回正文。");return;}
            try{record(new JSONObject().put("role","assistant").put("content",text),()->sink.onFinal(text));}
            catch(Exception error){sink.onError("保存回复失败："+error.getMessage());}
            return;
        }

        // 把 assistant 的 tool_calls 记进历史，否则下一轮 tool 结果对不上
        recordAssistantToolCalls(round);
    }

    private void recordAssistantToolCalls(@NonNull OxModelHub.Round round) {
        try {
            JSONArray calls = new JSONArray();
            java.util.Set<String> identities=new java.util.HashSet<>();
            for (OxModelHub.ToolCall c : round.toolCalls) {
                if(c.id==null||c.id.isEmpty()||!identities.add(c.id)||c.name==null||c.name.isEmpty())
                    throw new IllegalArgumentException("工具调用缺少有效或唯一的服务端ID/名称，未执行工具");
                JSONObject fn = new JSONObject();
                fn.put("name", c.name);
                fn.put("arguments", c.arguments == null || c.arguments.trim().isEmpty()
                            ? "{}" : c.arguments);
                calls.put(new JSONObject()
                        .put("id", c.id)
                        .put("type", "function")
                        .put("function", fn));
            }
            JSONObject assistant = new JSONObject();
            assistant.put("role", "assistant");
            if (round.content != null && !round.content.isEmpty()) {
                assistant.put("content", round.content);
            }
            assistant.put("tool_calls", calls);
            record(assistant,()->executeToolAt(round.toolCalls,0));
        } catch (Exception e) {
            OxRuntime.e(TAG, e);
            sink.onError("记录工具调用失败："+e.getMessage());
        }
    }

    private void executeToolAt(@NonNull List<OxModelHub.ToolCall> calls, int i) {
        if(cancelled)return;
        if (i >= calls.size()) {
            depth++;
            runApiRound();
            return;
        }

        final OxModelHub.ToolCall call = calls.get(i);
        final OxTool tool = OxMcpManager.lookup(call.name);

        if (tool == null) {
            finishTool(calls,i,call,OxToolResult.failed("error: unknown tool '"+call.name+"'","lookup"));
            return;
        }

        // M6.4 / M6.5 / D08：执行层硬安全门先于用户策略执行（即便 toolsPolicy=auto，在 unattended 或越界参数下仍强制拦截）
        JSONObject parsedArgsForGate;
        try {
            parsedArgsForGate = (call.arguments == null || call.arguments.trim().isEmpty())
                    ? new JSONObject() : new JSONObject(call.arguments);
        } catch (Exception badJson) {
            finishTool(calls, i, call, OxToolResult.failed(
                    "error: invalid tool JSON arguments: " + badJson.getMessage(), "argument_parse"));
            return;
        }
        OxToolResult blockedByGate = OxToolSecurityGate.checkBeforeExecute(
                call.name, parsedArgsForGate, agent, unattended);
        if (blockedByGate != null) {
            finishTool(calls, i, call, blockedByGate);
            return;
        }

        String policy = agent.toolPolicy(tool);
        if (OxTool.POLICY_DENY.equals(policy)) {
            finishTool(calls,i,call,OxToolResult.denied("denied: tool policy is 'deny'","policy"));
            return;
        }
        // 在后台无人值守下，被 OxToolSecurityGate 放行的 letter_draft 不卡死在缺失的前台弹窗上
        final boolean autoApprovedDraft = unattended
                && "letter_draft".equals(call.name)
                && OxMode.isAutoWakeAllowDrafts();

        Runnable run = () -> {
            if(cancelled)return;
            sink.onToolCall(call.name, call.arguments == null ? "{}" : call.arguments);
            final boolean runUnattended = this.unattended;
            Thread worker=new Thread(() -> {
                if(cancelled){activeToolThread=null;return;}
                OxToolResult result;
                OxToolSecurityGate.bindThreadUnattended(runUnattended);
                try {
                    result=tool.invoke(parsedArgsForGate,agent);
                } catch (Exception e) {
                    result=OxToolResult.thrown(e);
                }finally{
                    OxToolSecurityGate.bindThreadUnattended(false);
                    if(activeToolThread==Thread.currentThread())activeToolThread=null;
                }
                final OxToolResult completed=result;
                OxRuntime.runOnUi(() -> finishTool(calls,i,call,completed));
            }, "ox-runtime-tool");
            worker.setUncaughtExceptionHandler((thread,failure)->OxRuntime.runOnUi(()->{
                OxRuntime.e(TAG,failure);if(!cancelled){cancel();sink.onError("工具执行线程意外结束；执行结果未确认。");}
            }));
            activeToolThread=worker;worker.start();if(cancelled)worker.interrupt();
        };

        if (OxTool.POLICY_ASK.equals(policy) && !autoApprovedDraft) {
            if(gate==null){finishTool(calls,i,call,OxToolResult.denied("denied: permission confirmation is unavailable","missing_gate"));return;}
            java.util.concurrent.atomic.AtomicBoolean decided=new java.util.concurrent.atomic.AtomicBoolean();
            gate.ask(call.name, call.arguments == null ? "{}" : call.arguments, granted -> {
                if(cancelled||!decided.compareAndSet(false,true))return;
                if (granted) {
                    run.run();
                } else {
                    finishTool(calls,i,call,OxToolResult.denied("denied by user","permission"));
                }
            });
        } else {
            run.run();
        }
    }

    private void finishTool(@NonNull List<OxModelHub.ToolCall> calls, int i,
                            @NonNull OxModelHub.ToolCall call,
                            @NonNull OxToolResult result) {
        try {
            record(new JSONObject()
                    .put("role", "tool")
                    .put("tool_call_id", call.id)
                    .put("content", result.modelContent()),result,call.name,()->{
                        sink.onToolResult(call.name,result.output,result.failed());
                        attachToolImage(result,()->executeToolAt(calls,i+1));
                    });
        } catch (Exception e) {
            OxRuntime.e(TAG, e);
            cancel();sink.onError("工具可能已执行，但无法保存执行结果："+e.getMessage());
        }
    }

    /**
     * 工具产出的图片要在下一轮让模型看到。
     *
     * <p>OpenAI 的 tool 消息 content 只能是字符串，放不了图片。所以图片
     * 单独作为一条 user 消息追加，用 image_url 传。这条消息不是用户说的
     * 话，正文里明确写清来源，避免模型把它当成用户的新指令。
     *
     * <p>读图失败不影响工具结果：图片读不到就只保留文字，并说明原因。
     */
    private void attachToolImage(@NonNull OxToolResult result, @NonNull Runnable next) {
        String path = result.imagePath;
        if (path == null || path.isEmpty()) {
            next.run();
            return;
        }
        try {
            String data = encodeImage(path);
            if (data == null) {
                next.run();
                return;
            }
            JSONArray parts = new JSONArray()
                    .put(new JSONObject().put("type", "text")
                            .put("text", "（工具 " + result.source + " 返回的图片，供你查看；这不是用户的新消息。）"))
                    .put(new JSONObject().put("type", "image_url")
                            .put("image_url", new JSONObject().put("url", data)));
            record(new JSONObject().put("role", "user").put("content", parts), next);
        } catch (Exception e) {
            OxRuntime.w("工具图片注入失败，仅保留文字结果", e);
            next.run();
        }
    }

    /** 把图片读成 data URL；读不到返回 null。 */
    @Nullable
    private static String encodeImage(@NonNull String path) {
        try {
            java.io.File file = new java.io.File(path);
            if (!file.isFile() || file.length() <= 0) return null;
            if (file.length() > OxImageBudget.MAX_BYTES) return null;
            byte[] bytes = new byte[(int) file.length()];
            try (java.io.FileInputStream in = new java.io.FileInputStream(file)) {
                int off = 0, n;
                while (off < bytes.length && (n = in.read(bytes, off, bytes.length - off)) > 0) off += n;
                if (off != bytes.length) return null;
            }
            return "data:image/jpeg;base64,"
                    + android.util.Base64.encodeToString(bytes, android.util.Base64.NO_WRAP);
        } catch (Throwable t) {
            return null;
        }
    }

    // ── 形态二：OxLinux + harness ─────────────────────────

    private void runHarnessRound() {
        if (!OxHarnessTransport.isConfigured(agent)) {
            sink.onError("Harness 未连接。请在 Agent 设置里填桥接地址，并点「测试连接」。");
            return;
        }

        String system = "";
        for (int i = 0; i < messages.length(); i++) {
            JSONObject m = messages.optJSONObject(i);
            if (m != null && "system".equals(m.optString("role"))) {
                system = m.optString("content", "");
                break;
            }
        }

        if(harnessOwner==null||harnessUser==null||harnessTranscript==null){
            sink.onError("Harness缺少持久会话归属，未发送请求。");return;
        }

        sink.onStatus("连接 harness：" + OxHarnessAdapter.label(agent.harness));

        harnessCall=OxHarnessTransport.turn(agent, harnessOwner, harnessUser, harnessTranscript, system, harnessFiles,
                new OxHarnessTransport.Callback() {
            @Override
            public void onText(String piece) {
                OxRuntime.runOnUi(() -> {if(!cancelled)sink.onDelta(piece);});
            }

            @Override
            public void onEvent(JSONObject event) {
                // Backpressure: do not consume the next bridge event before this one is durable.
                java.util.concurrent.CountDownLatch saved=new java.util.concurrent.CountDownLatch(1);
                OxRuntime.runOnUi(()->{
                    if(cancelled){saved.countDown();return;}
                    try{
                        JSONObject wire=new JSONObject().put("role","harness_event").put("event",event);
                        if(checkpoint==null){cancel();sink.onError("Harness工具事件缺少持久记录入口，已停止接收。");saved.countDown();return;}
                        checkpoint.append(wire,null,null,ok->OxRuntime.runOnUi(()->{
                            try{
                                if(cancelled)return;
                                if(!ok){cancel();sink.onError("Harness工具记录保存失败，已停止接收；远端操作可能已经执行，请核对后再决定是否重试。");}
                                else if("tool_call".equals(event.optString("type")))sink.onToolCall(event.optString("name","tool"),event.optString("arguments",""));
                                else if("tool_result".equals(event.optString("type")))sink.onToolResult(event.optString("name","tool"),event.optString("content",""),event.optBoolean("is_error"));
                            }finally{saved.countDown();}
                        }));
                    }catch(Exception failure){cancel();sink.onError("Harness工具记录失败："+failure.getMessage());saved.countDown();}
                });
                try{while(!saved.await(200,java.util.concurrent.TimeUnit.MILLISECONDS))if(cancelled)return;}
                catch(InterruptedException interrupted){Thread.currentThread().interrupt();}
            }

            @Override
            public void onStatus(String state, String message) {
                OxRuntime.runOnUi(() -> {if(!cancelled)sink.onStatus(
                        message == null || message.isEmpty() ? state : state + " · " + message);});
            }

            @Override
            public void onError(String message) {
                OxRuntime.runOnUi(() -> {if(!cancelled)sink.onError(message);});
            }

            @Override
            public void onDone(String text, String nativeSession) {
                OxRuntime.runOnUi(()->{
                    if(cancelled)return;
                    String body=text==null?"":text;
                    try{record(new JSONObject().put("role","assistant").put("content",body),()->sink.onFinal(body));}
                    catch(Exception failure){sink.onError("记录 Harness 回复失败："+failure.getMessage());}
                });
            }
        });
        if(cancelled)harnessCall.cancel();
    }

    // ── 形态三：局域网/云端其他设备 ────────────────────────

    /**
     * 还没实现。需要传输层选型（SSH / HTTP / ACP）、设备发现（mDNS）、
     * 认证配对、断线重连。现在 route() 里直接报错。
     */
    public static boolean isDeviceTransportReady() {
        return false;
    }

    /** 当前能用的工具名，给设置页显示。 */
    @NonNull
    public static List<String> availableToolNames() {
        List<String> out = new ArrayList<>();
        for (OxTool t : OxMcpManager.tools()) {
            out.add(t.name());
        }
        return out;
    }
}
