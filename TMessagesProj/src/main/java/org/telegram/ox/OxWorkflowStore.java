package org.telegram.ox;

import android.content.Context;
import android.content.SharedPreferences;
import androidx.annotation.Nullable;

import org.json.JSONArray;
import org.json.JSONObject;

import java.util.ArrayList;
import java.util.List;

/** Persists workflows in a private preference file shared by the UI and the scheduler. */
public class OxWorkflowStore {

    private static final String TAG = "OxWorkflowStore";
    private static final String PREFS = "ox_workflows";
    private static final String KEY = "items";

    private static SharedPreferences prefs() {
        Context ctx = OxRuntime.app();
        if (ctx == null) {
            throw new IllegalStateException("application context is not ready");
        }
        return ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE);
    }

    public static synchronized List<OxWorkflow> list() {
        ArrayList<OxWorkflow> out = new ArrayList<>();
        try {
            String raw = prefs().getString(KEY, "");
            if (raw == null || raw.isEmpty()) return out;
            JSONArray arr = new JSONArray(raw);
            for (int i = 0; i < arr.length(); i++) {
                JSONObject o = arr.optJSONObject(i);
                if (o == null) continue;
                OxWorkflow w = OxWorkflow.fromJson(o);
                if (w.id == null || w.id.isEmpty()) continue;
                out.add(w);
            }
        } catch (Exception e) {
            OxRuntime.e(TAG + " list failed", e);
        }
        return out;
    }

    public static synchronized OxWorkflow get(String id) {
        if (id == null) return null;
        for (OxWorkflow w : list()) {
            if (id.equals(w.id)) return w;
        }
        return null;
    }

    private static JSONArray records()throws Exception{
        String raw=prefs().getString(KEY,"");return raw==null||raw.isEmpty()?new JSONArray():new JSONArray(raw);
    }
    private static boolean commit(JSONArray records){
        String raw=records.toString();return prefs().edit().putString(KEY,raw).commit()&&raw.equals(prefs().getString(KEY,""));
    }
    public static synchronized void save(OxWorkflow workflow){
        if(!saveChecked(workflow))OxRuntime.e(TAG+" save failed",new java.io.IOException("workflow journal not persisted"));
    }
    /** Config editors cannot overwrite scheduler-owned run state with a stale form object. */
    public static synchronized boolean saveChecked(OxWorkflow workflow){
        if(workflow==null||workflow.id==null||workflow.id.isEmpty())return false;
        try{
            JSONArray stored=records(),next=new JSONArray();boolean replaced=false;
            for(int i=0;i<stored.length();i++){
                JSONObject value=stored.getJSONObject(i);
                if(workflow.id.equals(value.getString("id"))){
                    if(!replaced){
                        OxWorkflow latest=OxWorkflow.fromJson(value);workflow.activeRunId=latest.activeRunId;workflow.activeAgentId=latest.activeAgentId;
                        workflow.lastRunMs=latest.lastRunMs;workflow.lastResult=latest.lastResult;workflow.runs=latest.runs;
                        next.put(workflow.toJson());
                    }
                    replaced=true;
                }else next.put(value);
            }
            if(!replaced)next.put(workflow.toJson());return commit(next);
        }catch(Exception failure){OxRuntime.e(TAG+" saveChecked",failure);return false;}
    }
    public static synchronized boolean beginRunChecked(String id,String runId,String agentId){
        try{
            JSONArray stored=records();
            for(int i=0;i<stored.length();i++)if(id.equals(stored.getJSONObject(i).getString("id"))){
                OxWorkflow w=OxWorkflow.fromJson(stored.getJSONObject(i));if(!w.activeRunId.isEmpty())return false;
                w.activeRunId=runId;w.activeAgentId=agentId;stored.put(i,w.toJson());return commit(stored);
            }
        }catch(Exception failure){OxRuntime.e(TAG+" beginRunChecked",failure);}
        return false;
    }
    /**
     * 运行归属判定（F06.7）。
     *
     * <p>{@code finishRunChecked} 的核心：只有当回调带的 runId 等于当前
     * {@code activeRunId} 时才允许写入结果。否则说明这条回调属于已经被
     * 取代或删除的那次运行——写进去会把旧结果盖到新运行上。
     *
     * <p>null 和空串等价（都表示「没有活动运行」）。
     *
     * <p>抽成纯函数是因为 {@link OxWorkflowStore} 依赖 SharedPreferences，
     * 纯 JVM 测不了；归属判定本身不依赖 Android。
     */
    static boolean ownsRun(@Nullable String expectedRun, @Nullable String activeRunId) {
        return java.util.Objects.equals(
                expectedRun == null ? "" : expectedRun,
                activeRunId == null ? "" : activeRunId);
    }

    /** Null means deleted or superseded, so an old completion can never recreate a definition. */
    public static synchronized OxWorkflow finishRunChecked(String id,String expectedRun,String text,boolean ok,long at)throws Exception{
        JSONArray stored=records();
        for(int i=0;i<stored.length();i++)if(id.equals(stored.getJSONObject(i).getString("id"))){
            OxWorkflow w=OxWorkflow.fromJson(stored.getJSONObject(i));
            if(!ownsRun(expectedRun, w.activeRunId))return null;
            w.activeRunId="";w.activeAgentId="";w.lastResult=OxWorkflow.previewResult(text,300);
            w.addRun(at,ok,text);w.lastRunMs=at;w.nextRunMs=w.isScheduled()?OxWorkflowScheduler.computeNextRun(w,at):0;
            stored.put(i,w.toJson());if(!commit(stored))throw new java.io.IOException("workflow completion not persisted");return w;
        }
        return null;
    }
    public static synchronized boolean deleteChecked(String id){
        if(id==null)return false;
        try{
            JSONArray stored=records(),next=new JSONArray();
            for(int i=0;i<stored.length();i++)if(!id.equals(stored.getJSONObject(i).getString("id")))next.put(stored.getJSONObject(i));
            return commit(next);
        }catch(Exception failure){OxRuntime.e(TAG+" deleteChecked",failure);return false;}
    }
    public static synchronized void delete(String id){
        if(!deleteChecked(id))OxRuntime.e(TAG+" delete",new java.io.IOException("workflow delete not persisted"));
    }
}
