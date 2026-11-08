package org.telegram.ox.ui.chat;

import org.json.JSONArray;
import org.json.JSONObject;
import org.telegram.ox.OxChatEntry;
import org.telegram.ox.OxToolResult;

/** Read-only presentation of persisted protocol facts. Body punctuation is not a status. */
final class ToolPresentation {
    enum State { CALL, RESULT, FAILED, DENIED, TIMED_OUT, ACCEPTED, UNVERIFIED, EVENT, UNKNOWN }
    final State state;
    final String name, body, source, identity,explanation;
    final boolean multiple;

    private ToolPresentation(State state,String name,String body,String source,String identity,String explanation,boolean multiple){
        this.state=state;this.name=name;this.body=body;this.source=source;this.identity=identity;this.explanation=explanation;this.multiple=multiple;
    }
    String label(){
        switch(state){
            case CALL:return "调用请求";
            case RESULT:return "返回结果";
            case FAILED:return "执行失败";
            case DENIED:return "已拒绝";
            case TIMED_OUT:return "执行超时";
            case ACCEPTED:return "已提交";
            case UNVERIFIED:return "状态未确认";
            case EVENT:return "工具事件";
            default:return "工具记录";
        }
    }
    String section(){return state==State.CALL?(multiple?"调用内容":"参数"):state==State.EVENT?"事件内容":state==State.UNKNOWN?"记录内容":"输出";}
    String copyLabel(){return state==State.CALL?(multiple?"复制请求":"复制参数"):"复制输出";}
    boolean failure(){return state==State.FAILED||state==State.DENIED||state==State.TIMED_OUT;}
    String mark(){return failure()?"!":state==State.CALL?"↗":state==State.RESULT?"↳":state==State.UNVERIFIED?"?":"·";}
    private static JSONObject object(String value){
        if(value==null)return null;
        try{return new JSONObject(value);}catch(Exception ignored){return null;}
    }
    private static String value(JSONObject object,String key,String fallback){
        if(object==null||!object.has(key)||object.isNull(key))return fallback;
        Object value=object.opt(key);return value instanceof String?(String)value:String.valueOf(value);
    }
    static ToolPresentation of(OxChatEntry entry){
        JSONObject payload=object(entry.payload),wire=object(entry.contextMessage);
        JSONObject event=payload==null?null:payload.optJSONObject("harness_event");
        String fallback=entry.content==null?"":entry.content;
        String name=value(payload,"t","工具");
        String body=value(payload,"b",fallback),identity="",explanation="";boolean multiple=false;
        String source=event!=null?entry.payload:wire!=null?entry.contextMessage:entry.payload!=null?entry.payload:fallback;
        State state=State.UNKNOWN;
        if(event!=null){
            String type=event.optString("type","");
            name=value(event,"name",name);identity=value(event,"id","");
            if("tool_call".equals(type)){
                state=State.CALL;body=value(event,"arguments",body);
            }else if("tool_result".equals(type)){
                state=event.optBoolean("is_error",false)?State.FAILED:State.RESULT;
                body=value(event,"content",body);
            }else{state=State.EVENT;body=event.toString();}
        }else if(wire!=null){
            JSONArray calls=wire.optJSONArray("tool_calls");
            if(calls!=null&&calls.length()>0){
                state=State.CALL;
                // Keep multi-call arguments together; never invent or merge wire IDs.
                if(calls.length()==1){
                    JSONObject call=calls.optJSONObject(0),fn=call==null?null:call.optJSONObject("function");
                    name=value(fn,"name",name);identity=value(call,"id","");
                    body=value(fn,"arguments",body);
                    explanation=value(wire,"content","");
                }else{name=calls.length()+" 个工具请求";body=entry.contextMessage;multiple=true;}
            }else if("tool".equals(wire.optString("role"))){
                identity=value(wire,"tool_call_id","");body=value(wire,"content",body);
                String raw=value(payload,"b",body);
                OxToolResult outcome=OxToolResult.fromMetadata(payload==null?null:payload.optJSONObject("result"),identity,raw,body);
                if(outcome==null)state=State.UNVERIFIED;
                else {body=raw;
                    if(outcome.exitCode!=null)explanation="退出码："+outcome.exitCode;
                    if(outcome.outputTruncated)explanation+=(explanation.isEmpty()?"":"\n")+"输出超过工具上限，已截断。";
                    if(outcome.diagnostic!=null)explanation+=(explanation.isEmpty()?"":"\n")+outcome.diagnostic;
                    switch(outcome.state){
                    case SUCCEEDED:state=State.RESULT;break;
                    case FAILED:state=State.FAILED;break;
                    case DENIED:state=State.DENIED;break;
                    case TIMED_OUT:state=State.TIMED_OUT;break;
                    case ACCEPTED:state=State.ACCEPTED;break;
                    default:state=State.UNVERIFIED;
                }}
            }
        }
        // Historical API e was guessed from output text. Preserve it on disk, never
        // turn that guess into a confirmed outcome or silently rewrite the journal.
        return new ToolPresentation(state,name,body,source,identity,explanation,multiple);
    }
}
