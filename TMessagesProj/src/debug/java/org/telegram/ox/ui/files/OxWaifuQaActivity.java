package org.telegram.ox.ui.files;

import android.content.*;
import android.os.Bundle;
import org.json.*;
import org.telegram.ox.*;
import java.io.*;
import java.nio.charset.StandardCharsets;

/** Debug fixture commands operate the actual rule editor and real workspace files. */
public final class OxWaifuQaActivity extends OxWaifuActivity {
    private String fixture,fixtureId;
    private BroadcastReceiver receiver;
    @Override protected void onCreate(Bundle state){
        fixture=getIntent().getStringExtra("fixture");if(fixture==null)fixture="waifu-ui";
        if(!fixture.matches("waifu-[a-z0-9-]{1,30}"))throw new IllegalArgumentException("fixture");fixtureId="qa-r3-session-"+fixture;
        OxAgent agent=OxAgentStore.loadAgent(fixtureId);
        if(agent==null){agent=new OxAgent();agent.id=fixtureId;agent.name="规则回归 "+fixture;agent.baseUrl="http://127.0.0.1:8767/v1";agent.apiKey="qa-local-only";agent.model=fixture;agent.memoryMode="off";agent.contextLength=32000;agent.agentsMd="Local controlled rule fixture.";OxAgentStore.saveAgent(agent);}
        try{
            if(state==null&&getIntent().getBooleanExtra("init",false)){
                File file=OxWaifuStore.file(fixtureId);for(String suffix:new String[]{"",".new",".bak"}){File part=new File(file+suffix);if(part.exists()&&!part.delete())throw new IOException("fixture cleanup");}
                OxMode.setSplitMode("off");
            }
            String seed=getIntent().getStringExtra("seed");if(state==null&&seed!=null)write(seed);
        }catch(Exception error){throw new RuntimeException(error);}
        getIntent().putExtra("agent_id",fixtureId);super.onCreate(state);
        receiver=new BroadcastReceiver(){public void onReceive(Context context,Intent intent){command(intent);}};
        IntentFilter filter=new IntentFilter(getPackageName()+".WAIFU_QA");if(android.os.Build.VERSION.SDK_INT>=33)registerReceiver(receiver,filter,Context.RECEIVER_EXPORTED);else registerReceiver(receiver,filter);
    }
    private void write(String raw)throws Exception{File file=OxWaifuStore.file(fixtureId);file.getParentFile().mkdirs();try(FileOutputStream out=new FileOutputStream(file)){out.write(raw.getBytes(StandardCharsets.UTF_8));out.getFD().sync();}}
    private void command(Intent intent){try{
        if(!fixture.equals(intent.getStringExtra("fixture")))return;
        String op=intent.getStringExtra("op");
        if("draft".equals(op)){editor.setText(intent.getStringExtra("text"));return;}
        if("selection".equals(op)){editor.setSelection(Integer.parseInt(intent.getStringExtra("start")),Integer.parseInt(intent.getStringExtra("end")));return;}
        if("recreate".equals(op)){recreate();return;}if("finish".equals(op)){finish();return;}
        if("commit_without_ack".equals(op)){OxWaifuStore.save(fixtureId,editor.getText().toString(),revision);return;}
        if("write_external".equals(op)){write(intent.getStringExtra("text"));return;}
        if("block_save".equals(op)||"restore_save".equals(op)){File directory=OxWaifuStore.workspace(fixtureId);android.system.Os.chmod(directory.getPath(),"block_save".equals(op)?0500:0700);return;}
        if("open_files".equals(op)){startActivity(new Intent(this,OxFilesActivity.class).putExtra("agent_id",fixtureId));return;}
        if("open_agents".equals(op)){startActivity(new Intent(this,org.telegram.ox.ui.agents.OxAgentsActivity.class));return;}
        JSONObject result=new JSONObject().put("nonce",intent.getStringExtra("nonce")).put("fixture",fixture).put("agent",fixtureId).put("created",true).put("has_editor",editor!=null).put("focused",getWindow().getDecorView().hasWindowFocus()).put("finishing",isFinishing());
        if(editor!=null)result.put("draft",editor.getText()).put("selection_start",editor.getSelectionStart()).put("selection_end",editor.getSelectionEnd()).put("revision",revision).put("initial",initial).put("save_enabled",save.isEnabled()).put("editor_enabled",editor.isEnabled()).put("summary",summary.getText()).put("editor_height",editor.getHeight()).put("editor_max_height",editor.getMaxHeight()).put("editor_line_count",editor.getLineCount()).put("editor_scroll_y",editor.getScrollY()).put("save_width",save.getWidth()).put("save_text_width",save.getPaint().measureText(save.getText().toString())+save.getPaddingLeft()+save.getPaddingRight());
        try{OxWaifuStore.Snapshot file=OxWaifuStore.read(fixtureId);result.put("file_exists",file.exists).put("file_raw",file.raw).put("file_revision",file.revision);try{result.put("effective_mode",file.rules().effectiveMode(OxMode.getSplitMode()));}catch(Exception invalid){result.put("file_validation_error",invalid.getMessage());}}
        catch(Exception invalid){result.put("file_read_error",invalid.getMessage());}
        File directory=new File(getFilesDir(),"ox-waifu-qa");directory.mkdirs();try(FileOutputStream out=new FileOutputStream(new File(directory,"state.json"))){out.write(result.toString().getBytes(StandardCharsets.UTF_8));out.getFD().sync();}
    }catch(Exception error){throw new RuntimeException(error);}}
    @Override protected void onDestroy(){if(receiver!=null)unregisterReceiver(receiver);super.onDestroy();}
}
