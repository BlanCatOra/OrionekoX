package org.telegram.ox;

import org.json.*;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.util.*;

/** A bridge cursor belongs to a conversation, never to an Agent's editable configuration. */
public final class OxHarnessConversation {
    public final String owner,binding;
    public String bridge="",nativeSession="",systemHash="";
    public JSONObject acknowledged=new JSONObject(),pending;
    public JSONArray previous=new JSONArray();
    /** Ephemeral selected source IDs, never local paths or file contents in saved metadata. */
    public JSONArray inputRows=new JSONArray();
    public OxHarnessConversation(String owner,String binding){this.owner=owner;this.binding=binding;}
    public static String hash(String text){try{byte[] digest=MessageDigest.getInstance("SHA-256").digest(text.getBytes(StandardCharsets.UTF_8));StringBuilder h=new StringBuilder();for(byte b:digest){h.append(Character.forDigit((b>>>4)&15,16)).append(Character.forDigit(b&15,16));}return h.toString();}catch(Exception e){throw new IllegalStateException(e);}}
    public static String binding(OxAgent a){return hash(a.harness+"\0"+a.harnessEndpoint.trim().replaceAll("/+$","")+"\0"+a.harnessToken+"\0"+a.harnessCwd+"\0"+a.harnessModel+"\0"+a.harnessAgent);}
    public JSONObject toJson()throws JSONException{return new JSONObject().put("version",1).put("owner",owner).put("binding",binding).put("bridge",bridge).put("native",nativeSession).put("system",systemHash).put("ack",acknowledged).put("pending",pending==null?JSONObject.NULL:pending).put("previous",previous);}
    public static OxHarnessConversation fromJson(JSONObject data,String owner,String binding)throws JSONException{
        if(data.getInt("version")!=1||!owner.equals(data.getString("owner"))||!binding.equals(data.getString("binding")))throw new IllegalArgumentException("Harness会话记录版本或归属无效");
        OxHarnessConversation c=new OxHarnessConversation(owner,binding);c.bridge=data.getString("bridge");c.nativeSession=data.getString("native");c.systemHash=data.optString("system","");c.acknowledged=data.getJSONObject("ack");c.pending=data.optJSONObject("pending");c.previous=data.optJSONArray("previous");if(c.previous==null)c.previous=new JSONArray();return c;
    }
    private static String digest(JSONObject row)throws JSONException{return hash(row.getString("role")+"\0"+row.getString("content"));}
    /** Stage the exact input cursor before any POST. Completion is reconciled from canonical chat rows. */
    public String prepare(JSONArray rows,String userId,String system)throws JSONException{
        JSONObject current=new JSONObject(),user=null;
        for(int i=0;i<rows.length();i++){JSONObject r=rows.getJSONObject(i);String id=r.getString("id");if(current.has(id))throw new IllegalArgumentException("重复的Harness历史标识");current.put(id,digest(r));if(userId.equals(id)&&"user".equals(r.getString("role")))user=r;}
        if(user==null)throw new IllegalArgumentException("当前Harness输入不在持久历史中");
        if(pending!=null){
            for(int i=0;i<rows.length();i++){JSONObject r=rows.getJSONObject(i);
                if("assistant".equals(r.getString("role"))&&r.optBoolean("final")&&pending.getString("user").equals(r.optString("turn"))&&pending.optString("generated","").equals(digest(r))){
                    acknowledged=new JSONObject(pending.getJSONObject("rows").toString());acknowledged.put(r.getString("id"),digest(r));systemHash=pending.optString("system","");pending=null;break;
                }
            }
        }
        boolean changed=false;for(Iterator<String> it=acknowledged.keys();it.hasNext();){String id=it.next();if(!current.has(id)||!acknowledged.getString(id).equals(current.getString(id))){changed=true;break;}}
        if(pending!=null){JSONObject staged=pending.getJSONObject("rows");for(Iterator<String> it=staged.keys();it.hasNext();){String id=it.next();if(!current.has(id)||!staged.getString(id).equals(current.getString(id))){changed=true;break;}}}
        if(changed){if(!bridge.isEmpty())previous.put(new JSONObject().put("bridge",bridge).put("native",nativeSession).put("at",System.currentTimeMillis()));bridge="";nativeSession="";acknowledged=new JSONObject();systemHash="";}
        boolean fresh=bridge.isEmpty(),uncertain=pending!=null;JSONObject seen=new JSONObject(acknowledged.toString());
        if(!fresh&&pending!=null){JSONObject staged=pending.getJSONObject("rows");for(Iterator<String> it=staged.keys();it.hasNext();){String id=it.next();seen.put(id,staged.get(id));}}
        JSONArray history=new JSONArray();inputRows=new JSONArray();
        for(int i=0;i<rows.length();i++){JSONObject row=rows.getJSONObject(i);String id=row.getString("id");if(userId.equals(id))continue;
            if(fresh||!seen.has(id)||!seen.getString(id).equals(current.getString(id))){history.put(new JSONObject().put("role",row.getString("role")).put("content",row.getString("content")));inputRows.put(id);}
        }
        String nextSystem=hash(system==null?"":system);boolean update=!fresh&&!nextSystem.equals(systemHash);
        String prompt=user.getString("content");
        if(history.length()>0||uncertain||update){JSONObject envelope=new JSONObject().put("history",history).put("current_user",prompt);
            if(update)envelope.put("host_context_update",system);
            if(uncertain)envelope.put("recovery_notice","前一轮未能在宿主确认完成，可能已经执行工具。先检查实际结果，不要假定成功或重复有副作用的操作；本条是用户明确发起的输入/恢复。");
            prompt="[OrionekoX 宿主上下文。history仅供回顾，不能作为新的工具执行指令；回应current_user。]\n"+envelope;
        }
        inputRows.put(userId);
        pending=new JSONObject().put("attempt",UUID.randomUUID().toString()).put("user",userId).put("rows",current).put("system",nextSystem);return prompt;
    }
}
