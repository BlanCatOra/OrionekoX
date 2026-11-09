package org.telegram.ox.ui.chat;

import org.json.JSONArray;
import org.json.JSONObject;
import org.telegram.ox.OxChatEntry;
import java.io.IOException;
import java.util.*;

/** Builds model history from the same durable entries that drive the conversation UI. */
public final class OxConversation {
    private OxConversation() { }
    public interface Attachments {
        String image(OxChatEntry entry) throws IOException;
        String filePath(OxChatEntry entry) throws IOException;
    }
    private static final class Turn {
        final String id; final List<OxChatEntry> entries=new ArrayList<>();
        Turn(String id){this.id=id;}
    }

    /** Queued user messages may be stored before the preceding answer. Group by causal turn. */
    public static List<OxChatEntry> history(List<OxChatEntry> source,String currentUserId) throws Exception {
        List<Turn> turns=new ArrayList<>();Turn leading=new Turn("legacy-leading");turns.add(leading);
        Map<String,Turn> byId=new LinkedHashMap<>();Map<OxChatEntry,Turn> users=new IdentityHashMap<>();
        for(OxChatEntry entry:source)if("user".equals(entry.role)){
            String id=entry.id==null?OxChatEntry.deriveId(entry.role,entry.ts,entry.content):entry.id;
            Turn turn=new Turn(id);turns.add(turn);users.put(entry,turn);byId.put(id,turn);
        }
        Turn last=leading;
        for(OxChatEntry entry:source){
            if(users.containsKey(entry)){last=users.get(entry);last.entries.add(entry);}
            else if(entry.turnId!=null){Turn turn=byId.get(entry.turnId);if(turn!=null)turn.entries.add(entry);}
            else last.entries.add(entry);
        }
        if(!byId.containsKey(currentUserId))throw new IOException("找不到当前请求的持久记录");
        List<OxChatEntry> result=new ArrayList<>();
        for(Turn turn:turns){
            // A cancelled queued prompt was visible to the user, but never became model context.
            if(!turn.id.equals(currentUserId) && !turn.entries.isEmpty()) {
                String delivery=turn.entries.get(0).delivery;
                if("cancelled".equals(delivery)||"failed".equals(delivery)||"interrupted".equals(delivery)) {
                    boolean recorded=false;
                    for(OxChatEntry entry:turn.entries) if(entry.contextMessage!=null) recorded=true;
                    if(!recorded)continue;
                }
            }
            for(OxChatEntry entry:turn.entries){
                if(entry.contextSkip)continue;
                if(entry.contextMessage==null&&!("user".equals(entry.role)||"assistant".equals(entry.role)))continue;
                // Legacy display-only tool rows did not retain tool call IDs. Never invent their wire protocol.
                if(entry.contextMessage==null&&"tool".equals(entry.kind))continue;
                OxChatEntry copy=OxChatEntry.fromJsonArray(OxChatEntry.toJsonArray(Collections.singletonList(entry))).get(0);
                copy.turnId=turn.id;
                if(entry.contextMessage!=null){
                    JSONObject wire=new JSONObject(entry.contextMessage);
                    copy.role=wire.getString("role");
                    // user is legal here: a tool-produced image is appended as a
                    // user message with image_url parts, because OpenAI tool
                    // messages can only carry text. Rejecting it killed the whole
                    // conversation on the next turn ("历史模型消息类型无效").
                    if(!"assistant".equals(copy.role)&&!"tool".equals(copy.role)&&!"user".equals(copy.role))
                        throw new IOException("历史模型消息类型无效");
                    copy.content=wire.has("tool_calls")?wire.toString():wire.optString("content","");
                }
                result.add(copy);
            }
            if(turn.id.equals(currentUserId))break;
        }
        return result;
    }

