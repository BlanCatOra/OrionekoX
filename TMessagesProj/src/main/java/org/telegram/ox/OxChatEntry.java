package org.telegram.ox;

import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

import java.util.ArrayList;
import java.util.List;

// One turn in an agent conversation. Roles: "system" (AGENTS.md), "user", "assistant".
public class OxChatEntry {

    public String role;
    public String content;
    public long ts;
    public String imagePath;   // optional: local image attached to this entry (vision)
    public String filePath;    // optional: local document attached to this entry
    public String fileName;    // display name for filePath
    public String sender;      // optional: agent id that produced this entry (group chats)
    public String replyToSender; // optional: quoted entry's agent id (targeted group replies)
    public String replyToText;   // optional: truncated snapshot of the quoted text
    public String reaction;      // optional: one emoji reaction chosen locally
    public boolean edited;       // true once the user edited this message in place

    // ---- M1 新增字段。旧数据没有这些，读入时按需补。 ----

    /** 稳定消息 id。新消息用 UUID；旧消息读入时按 deriveMessageId 规则补。 */
    public String id;

    /**
     * 消息类型。11 类：
     * text / photo / video / gif / file / location / contact / music / voice /
     * sticker / animation。
     */
    public String kind;

    /** 结构化载荷（JSON）。位置坐标、联系人字段、音频转写等放这里。 */
    public String payload;

    /** 引用回复的目标消息 id。旧数据只有 replyToText，没有 id。 */
    public String replyToId;

    /** 标签，逗号分隔。 */
    public String tags;

    /** 多个反应，JSON 数组字符串。旧字段 reaction 只存一个。 */
    public String reactions;

    /** Request ownership and its persisted model message. UI split rows can share one turn. */
    public String turnId;
    public String contextMessage;
    public boolean contextSkip;
    public long availableAt;
    public String delivery;
    public String attachmentMime;
    /** Digest of the imported original, computed before it enters the editable Agent workspace. */
    public String attachmentSha256;
    public long attachmentBytes=-1;
    public String ownerId,origin,deliveryError;
    public boolean unattended;

    public OxChatEntry(String role, String content, long ts) {
        this.role = role;
        this.content = content;
        this.ts = ts;
    }

    public OxChatEntry(String role, String content, long ts, String imagePath) {
        this.role = role;
        this.content = content;
        this.ts = ts;
        this.imagePath = imagePath;
    }

    /**
     * 派生稳定 id。规则和 {@code ScopeKey.deriveMessageId} 一致，
     * 保证已有的实例级皮肤覆盖不失效。
     *
     * <p>取 {@code role + "|" + ts + "|" + content 前 64 字} 的 SHA-1 前 16 个十六进制字符。
     */
    public static String deriveId(String role, long ts, String content) {
        String head = content == null ? "" : content.substring(0, Math.min(64, content.length()));
        String raw = (role == null ? "unknown" : role) + "|" + ts + "|" + head;
        try {
            java.security.MessageDigest md = java.security.MessageDigest.getInstance("SHA-1");
            byte[] digest = md.digest(raw.getBytes("UTF-8"));
            StringBuilder sb = new StringBuilder(16);
            for (int i = 0; i < 8 && i < digest.length; i++) {
                sb.append(String.format("%02x", digest[i]));
            }
            return sb.toString();
        } catch (Exception e) {
            return Integer.toHexString(raw.hashCode());
        }
    }

    private static String deriveId(OxChatEntry e) {
        return deriveId(e.role, e.ts, e.content);
    }

