package org.telegram.ox.ui.agents;

import android.app.Dialog;
import android.content.*;
import android.os.Bundle;
import android.view.*;
import android.widget.*;
import org.telegram.ox.*;
import org.telegram.ox.OxChatSession;
import org.telegram.ox.ui.chat.*;
import org.json.*;
import java.io.*;
import java.lang.reflect.Field;
import java.nio.charset.StandardCharsets;

/** Debug-only group fixtures; every command operates the production page/session/store. */
public final class OxGroupConversationQaActivity extends OxGroupPage {
    private String fixture;
    private long group;
    private BroadcastReceiver receiver;
    private Boolean aliasSame;
    private Dialog notice;
    private boolean sentWhileNoticeVisible;
    private boolean dropNextSendAck;
    private int droppedSendAcks;
    private String agentId(String suffix){return "qa-group-"+fixture+"-"+suffix;}
    @Override protected void onCreate(Bundle saved){
        fixture=getIntent().getStringExtra("fixture");if(fixture==null)fixture="smoke";
        if(!fixture.matches("[a-z0-9-]{1,32}"))throw new IllegalArgumentException("fixture");
        group=-1000000L-Integer.toUnsignedLong(fixture.hashCode());
        try{
            if(saved==null&&getIntent().getBooleanExtra("init",false)){
                OxGroupStore.clearChat(group);OxGroupStore.setGroupName(group,"群聊回归 "+fixture);OxGroupStore.markLocallyCreated(group);
                for(String suffix:new String[]{"A","B"}){
                    OxAgent a=new OxAgent();a.id=agentId(suffix);a.name="成员"+suffix;a.baseUrl="http://127.0.0.1:8768/v1";a.apiKey="qa-local-only";a.model=fixture+"-"+suffix;a.agentsMd="Local controlled group fixture.";a.memoryMode="off";a.contextLength=32000;a.memoryThreshold=9999;a.toolsPolicy.put("read_file","ask");OxAgentStore.saveAgent(a);OxGroupStore.addAgent(group,a.id);
                    File file=OxAgentStore.resolveWorkspace(a.id,"fixture.txt");try(FileOutputStream output=new FileOutputStream(file)){output.write(("GROUP_REAL_FILE_"+suffix).getBytes(StandardCharsets.UTF_8));}
                }
                OxMode.setSplitMode("off");
                if(getIntent().getBooleanExtra("legacy",false)){
                    JSONArray history=new JSONArray();for(int i=0;i<48;i++)history.put(new JSONObject().put("role",i%2==0?"user":"assistant").put("content","LEGACY_"+i).put("ts",i+1).put("sender",i%2==0?"我":"成员A"));
                    getSharedPreferences("ox_groups",MODE_PRIVATE).edit().putString("log_"+OxGroupStore.canonicalId(group),history.toString()).commit();
                }
            }
        }catch(Exception error){throw new RuntimeException(error);}
        getIntent().putExtra(EXTRA_CHAT_ID,group);super.onCreate(saved);
        try{OxChatView chat=(OxChatView)field("groupChat");OxChatView.OnSend send=(OxChatView.OnSend)chatField(chat,"onSend");chat.setOnSend(text->{sentWhileNoticeVisible=notice!=null&&notice.isShowing();boolean accepted=send.onSend(text);if(accepted&&dropNextSendAck){dropNextSendAck=false;droppedSendAcks++;return false;}return accepted;});}catch(Exception error){throw new RuntimeException(error);}
        receiver=new BroadcastReceiver(){@Override public void onReceive(Context context,Intent intent){if(fixture.equals(intent.getStringExtra("fixture")))command(intent);}};
        IntentFilter filter=new IntentFilter(getPackageName()+".GROUP_SESSION_QA");if(android.os.Build.VERSION.SDK_INT>=33)registerReceiver(receiver,filter,Context.RECEIVER_EXPORTED);else registerReceiver(receiver,filter);
    }
    @Override protected void onDestroy(){if(receiver!=null)unregisterReceiver(receiver);super.onDestroy();}
    private Object chatField(OxChatView chat,String name)throws Exception{Field f=OxChatView.class.getDeclaredField(name);f.setAccessible(true);return f.get(chat);}
    private Object field(String name)throws Exception{Field f=OxGroupPage.class.getDeclaredField(name);f.setAccessible(true);return f.get(this);}
    private TextView button(View view,String text){if(view instanceof TextView&&text.contentEquals(((TextView)view).getText()))return (TextView)view;if(view instanceof ViewGroup)for(int i=0;i<((ViewGroup)view).getChildCount();i++){TextView found=button(((ViewGroup)view).getChildAt(i),text);if(found!=null)return found;}return null;}
    private void command(Intent intent){try{
        String op=intent.getStringExtra("op");OxChatSession session=(OxChatSession)field("conversation");OxChatView chat=(OxChatView)field("groupChat");EditText input=(EditText)chatField(chat,"input");
        if("toast".equals(op)){notice=org.telegram.ox.ui.component.OxDialog.toastWindow(this,"提示显示期间可以继续操作",14);return;}
        if("drop_ack".equals(op)){dropNextSendAck=true;return;}
        if("normal_ack".equals(op)){dropNextSendAck=false;return;}
        if("draft".equals(op)){input.setText(intent.getStringExtra("text"));return;}
        if("selection".equals(op)){input.setSelection(Integer.parseInt(intent.getStringExtra("start")),Integer.parseInt(intent.getStringExtra("end")));return;}
        if("clear_quote".equals(op)){chat.clearQuote();return;}
        if("quote".equals(op)){for(OxChatEntry row:session.state().entries)if(intent.getStringExtra("id").equals(row.id)){chat.setQuoting(row,null);break;}return;}
        if("send".equals(op)){((View)chatField(chat,"sendBtn")).performClick();return;}
        if("finish".equals(op)){finish();return;}if("recreate".equals(op)){recreate();return;}
        if("retry".equals(op)){session.retry(intent.getStringExtra("id"));return;}if("cancel".equals(op)){session.cancel(intent.getStringExtra("id"));return;}
        if("allow".equals(op)||"deny".equals(op)){Dialog dialog=(Dialog)field("permissionDialog");if(dialog!=null)button(dialog.getWindow().getDecorView(),"allow".equals(op)?"允许":"取消").performClick();return;}
        if("break_save".equals(op)||"restore_save".equals(op)){
            File file=new File(getFilesDir(),"oxgroups/"+OxGroupStore.canonicalId(group)+"/chat.json"),backup=new File(file.getPath()+".qa-before");file.getParentFile().mkdirs();
            if("break_save".equals(op)){if(file.isFile()&&!file.renameTo(backup))throw new IOException("backup");if(!file.mkdir())throw new IOException("block");}
            else{if(file.isDirectory()&&!file.delete())throw new IOException("unblock");if(backup.exists()&&!backup.renameTo(file))throw new IOException("restore");}return;
        }
        if("rename".equals(op)){OxAgent a=OxAgentStore.loadAgent(agentId("A"));a.name="改名后A";OxAgentStore.saveAgent(a);return;}
        OxChatSession.State state=session.state();JSONObject result=new JSONObject().put("nonce",intent.getStringExtra("nonce")).put("fixture",fixture).put("group",group).put("ready",state.ready).put("busy",state.busy).put("draft",input==null?"":input.getText()).put("stream",state.streaming).put("error",state.error);
        if("viewport".equals(op))result.put("viewport",OxChatViewportProbe.snapshot(chat));
        Bundle draft=new Bundle();chat.saveDraft(draft);result.put("dropped_acks",droppedSendAcks).put("send_identity",draft.getString("ox.chat.send_identity")).put("quote",draft.getString("ox.chat.quote")).put("selection_start",draft.getInt("ox.chat.selection.start")).put("selection_end",draft.getInt("ox.chat.selection.end"));
        result.put("toast_showing",notice!=null&&notice.isShowing()).put("sent_while_toast_visible",sentWhileNoticeVisible).put("toast_flags",notice==null?0:notice.getWindow().getAttributes().flags);
        Dialog dialog=(Dialog)field("permissionDialog");result.put("dialog",dialog!=null&&dialog.isShowing()).put("question",state.question==null?JSONObject.NULL:new JSONObject().put("id",state.question.id).put("agent",state.question.agentName).put("tool",state.question.name));
        Object attachment=field("groupAttachment");
        if(attachment!=null){
            java.lang.reflect.Field owner=attachment.getClass().getDeclaredField("agentId"),pending=attachment.getClass().getDeclaredField("messageId"),preview=attachment.getClass().getDeclaredField("preview"),ready=attachment.getClass().getDeclaredField("ready");
            owner.setAccessible(true);pending.setAccessible(true);preview.setAccessible(true);ready.setAccessible(true);
            Object prepared=ready.get(attachment);Dialog attachmentDialog=(Dialog)preview.get(attachment);
            result.put("attachment_owner",owner.get(attachment)).put("attachment_id",pending.get(attachment)).put("attachment_preview",attachmentDialog!=null&&attachmentDialog.isShowing());
            if(prepared!=null){java.lang.reflect.Field digest=prepared.getClass().getDeclaredField("sha256");digest.setAccessible(true);result.put("attachment_sha256",digest.get(prepared));}
        }
        result.put("persisted_uri_grants",getContentResolver().getPersistedUriPermissions().size());
        JSONArray rendered=new JSONArray();for(ChatMessage message:chat.adapter().items())rendered.put(new JSONObject().put("id",message.id).put("role",message.entry.role).put("content",message.text()).put("sender",message.sender()));result.put("rendered",rendered);
        result.put("visible",OxChatEntry.toJsonArray(state.entries));try{result.put("disk",OxChatEntry.toJsonArray(OxGroupStore.loadChatChecked(group)));}catch(Exception error){result.put("disk_error",error.getClass().getSimpleName());}
        result.put("private_A",OxChatEntry.toJsonArray(OxAgentStore.loadChatChecked(agentId("A")))).put("private_B",OxChatEntry.toJsonArray(OxAgentStore.loadChatChecked(agentId("B"))));
        result.put("legacy_backup",getSharedPreferences("ox_groups",MODE_PRIVATE).getString("log_"+OxGroupStore.canonicalId(group),""));
        if(aliasSame==null){OxChatSession alias=OxChatSession.openGroup(-group);aliasSame=alias==session;alias.releaseOwner();}result.put("same_owner_for_alias",aliasSame);
        File directory=new File(getFilesDir(),"ox-group-session-qa");directory.mkdirs();try(FileOutputStream output=new FileOutputStream(new File(directory,"state.json"))){output.write(result.toString().getBytes(StandardCharsets.UTF_8));output.getFD().sync();}
    }catch(Exception error){throw new RuntimeException(error);}}
}
