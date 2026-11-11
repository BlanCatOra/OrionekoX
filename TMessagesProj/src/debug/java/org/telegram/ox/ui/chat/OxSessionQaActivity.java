package org.telegram.ox.ui.chat;

import android.app.Dialog;
import android.content.*;
import android.os.Bundle;
import android.view.View;
import android.view.ViewGroup;
import android.widget.*;
import org.json.*;
import org.telegram.ox.*;
import org.telegram.ox.OxChatSession;
import org.telegram.ox.OxConversation;
import java.io.*;
import java.lang.reflect.Field;
import java.nio.charset.StandardCharsets;

/** Debug-only commands exercise the real composer, Activity and per-Agent session. */
public final class OxSessionQaActivity extends OxChatActivity {
    private BroadcastReceiver receiver;
    private OxWorkflow staleWorkflow;
    private boolean staleCompletionRejected;
    private boolean dropNextSendAck;
    private int droppedSendAcks;
    private String id;
    @Override protected void onCreate(Bundle state){
        String fixture=getIntent().getStringExtra("fixture");
        if(fixture==null)fixture="smoke";
        if(!fixture.matches("[a-z0-9-]{1,40}"))throw new IllegalArgumentException("fixture");
        id="qa-r3-session-"+fixture;
        OxAgent agent=new OxAgent();agent.id=id;agent.name="会话回归 "+fixture;agent.baseUrl="http://127.0.0.1:8767/v1";agent.apiKey="qa-local-only";agent.model=fixture;agent.agentsMd="Local controlled conversation fixture.";agent.memoryMode="off";agent.contextLength=32000;agent.memoryThreshold=9999;
        try{agent.toolsPolicy.put("read_file","ask");}catch(Exception error){throw new RuntimeException(error);}
        OxAgentStore.saveAgent(agent);
        try{File file=OxAgentStore.resolveWorkspace(id,"fixture.txt");try(FileOutputStream output=new FileOutputStream(file)){output.write("SESSION_TOOL_REAL_FILE".getBytes(StandardCharsets.UTF_8));}}catch(Exception error){throw new RuntimeException(error);}
        if(state==null&&getIntent().getBooleanExtra("init",false)){OxAgentStore.saveChat(id,new java.util.ArrayList<>());for(OxWorkflow w:OxWorkflowStore.list())if(id.equals(w.agentId)&&w.id.startsWith("qa-workflow-"))OxWorkflowStore.deleteChecked(w.id);OxMode.setSplitMode("off");}
        getIntent().putExtra("agent_id",id);super.onCreate(state);
        try{OxChatView.OnSend send=(OxChatView.OnSend)field(chat(),OxChatView.class,"onSend");chat().setOnSend(text->{boolean accepted=send.onSend(text);if(accepted&&dropNextSendAck){dropNextSendAck=false;droppedSendAcks++;return false;}return accepted;});}catch(Exception error){throw new RuntimeException(error);}
        receiver=new BroadcastReceiver(){@Override public void onReceive(Context context,Intent intent){command(intent);}};
        IntentFilter filter=new IntentFilter(getPackageName()+".SESSION_QA");
        if(android.os.Build.VERSION.SDK_INT>=33)registerReceiver(receiver,filter,Context.RECEIVER_EXPORTED);else registerReceiver(receiver,filter);
    }
    @Override protected void onDestroy(){if(receiver!=null)unregisterReceiver(receiver);super.onDestroy();}
    private Object field(Object owner,Class<?> type,String name)throws Exception{Field f=type.getDeclaredField(name);f.setAccessible(true);return f.get(owner);}
    private OxChatView chat()throws Exception{return (OxChatView)field(this,OxChatActivity.class,"chat");}
    private OxChatSession session()throws Exception{return (OxChatSession)field(this,OxChatActivity.class,"session");}
    private TextView button(View view,String text){if(view instanceof TextView&&text.contentEquals(((TextView)view).getText()))return (TextView)view;if(view instanceof ViewGroup)for(int i=0;i<((ViewGroup)view).getChildCount();i++){TextView found=button(((ViewGroup)view).getChildAt(i),text);if(found!=null)return found;}return null;}
    private void command(Intent intent){try{
        if(!id.equals("qa-r3-session-"+intent.getStringExtra("fixture")))return;
        String op=intent.getStringExtra("op"),nonce=intent.getStringExtra("nonce");
        EditText input=(EditText)field(chat(),OxChatView.class,"input");
        if("workflow".equals(op)||"workflow_timeout".equals(op)){
            String wid="qa-workflow-"+intent.getStringExtra("wid");OxWorkflow w=OxWorkflowStore.get(wid);
            if(w==null)w=new OxWorkflow(wid,"工作流回归",id,intent.getStringExtra("text"));
            if(!OxWorkflowStore.saveChecked(w))throw new IOException("workflow save");staleWorkflow=OxWorkflow.fromJson(w.toJson());
            Intent run=new Intent(this,"workflow_timeout".equals(op)?OxShortWorkflowQaService.class:OxWorkflowService.class).putExtra(OxWorkflowScheduler.EXTRA_ID,wid);
            if(android.os.Build.VERSION.SDK_INT>=26)startForegroundService(run);else startService(run);return;
        }
        if("workflow_recover".equals(op)){startService(new Intent(this,OxWorkflowService.class));return;}
        if("workflow_stop".equals(op)){stopService(new Intent(this,OxWorkflowService.class));stopService(new Intent(this,OxShortWorkflowQaService.class));return;}
        if("workflow_stale_edit".equals(op)){staleWorkflow.name="运行中改名";staleWorkflow.prompt="下一次的新正文";if(!OxWorkflowStore.saveChecked(staleWorkflow))throw new IOException("stale config save");return;}
        if("workflow_snapshot".equals(op)){staleWorkflow=OxWorkflowStore.get("qa-workflow-"+intent.getStringExtra("wid"));return;}
        if("workflow_finish_stale".equals(op)){staleCompletionRejected=OxWorkflowStore.finishRunChecked(staleWorkflow.id,staleWorkflow.activeRunId,"OLD_CALLBACK",true,System.currentTimeMillis())==null;return;}
        if("workflow_edit".equals(op)){OxWorkflow w=OxWorkflowStore.get("qa-workflow-"+intent.getStringExtra("wid"));w.name="运行中改名";w.prompt="下一次的新正文";if(!OxWorkflowStore.saveChecked(w))throw new IOException("workflow edit");return;}
        if("workflow_delete".equals(op)){if(!OxWorkflowStore.deleteChecked("qa-workflow-"+intent.getStringExtra("wid")))throw new IOException("delete not saved");return;}
        if("drop_ack".equals(op)){dropNextSendAck=true;return;}
        if("normal_ack".equals(op)){dropNextSendAck=false;return;}
        if("qa_style".equals(op)){
            String key=intent.getStringExtra("skin");
            try(InputStream source=getAssets().open("oxskin/all-skins.json")){
                java.io.ByteArrayOutputStream bytes=new java.io.ByteArrayOutputStream();byte[] buffer=new byte[8192];int count;
                while((count=source.read(buffer))!=-1)bytes.write(buffer,0,count);
                JSONObject skins=new JSONObject(new String(bytes.toByteArray(),StandardCharsets.UTF_8));
                org.telegram.ox.ui.skin.SkinDocument doc=org.telegram.ox.ui.skin.SkinDocument.fromJson(skins.getJSONObject(key));
                OxMode.setModernMaterialEnabled(!"legacy".equals(intent.getStringExtra("material")));
                if(OxMode.isModernMaterialEnabled())OxMode.setMaterialStudy(intent.getStringExtra("material"));
                org.telegram.ox.ui.skin.SkinEngine.setDocument(doc,doc.tokens,doc.isDark());chat().onSkinChanged();
            }return;
        }
        if("draft".equals(op)){input.setText(intent.getStringExtra("text"));return;}
        if("selection".equals(op)){input.setSelection(Integer.parseInt(intent.getStringExtra("start")),Integer.parseInt(intent.getStringExtra("end")));return;}
        if("clear_quote".equals(op)){chat().clearQuote();return;}
        if("legacy_draft".equals(op)){Bundle saved=new Bundle();chat().saveDraft(saved);saved.remove("ox.chat.send_identity");chat().restoreDraft(saved);return;}
        if("send".equals(op)){((View)field(chat(),OxChatView.class,"sendBtn")).performClick();return;}
        if("recreate".equals(op)){recreate();return;}
        if("finish".equals(op)){finish();return;}
        if("split".equals(op)){OxMode.setSplitMode(intent.getStringExtra("mode"));return;}
        if("cancel".equals(op)){session().cancel(intent.getStringExtra("id"));return;}
        if("retry".equals(op)){session().retry(intent.getStringExtra("id"));return;}
        if("tag".equals(op)){session().edit(rows->OxConversation.toggleStar(rows,intent.getStringExtra("id")));return;}
        if("delete".equals(op)){for(OxChatEntry row:OxAgentStore.loadChatChecked(id))if(intent.getStringExtra("id").equals(row.id)){session().delete(row);break;}return;}
        if("quote".equals(op)){for(OxChatEntry row:chat().adapter().items().stream().map(m->m.entry).collect(java.util.stream.Collectors.toList()))if(intent.getStringExtra("id").equals(row.id)){chat().setQuoting(row,()->{});break;}return;}
        if("allow".equals(op)||"deny".equals(op)){
            Dialog dialog=(Dialog)field(this,OxChatActivity.class,"questionDialog");
            if(dialog!=null){TextView action=button(dialog.getWindow().getDecorView(),"allow".equals(op)?"允许":"取消");if(action!=null)action.performClick();}return;
        }
        if("break_save".equals(op)){File file=new File(OxAgentStore.root(),id+"/chat.json"),backup=new File(file.getPath()+".qa-before");if(file.isFile()&&!file.renameTo(backup))throw new IOException("backup");if(!file.mkdir())throw new IOException("block");return;}
        if("restore_save".equals(op)){File file=new File(OxAgentStore.root(),id+"/chat.json"),backup=new File(file.getPath()+".qa-before");if(file.isDirectory()&&!file.delete())throw new IOException("unblock");if(backup.exists()&&!backup.renameTo(file))throw new IOException("restore");return;}
        OxChatSession.State current=(OxChatSession.State)field(session(),OxChatSession.class,"state");
        Bundle draft=new Bundle();chat().saveDraft(draft);
        JSONObject result=new JSONObject().put("nonce",nonce).put("agent",id).put("ready",current.ready).put("busy",current.busy).put("stream",current.streaming).put("error",current.error).put("version",current.version).put("draft",draft.getString("ox.chat.draft")).put("quote",draft.getString("ox.chat.quote")).put("selection_start",draft.getInt("ox.chat.selection.start")).put("selection_end",draft.getInt("ox.chat.selection.end"));
        Dialog dialog=(Dialog)field(this,OxChatActivity.class,"questionDialog");result.put("dialog",dialog!=null&&dialog.isShowing());
        JSONArray notifications=new JSONArray();android.app.NotificationManager nm=(android.app.NotificationManager)getSystemService(NOTIFICATION_SERVICE);
        for(android.service.notification.StatusBarNotification note:nm.getActiveNotifications())notifications.put(new JSONObject().put("id",note.getId()).put("flags",note.getNotification().flags).put("title",note.getNotification().extras.getCharSequence("android.title")).put("text",note.getNotification().extras.getCharSequence("android.text")));result.put("notifications",notifications);
        result.put("dropped_acks",droppedSendAcks).put("send_identity",draft.getString("ox.chat.send_identity"));
        if("viewport".equals(op))result.put("viewport",OxChatViewportProbe.snapshot(chat()));
        result.put("skin_dark",org.telegram.ox.ui.skin.SkinEngine.isDark()).put("material",OxMode.isModernMaterialEnabled()?OxMode.getMaterialStudy():"legacy");
        if("clipboard_hash".equals(op)){
            // Read only after an owned fixture has copied its content; expose a digest,
            // never the user's unrelated clipboard content through the debug receipt.
            ClipboardManager cm=(ClipboardManager)getSystemService(CLIPBOARD_SERVICE);
            ClipData clip=cm==null?null:cm.getPrimaryClip();
            CharSequence label=clip==null?null:clip.getDescription().getLabel();
            boolean own="tool record".contentEquals(label==null?"":label)||"tool content".contentEquals(label==null?"":label)||"tool output".contentEquals(label==null?"":label);
            CharSequence text=own&&clip.getItemCount()>0?clip.getItemAt(0).getText():null;
            if(text!=null){byte[] digest=java.security.MessageDigest.getInstance("SHA-256").digest(text.toString().getBytes(StandardCharsets.UTF_8));StringBuilder hash=new StringBuilder();for(byte b:digest)hash.append(String.format(java.util.Locale.ROOT,"%02x",b&255));result.put("clipboard_sha256",hash.toString()).put("clipboard_length",text.length());}
        }
        result.put("stale_completion_rejected",staleCompletionRejected);
        JSONArray workflows=new JSONArray();for(OxWorkflow w:OxWorkflowStore.list())if(w.id.startsWith("qa-workflow-"))workflows.put(w.toJson());result.put("workflows",workflows);
        JSONObject receipts=new JSONObject();for(java.util.Map.Entry<String,OxChatSession.Receipt> value:current.receipts.entrySet()){OxChatSession.Receipt r=value.getValue();receipts.put(value.getKey(),new JSONObject().put("delivery",r.delivery).put("raw",r.raw).put("error",r.error));}result.put("receipts",receipts);
        result.put("question",current.question==null?JSONObject.NULL:new JSONObject().put("id",current.question.id).put("name",current.question.name).put("args",current.question.args));
        JSONArray visible=new JSONArray();for(ChatMessage row:chat().adapter().items())visible.put(new JSONObject().put("id",row.id).put("role",row.entry.role).put("content",row.text()).put("delivery",row.entry.delivery).put("kind",row.entry.kind));result.put("visible",visible);
        try{result.put("disk",OxChatEntry.toJsonArray(OxAgentStore.loadChatChecked(id)));}catch(Exception unreadable){result.put("disk_error",unreadable.getClass().getSimpleName());}
        File directory=new File(getFilesDir(),"ox-session-qa");directory.mkdirs();try(FileOutputStream output=new FileOutputStream(new File(directory,"state.json"))){output.write(result.toString().getBytes(StandardCharsets.UTF_8));output.getFD().sync();}
    }catch(Exception error){throw new RuntimeException(error);}}
}
