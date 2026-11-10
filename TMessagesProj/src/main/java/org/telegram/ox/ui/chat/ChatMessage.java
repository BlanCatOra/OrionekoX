package org.telegram.ox.ui.chat;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.telegram.ox.OxChatEntry;
import org.telegram.ox.ui.skin.ScopeKey;

/**
 * 一条消息在列表里的展示模型。
 *
 * <p>把 {@link OxChatEntry} 包一层，补上列表需要但模型没有的东西：
 * 稳定 id、消息类型、作用域键。
 *
 * <p><b>id 的来源</b>：{@code OxChatEntry} 现在没有 id 字段（M1 才加）。
 * 这里用 {@link ScopeKey#deriveMessageId} 派生，规则和 B1 一致，
 * M1 补 id 时沿用同一规则，已有的实例级覆盖不会失效。
 */
public final class ChatMessage {

    /** 消息类型。M1 会扩展成 11 类，这里先覆盖现有的。 */
    public enum Kind {
        TEXT,
        IMAGE,
        FILE,
        TOOL,
        WORKING,
        SYSTEM
    }

    /** 稳定 id。 */
    @NonNull public final String id;
    /** 原始数据。 */
    @NonNull public final OxChatEntry entry;
    /** 类型。 */
    @NonNull public final Kind kind;
    /** 作用域键，用于实例级皮肤覆盖。 */
    @NonNull public final ScopeKey scope;

    /** 展开后的标题，可空。tool_calling 用它显示工具名。 */
    @Nullable public String flatTitle;

    /** 展开后的正文，可空。thinking 用它显示推理内容。 */
    @Nullable public String flatBody;

    /** 展开后的代码块，可空。tool_calling 用它显示输出。 */
    @Nullable public String flatCode;

    /** 默认是否展开。 */
    public boolean defaultExpanded;

    private ChatMessage(@NonNull String id, @NonNull OxChatEntry entry,
                        @NonNull Kind kind, @NonNull ScopeKey scope) {
        this.id = id;
        this.entry = entry;
        this.kind = kind;
        this.scope = scope;
    }

    /** 链式设置展开内容。 */
    @NonNull
    public ChatMessage flat(@Nullable String title, @Nullable String body,
                            @Nullable String code, boolean expanded) {
        this.flatTitle = title;
        this.flatBody = body;
        this.flatCode = code;
        this.defaultExpanded = expanded;
        return this;
    }

    /**
     * 从原始条目构造。
     *
     * @param entry    原始数据
     * @param dialogId 会话 id，用于作用域
     */
    @NonNull
    public static ChatMessage of(@NonNull OxChatEntry entry, @Nullable String dialogId) {
        String role = entry.role == null ? "unknown" : entry.role;
        String id = entry.id==null?ScopeKey.deriveMessageId(role, entry.ts, entry.content):entry.id;
        Kind kind = inferKind(entry);
        String agentId = entry.sender;
        ScopeKey scope = ScopeKey.ofMessage(dialogId, agentId, id);
        return new ChatMessage(id, entry, kind, scope);
    }

    /** 推断类型。M1 落地后改用 {@code entry.kind}。 */
    @NonNull
    private static Kind inferKind(@NonNull OxChatEntry entry) {
        if (entry.imagePath != null && !entry.imagePath.isEmpty()) return Kind.IMAGE;
        if (entry.filePath != null && !entry.filePath.isEmpty()) return Kind.FILE;
        if("reply".equals(entry.kind)||"reply_segment".equals(entry.kind))return Kind.TEXT;
        if("system".equals(entry.role))return Kind.SYSTEM;
        if("tool".equals(entry.kind))return Kind.TOOL;
        if("working".equals(entry.kind)||"thinking".equals(entry.kind))return Kind.WORKING;
        // Old stored tool rows may lack kind, but still carry real protocol/typed metadata.
        // Ordinary body text, including user punctuation and tool names, is never a type tag.
        if(!"user".equals(entry.role)){
          try{
            if(entry.contextMessage!=null){
                org.json.JSONObject wire=new org.json.JSONObject(entry.contextMessage);
                org.json.JSONArray calls=wire.optJSONArray("tool_calls");
                if("tool".equals(wire.optString("role"))||calls!=null&&calls.length()>0)return Kind.TOOL;
            }
          }catch(org.json.JSONException ignored){}
          try{
            if(entry.payload!=null){
                org.json.JSONObject payload=new org.json.JSONObject(entry.payload);
                if(payload.optJSONObject("harness_event")!=null||payload.has("t")&&payload.has("b")&&payload.has("e"))return Kind.TOOL;
            }
          }catch(org.json.JSONException ignored){}
        }
        return Kind.TEXT;
    }

    /** 是否是用户发的。 */
    public boolean isOut() {
        return "user".equals(entry.role);
    }

    /** 是否是 Agent 发的。 */
    public boolean isIn() {
        return !isOut();
    }

    /** 显示文本。 */
    @NonNull
    public String text() {
        return entry.content == null ? "" : entry.content;
    }

    /** 时间戳。 */
    public long ts() {
        return entry.ts;
    }

    /**
     * 入向消息的默认显示名。宿主（OxChatView / OxChatActivity）在加载会话时
     * 注入当前 agent 的名字，这样改名后重绘就能反映到所有历史气泡上。
     *
     * <p>F-04：原来写死 "Agent"，改 agent.name 完全不影响消息——用户改完
     * 名字看着没变。改成可注入的静态字段，宿主在 setAgentName 时更新。
     */
    @Nullable private static volatile String inboundName;

    /** F-04：设置入向消息的显示名（当前 agent 的名字）。 */
    public static void setInboundName(@Nullable String name) {
        inboundName = (name == null || name.trim().isEmpty()) ? null : name.trim();
    }

    /** 发送者名字。 */
    @NonNull
    public String sender() {
        if (entry.sender != null && !entry.sender.isEmpty()) return entry.sender;
        if (isOut()) return "我";
        // F-04：用宿主注入的 agent 名，没注入才退回 "Agent"。
        String injected = inboundName;
        return injected != null ? injected : "Agent";
    }

    @Override
    public boolean equals(Object o) {
        if (this == o) return true;
        if (!(o instanceof ChatMessage)) return false;
        return id.equals(((ChatMessage) o).id);
    }

    @Override
    public int hashCode() {
        return id.hashCode();
    }

    @NonNull
    @Override
    public String toString() {
        return "ChatMessage{" + id + ", " + kind + ", " + text().length() + " chars}";
    }
}