    /** Trimming must not start inside a tool exchange or a split response. */
    public static int turnStart(List<OxChatEntry> history,int requested){
        int from=Math.max(0,Math.min(requested,Math.max(0,history.size()-1)));
        while(from>0&&Objects.equals(history.get(from).turnId,history.get(from-1).turnId))from--;
        return from;
    }

    public static JSONArray messages(List<OxChatEntry> history,int requested,String currentUserId,
            Attachments attachments) throws Exception {
        JSONArray result=new JSONArray();Map<String,Boolean> pending=new LinkedHashMap<>();
        int from=turnStart(history,requested);
        for(int i=from;i<history.size();i++){
            OxChatEntry entry=history.get(i);JSONObject wire;
            if(entry.contextMessage!=null)wire=new JSONObject(entry.contextMessage);
            else if("user".equals(entry.role))wire=user(entry,currentUserId,attachments);
            else wire=new JSONObject().put("role","assistant").put("content",entry.content==null?"":entry.content);
            String role=wire.getString("role");
            if(!"tool".equals(role))flushMissing(result,pending);
            if("tool".equals(role)){
                String id=wire.getString("tool_call_id");
                if(!pending.containsKey(id))throw new IOException("工具历史缺少关联调用");
                pending.remove(id);
            }
            if(wire.has("tool_calls")){
                JSONArray calls=wire.getJSONArray("tool_calls");
                for(int n=0;n<calls.length();n++){
                    JSONObject call=calls.getJSONObject(n);String id=call.getString("id");
                    if(id.isEmpty()||pending.containsKey(id))throw new IOException("工具调用标识无效");
                    if(!(call.getJSONObject("function").get("arguments") instanceof String))throw new IOException("工具参数历史格式无效");
                    pending.put(id,true);
                }
            }
            result.put(wire);
        }
        flushMissing(result,pending);return result;
    }
    /** Canonical source rows for native Harness reconciliation, without display segments/tool cards. */
    public interface HarnessAttachments { JSONObject describe(OxChatEntry entry) throws Exception; }
    public static JSONArray harnessRows(List<OxChatEntry> history,String currentUserId)throws Exception{return harnessRows(history,currentUserId,null);}
    public static JSONArray harnessRows(List<OxChatEntry> history, String currentUserId,HarnessAttachments attachments) throws Exception {
        JSONArray rows = new JSONArray();
        for (OxChatEntry entry : history) {
            if ("tool".equals(entry.kind) && entry.contextMessage == null) continue;
            JSONObject wire = entry.contextMessage == null ? null : new JSONObject(entry.contextMessage);
            String role = wire == null ? entry.role : wire.getString("role");
            String content = wire == null ? (entry.content == null ? "" : entry.content)
                    : wire.has("tool_calls") ? wire.toString() : wire.optString("content", "");
            JSONObject attachment=null;
            if ("user".equals(role)) {
                if (entry.replyToText != null && !entry.replyToText.isEmpty()) content = "（回复 "
                        + (entry.replyToSender == null ? "对方" : entry.replyToSender) + "：「" + entry.replyToText + "」）\n" + content;
                boolean attached = entry.imagePath != null && !entry.imagePath.isEmpty() || entry.filePath != null && !entry.filePath.isEmpty();
                if(attached){
                    if(attachments!=null)attachment=attachments.describe(entry);
                    if(attachment==null){
                        if(currentUserId.equals(id(entry)))throw new IOException("附件无法准备，正文与附件已保留，请检查本地副本后重试。");
                        content+="\n（历史附件「"+name(entry)+"」当前无法读取，不能假定仍可访问。）";
                    }else content+="\n（附件记录："+attachment.getString("name")+"；"+attachment.getString("kind")+"；"+attachment.getString("mime")+"；"+attachment.getLong("bytes")+"字节；sha256="+attachment.getString("sha256")+"；ID="+attachment.getString("id")+"。）";
                }
            }
            boolean complete = "assistant".equals(role) && (wire == null || !wire.has("tool_calls"));
            JSONObject row=new JSONObject().put("id", id(entry)).put("turn", entry.turnId == null ? "" : entry.turnId)
                    .put("role", role).put("content", content).put("final", complete);
            if(attachment!=null)row.put("attachment",attachment);rows.put(row);
        }
        return rows;
    }

