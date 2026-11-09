package org.telegram.ox;

import org.json.JSONObject;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.util.Locale;
import java.util.Objects;

/** Execution facts plus untouched output. Local metadata never becomes an extra wire field. */
public final class OxToolResult {
    public enum State { SUCCEEDED, FAILED, DENIED, TIMED_OUT, ACCEPTED, UNKNOWN }
    public final State state;
    public final String output,source;
    public final Integer exitCode;
    public final boolean outputTruncated;
    public final String diagnostic;
    /**
     * 工具产出的图片路径，没有就是 null。
     *
     * <p>OpenAI 的 tool 消息 content 只能是字符串，放不了图片。所以图片
     * 不塞进 modelContent，而是记在这里，由运行时在下一轮把它作为
     * user 消息的 image_url 注入。这样协议合法，模型也真能看到图。
     */
    public final String imagePath;

    private OxToolResult(State state,String output,String source,Integer exitCode,boolean truncated,String diagnostic){
        this(state,output,source,exitCode,truncated,diagnostic,null);
    }

    private OxToolResult(State state,String output,String source,Integer exitCode,boolean truncated,String diagnostic,String imagePath){
        if(state==null||output==null||source==null||source.isEmpty())throw new IllegalArgumentException("tool result");
        this.state=state;this.output=output;this.source=source;this.exitCode=exitCode;this.outputTruncated=truncated;this.diagnostic=diagnostic;this.imagePath=imagePath;
    }

    /** 带图片引用的结果；图片不进 modelContent。 */
    public static OxToolResult succeededWithImage(String output,String imagePath){
        return new OxToolResult(State.SUCCEEDED,output,"tool_contract",null,false,null,imagePath);
    }
    public static OxToolResult of(State state,String output,String source){return new OxToolResult(state,output,source,null,false,null);}
    public OxToolResult processDetails(Integer code,boolean truncated,String diagnostic){return new OxToolResult(state,output,source,code,truncated,diagnostic,imagePath);}
    public static OxToolResult succeeded(String output){return of(State.SUCCEEDED,output,"tool_contract");}
    public static OxToolResult unknown(String output){return of(State.UNKNOWN,output,"legacy_return");}
    public static OxToolResult failed(String output,String source){return of(State.FAILED,output,source);}
    public static OxToolResult denied(String output,String source){return of(State.DENIED,output,source);}
    public static OxToolResult thrown(Throwable error){return failed("error: "+(error.getMessage()==null?error.getClass().getSimpleName():error.getMessage()),"exception");}
    public static OxToolResult decision(boolean ok,State yesState,String yes,String no,String source){return ok?of(yesState,yes,source):failed(no,source);}
    public boolean failed(){return state==State.FAILED||state==State.DENIED||state==State.TIMED_OUT;}

    private void putDetails(JSONObject target)throws Exception{
        if(exitCode==null&&!outputTruncated&&diagnostic==null)return;
        JSONObject details=new JSONObject();if(exitCode!=null)details.put("exit_code",exitCode);
        if(outputTruncated)details.put("truncated",true);if(diagnostic!=null)details.put("diagnostic",diagnostic);
        target.put("details",details);
    }
    /** Standard role=tool content string. Even JSON-looking raw output stays one string value. */
    public String modelContent()throws Exception{
        JSONObject value=new JSONObject().put("version",1).put("status",state.name().toLowerCase(Locale.ROOT)).put("source",source).put("output",output);
        putDetails(value);return value.toString();
    }
    public boolean matchesModelContent(String content){
        try{
            JSONObject value=new JSONObject(content);
            if(value.optInt("version")!=1||!state.name().toLowerCase(Locale.ROOT).equals(value.optString("status"))
                    ||!source.equals(value.optString("source"))||!(value.get("output") instanceof String)||!output.equals(value.getString("output")))return false;
            OxToolResult details=readDetails(value,this);
            return Objects.equals(exitCode,details.exitCode)&&outputTruncated==details.outputTruncated&&Objects.equals(diagnostic,details.diagnostic);
        }catch(Exception malformed){return false;}
    }
    public JSONObject metadata(String name,String callId)throws Exception{return metadata(name,callId,modelContent());}
    public JSONObject metadata(String name,String callId,String modelContent)throws Exception{
        if(name==null||name.isEmpty()||callId==null||callId.isEmpty()||!matchesModelContent(modelContent))throw new IllegalArgumentException("Missing or inconsistent tool identity/content");
        JSONObject value=new JSONObject().put("version",1).put("status",state.name().toLowerCase(Locale.ROOT)).put("source",source)
                .put("tool",name).put("call_id",callId).put("output_sha256",digest(output)).put("model_content_sha256",digest(modelContent));
        putDetails(value);return value;
    }
    /** Hashes detect stale association; they do not authenticate an imported journal. */
    public static OxToolResult fromMetadata(JSONObject metadata,String callId,String output,String modelContent){
        if(metadata==null||metadata.optInt("version")!=1||callId==null||callId.isEmpty()||output==null||modelContent==null)return null;
        try{
            if(!callId.equals(metadata.getString("call_id"))||!digest(output).equals(metadata.getString("output_sha256"))
                    ||!digest(modelContent).equals(metadata.getString("model_content_sha256"))||metadata.getString("tool").isEmpty())return null;
            OxToolResult result=readDetails(metadata,of(State.valueOf(metadata.getString("status").toUpperCase(Locale.ROOT)),output,metadata.getString("source")));
            return result.matchesModelContent(modelContent)?result:null;
        }catch(Exception malformed){return null;}
    }
    private static OxToolResult readDetails(JSONObject parent,OxToolResult result)throws Exception{
        if(!parent.has("details"))return result.processDetails(null,false,null);
        JSONObject details=parent.getJSONObject("details");Integer exit=null;boolean truncated=false;String diagnostic=null;
        if(details.has("exit_code")){
            Object value=details.get("exit_code");if(!(value instanceof Number))throw new IllegalArgumentException("exit_code");
            double number=((Number)value).doubleValue();if(number<Integer.MIN_VALUE||number>Integer.MAX_VALUE||number!=Math.rint(number))throw new IllegalArgumentException("exit_code");exit=((Number)value).intValue();
        }
        if(details.has("truncated")){if(!(details.get("truncated") instanceof Boolean))throw new IllegalArgumentException("truncated");truncated=details.getBoolean("truncated");}
        if(details.has("diagnostic")){if(!(details.get("diagnostic") instanceof String))throw new IllegalArgumentException("diagnostic");diagnostic=details.getString("diagnostic");}
        return result.processDetails(exit,truncated,diagnostic);
    }
    private static String digest(String output){
        try{
            byte[] bytes=MessageDigest.getInstance("SHA-256").digest(output.getBytes(StandardCharsets.UTF_8));StringBuilder value=new StringBuilder(64);
            for(byte b:bytes)value.append(String.format(Locale.ROOT,"%02x",b&255));return value.toString();
        }catch(java.security.NoSuchAlgorithmException impossible){throw new IllegalStateException(impossible);}
    }
}
