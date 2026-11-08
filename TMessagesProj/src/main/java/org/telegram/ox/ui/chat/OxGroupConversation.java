package org.telegram.ox.ui.chat;

import org.json.JSONArray;
import org.json.JSONObject;
import org.telegram.ox.OxAgent;
import org.telegram.ox.OxChatEntry;
import java.io.IOException;
import java.util.*;

/** Durable member jobs and per-member model views over one group conversation. */
public final class OxGroupConversation {
    private OxGroupConversation() { }
    public static final class Job {
        public final String id,userId,agentId,name,delivery,error;
        Job(String userId,JSONObject slot) throws Exception {
            this.userId=userId;id=slot.getString("id");agentId=slot.getString("agent");name=slot.optString("name",agentId);
            delivery=slot.getString("delivery");error=slot.optString("error","");
        }
    }
    public static void prepare(OxChatEntry user,List<OxAgent> members)throws Exception{
        if(members.isEmpty())throw new IOException("群里没有 Agent");
        JSONArray slots=new JSONArray();Set<String> unique=new HashSet<>();
        for(OxAgent agent:members)if(agent!=null&&agent.id!=null&&unique.add(agent.id))slots.put(new JSONObject()
                .put("id",UUID.randomUUID().toString()).put("agent",agent.id).put("name",agent.name==null?agent.id:agent.name).put("delivery","queued"));
        if(slots.length()==0)throw new IOException("群里没有可用成员");
        user.kind="group_request";user.payload=new JSONObject().put("members",slots).toString();user.delivery="queued";
    }
    public static List<Job> jobs(List<OxChatEntry> source)throws Exception{
        List<Job> jobs=new ArrayList<>();
        for(OxChatEntry entry:source)if("user".equals(entry.role)&&"group_request".equals(entry.kind)){
            JSONArray slots=slots(entry);for(int i=0;i<slots.length();i++)jobs.add(new Job(entry.id,slots.getJSONObject(i)));
        }
        return jobs;
    }
    private static JSONArray slots(OxChatEntry user)throws Exception{return new JSONObject(user.payload).getJSONArray("members");}
    public static void status(List<OxChatEntry> source,String jobId,String delivery,String error)throws Exception{
        for(OxChatEntry user:source)if("group_request".equals(user.kind)){
            JSONObject payload=new JSONObject(user.payload);JSONArray slots=payload.getJSONArray("members");boolean changed=false;
            for(int i=0;i<slots.length();i++)if(jobId.equals(slots.getJSONObject(i).getString("id"))){
                slots.getJSONObject(i).put("delivery",delivery).put("error",error==null?"":error);changed=true;break;
            }
            if(!changed)continue;
            boolean sending=false,queued=false,failed=false,complete=false,cancelled=false,interrupted=false;
            for(int i=0;i<slots.length();i++){
                String state=slots.getJSONObject(i).getString("delivery");
                sending|="sending".equals(state);queued|="queued".equals(state);complete|="complete".equals(state);
                failed|="failed".equals(state);cancelled|="cancelled".equals(state);interrupted|="interrupted".equals(state);
            }
            user.delivery=sending?"sending":queued?"queued":interrupted?"interrupted":failed?(complete?"partial":"failed"):cancelled?(complete?"partial":"cancelled"):"complete";
            user.payload=payload.toString();return;
        }
        throw new IOException("群成员请求不存在");
    }
    public static void recover(List<OxChatEntry> source)throws Exception{
        for(Job job:jobs(source))if("sending".equals(job.delivery)||"queued".equals(job.delivery))status(source,job.id,"interrupted","进程结束前未完成，请明确重试");
    }
    public static void cancel(List<OxChatEntry> source,String id)throws Exception{
        for(Job job:jobs(source))if((id.equals(job.id)||id.equals(job.userId))&&("queued".equals(job.delivery)||"sending".equals(job.delivery)))status(source,job.id,"cancelled","");
    }
    public static void retry(List<OxChatEntry> source,String id)throws Exception{
        for(Job job:jobs(source))if((id.equals(job.id)||id.equals(job.userId))&&("failed".equals(job.delivery)||"interrupted".equals(job.delivery)||"cancelled".equals(job.delivery)))
            status(source,job.id,hasFinal(source,job.id)?"complete":"queued","");
    }
    public static boolean hasFinal(List<OxChatEntry> source,String id)throws Exception{
        for(OxChatEntry entry:source)if(id.equals(entry.turnId)&&entry.contextMessage!=null){JSONObject wire=new JSONObject(entry.contextMessage);
            if("assistant".equals(wire.optString("role"))&&!wire.has("tool_calls"))return true;}
        return false;
    }
    /** Current member never sees another member's answer to this same prompt. Prior rounds retain attribution. */
    public static List<OxChatEntry> history(List<OxChatEntry> source,Job current)throws Exception{
        Map<String,List<OxChatEntry>> byTurn=new LinkedHashMap<>();
        for(OxChatEntry row:source)if(!"user".equals(row.role)&&row.turnId!=null)byTurn.computeIfAbsent(row.turnId,k->new ArrayList<>()).add(row);
        List<OxChatEntry> result=new ArrayList<>();List<OxChatEntry> legacy=new ArrayList<>();
        for(OxChatEntry row:source){
            if("user".equals(row.role)){
                if(!legacy.isEmpty()){appendLegacy(result,legacy,current);legacy.clear();}
                if(!"group_request".equals(row.kind)){legacy.add(row);continue;}
                JSONArray slots=slots(row);boolean currentRound=current.userId.equals(row.id);
                boolean hasRecorded=false;for(int n=0;n<slots.length();n++)hasRecorded|=byTurn.containsKey(slots.getJSONObject(n).getString("id"));
                if(!currentRound&&!hasRecorded&&Arrays.asList("failed","cancelled","interrupted").contains(row.delivery))continue;
                OxChatEntry user=copy(row);user.turnId=row.id;result.add(user);
                for(int n=0;n<slots.length();n++){
                    JSONObject slot=slots.getJSONObject(n);String turn=slot.getString("id");boolean own=current.agentId.equals(slot.getString("agent"));
                    if(currentRound&&!turn.equals(current.id))continue;
                    for(OxChatEntry answer:byTurn.getOrDefault(turn,Collections.emptyList())){
                        if(answer.contextSkip)continue;
                        OxChatEntry view=copy(answer);view.turnId=row.id;
                        if(own){
                            if(view.contextMessage!=null){JSONObject wire=new JSONObject(view.contextMessage);view.role=wire.getString("role");view.content=wire.has("tool_calls")?wire.toString():wire.optString("content","");}
                            result.add(view);
                        }else if(answer.contextMessage!=null){
                            JSONObject wire=new JSONObject(answer.contextMessage);
                            if("assistant".equals(wire.optString("role"))&&!wire.has("tool_calls")){
                                view.role="user";view.contextMessage=null;view.content="[群成员「"+slot.optString("name",slot.getString("agent"))+"」的历史发言]\n"+wire.optString("content","");result.add(view);
                            }
                        }
                    }
                }
                if(currentRound)return result;
            }else if(row.turnId==null)legacy.add(row);
        }
        throw new IOException("群用户请求不存在");
    }
    private static void appendLegacy(List<OxChatEntry> result,List<OxChatEntry> legacy,Job current)throws Exception{
        String turn=legacy.get(0).id;
        for(OxChatEntry row:legacy){if(row.contextSkip||"system".equals(row.role)||"tool".equals(row.kind))continue;
            OxChatEntry view=copy(row);view.turnId=turn;
            if("assistant".equals(view.role)&&!current.name.equals(view.sender)&&!current.agentId.equals(view.sender)){
                view.role="user";view.content="[群成员「"+(view.sender==null?"未记录姓名":view.sender)+"」的历史发言]\n"+view.content;
            }
            result.add(view);
        }
    }
    private static OxChatEntry copy(OxChatEntry entry)throws Exception{return OxChatEntry.fromJsonArray(OxChatEntry.toJsonArray(Collections.singletonList(entry))).get(0);}
}