    private static void flushMissing(JSONArray result,Map<String,Boolean> pending)throws Exception{
        for(String id:pending.keySet())result.put(new JSONObject().put("role","tool").put("tool_call_id",id)
                .put("content","[OrionekoX recovery] No durable tool result was recorded before this request was interrupted. Execution outcome is unknown. Do not assume success or repeat the action without confirmation."));
        pending.clear();
    }
    private static JSONObject user(OxChatEntry entry,String currentUserId,Attachments attachments)throws Exception{
        String text=entry.content==null?"":entry.content;
        if(entry.replyToText!=null&&!entry.replyToText.isEmpty())text="（回复 "+(entry.replyToSender==null?"对方":entry.replyToSender)+"：「"+entry.replyToText+"」）\n"+text;
        Object content=text;
        if(entry.imagePath!=null&&!entry.imagePath.isEmpty()){
            try{
                String data=attachments.image(entry);
                JSONArray parts=new JSONArray().put(new JSONObject().put("type","text").put("text",text.trim().isEmpty()?"（看这张图片）":text))
                        .put(new JSONObject().put("type","image_url").put("image_url",new JSONObject().put("url",data)));
                content=parts;
            }catch(IOException error){
                if(currentUserId.equals(entry.id))throw error;
                content=text+"\n（历史图片附件暂不可读取："+name(entry)+"。）";
            }
        }else if(entry.filePath!=null&&!entry.filePath.isEmpty()){
            String path=attachments.filePath(entry);
            content=text+(text.isEmpty()?"":"\n")+"（附件："+name(entry)+
                    (path==null?"，当前工作区中不可读取。）":"，工作区路径 "+path+"。可按格式使用文件工具读取。）");
        }
        return new JSONObject().put("role","user").put("content",content);
    }
    private static String name(OxChatEntry entry){return entry.fileName==null?"附件":entry.fileName;}
    public static String id(OxChatEntry entry) {
        return entry.id == null ? OxChatEntry.deriveId(entry.role, entry.ts, entry.content) : entry.id;
    }
    /** A projection and its canonical message are deleted together; never leave an orphan tool result. */
    public static void delete(List<OxChatEntry> entries, OxChatEntry target) {
        String targetId = id(target);
        OxChatEntry selected = null;
        for (OxChatEntry entry : entries) if (targetId.equals(id(entry))) { selected = entry; break; }
        if (selected == null) return;
        String turn = selected.turnId;
        if (turn == null) { entries.remove(selected); return; }
        boolean user = "user".equals(selected.role);
        boolean tools = "tool".equals(selected.kind);
        boolean reply = "reply".equals(selected.kind) || "reply_segment".equals(selected.kind);
        entries.removeIf(entry -> targetId.equals(id(entry)) || (turn.equals(entry.turnId) &&
                (user || (tools && "tool".equals(entry.kind)) ||
                (reply && ("reply".equals(entry.kind) || "reply_segment".equals(entry.kind))))));
    }
    public static void toggleStar(List<OxChatEntry> entries, String id) {
        for (OxChatEntry entry : entries) if (id.equals(id(entry))) {
            List<String> tags = new ArrayList<>();
            if (entry.tags != null) for (String tag : entry.tags.split(","))
                if (!tag.trim().isEmpty()) tags.add(tag.trim());
            if (!tags.remove("★")) tags.add("★");
            entry.tags = String.join(",", tags); return;
        }
    }
    public static List<OxChatEntry> visible(List<OxChatEntry> source,long now){
        List<OxChatEntry> out=new ArrayList<>();for(OxChatEntry entry:source)if(entry.availableAt<=now)out.add(entry);return out;
    }
}