    public static List<OxChatEntry> fromJsonArray(JSONArray a) throws JSONException {
        List<OxChatEntry> out = new ArrayList<>();
        for (int i = 0; i < a.length(); i++) {
            JSONObject o = a.getJSONObject(i);
            OxChatEntry e = new OxChatEntry(o.optString("role", "user"), o.optString("content"), o.optLong("ts"));
            String sender = o.optString("sender", "");
            if (!sender.isEmpty()) e.sender = sender;
            String rSender = o.optString("reply_to_sender", "");
            if (!rSender.isEmpty()) e.replyToSender = rSender;
            String rText = o.optString("reply_to_text", "");
            if (!rText.isEmpty()) e.replyToText = rText;
            String img = o.optString("image_path", "");
            if (!img.isEmpty()) e.imagePath = img;
            String file = o.optString("file_path", "");
            if (!file.isEmpty()) {
                e.filePath = file;
            }
            String fileName = o.optString("file_name", "");
            if (!fileName.isEmpty()) e.fileName = fileName;
            String reaction = o.optString("reaction", "");
            if (!reaction.isEmpty()) e.reaction = reaction;
            if (o.optBoolean("edited", false)) e.edited = true;

            // M1 新字段
            String id = o.optString("id", "");
            e.id = id.isEmpty() ? deriveId(e) : id;
            String kind = o.optString("kind", "");
            e.kind = kind.isEmpty() ? "text" : kind;
            String payload = o.optString("payload", "");
            if (!payload.isEmpty()) e.payload = payload;
            String replyToId = o.optString("reply_to_id", "");
            if (!replyToId.isEmpty()) e.replyToId = replyToId;
            String tags = o.optString("tags", "");
            if (!tags.isEmpty()) e.tags = tags;
            String reactions = o.optString("reactions", "");
            if (!reactions.isEmpty()) e.reactions = reactions;
            e.turnId = optional(o,"turn_id");
            e.contextMessage = optional(o,"context_message");
            e.contextSkip = o.optBoolean("context_skip",false);
            e.availableAt = o.optLong("available_at",0);
            e.delivery = optional(o,"delivery");
            e.attachmentMime = optional(o,"attachment_mime");
            e.attachmentSha256 = optional(o,"attachment_sha256");
            e.attachmentBytes = o.optLong("attachment_bytes",-1);
            e.ownerId=optional(o,"owner_id");e.origin=optional(o,"origin");e.deliveryError=optional(o,"delivery_error");e.unattended=o.optBoolean("unattended",false);

            out.add(e);
        }
        return out;
    }

    public static JSONArray toJsonArray(List<OxChatEntry> list) throws JSONException {
        JSONArray a = new JSONArray();
        for (OxChatEntry e : list) {
            JSONObject o = new JSONObject();
            o.put("role", e.role);
            o.put("content", e.content);
            o.put("ts", e.ts);
            if (e.imagePath != null && !e.imagePath.isEmpty()) o.put("image_path", e.imagePath);
            if (e.filePath != null && !e.filePath.isEmpty()) {
                o.put("file_path", e.filePath);
            }
            if (e.fileName != null && !e.fileName.isEmpty()) o.put("file_name", e.fileName);
            if (e.sender != null && !e.sender.isEmpty()) o.put("sender", e.sender);
            if (e.replyToSender != null && !e.replyToSender.isEmpty()) o.put("reply_to_sender", e.replyToSender);
            if (e.replyToText != null && !e.replyToText.isEmpty()) o.put("reply_to_text", e.replyToText);
            if (e.reaction != null && !e.reaction.isEmpty()) o.put("reaction", e.reaction);
            if (e.edited) o.put("edited", true);

            // M1 新字段
            if (e.id != null && !e.id.isEmpty()) o.put("id", e.id);
            if (e.kind != null && !e.kind.isEmpty()) o.put("kind", e.kind);
            if (e.payload != null && !e.payload.isEmpty()) o.put("payload", e.payload);
            if (e.replyToId != null && !e.replyToId.isEmpty()) o.put("reply_to_id", e.replyToId);
            if (e.tags != null && !e.tags.isEmpty()) o.put("tags", e.tags);
            if (e.reactions != null && !e.reactions.isEmpty()) o.put("reactions", e.reactions);
            if(e.turnId!=null)o.put("turn_id",e.turnId);
            if(e.contextMessage!=null)o.put("context_message",e.contextMessage);
            if(e.contextSkip)o.put("context_skip",true);
            if(e.availableAt>0)o.put("available_at",e.availableAt);
            if(e.delivery!=null)o.put("delivery",e.delivery);
            if(e.attachmentMime!=null)o.put("attachment_mime",e.attachmentMime);
            if(e.attachmentSha256!=null)o.put("attachment_sha256",e.attachmentSha256);
            if(e.attachmentBytes>=0)o.put("attachment_bytes",e.attachmentBytes);
            if(e.ownerId!=null)o.put("owner_id",e.ownerId);if(e.origin!=null)o.put("origin",e.origin);
            if(e.deliveryError!=null)o.put("delivery_error",e.deliveryError);if(e.unattended)o.put("unattended",true);

            a.put(o);
        }
        return a;
    }

    private static String optional(JSONObject object,String key){String value=object.optString(key,"");return value.isEmpty()?null:value;}
}
