package org.telegram.ox.ui.files;

import org.telegram.ox.ui.component.OxInput;
import android.os.Bundle;
import android.view.*;
import android.widget.*;
import android.text.*;
import org.telegram.ox.*;
import org.telegram.ox.ui.component.OxDialog;
import org.telegram.ox.ui.shell.*;
import org.telegram.ox.ui.skin.SkinEngine;
import java.util.*;
import java.util.concurrent.*;

/** A real, scoped rule-file editor. Drafts and the original revision survive recreation. */
public class OxWaifuActivity extends OxMaterialActivity {
    private static final ExecutorService IO=Executors.newSingleThreadExecutor(r->{Thread t=new Thread(r,"OxWaifuFile");t.setDaemon(true);return t;});
    protected String agentId,revision,initial;
    protected EditText editor;
    protected TextView save,summary;
    private TextView preview,reset,reload;
    private boolean exists,busy;
    private android.window.OnBackInvokedCallback systemBack;
    private LinearLayout page;
    @Override protected void onCreate(Bundle state){
        super.onCreate(state);
        agentId=state==null?getIntent().getStringExtra("agent_id"):state.getString("waifu.agent",getIntent().getStringExtra("agent_id"));
        OxAgent agent=agentId==null?null:OxAgentStore.loadAgent(agentId);
        if(agent==null){TextView error=new TextView(this);error.setText("找不到这个Agent，请从资料页重新打开设定文件。");error.setPadding(dp(24),dp(64),dp(24),dp(24));setContentView(error);return;}
        OxWaifuStore.Snapshot snapshot;
        try{snapshot=OxWaifuStore.read(agentId);}catch(Exception error){showReadError(error.getMessage());return;}
        revision=state==null?snapshot.revision:state.getString("waifu.revision",snapshot.revision);
        initial=state==null?snapshot.editorText():state.getString("waifu.initial",snapshot.editorText());
        exists=snapshot.exists;
        String restoredDraft=state==null?snapshot.editorText():state.getString("waifu.draft",snapshot.editorText());
        if(state!=null&&snapshot.exists&&snapshot.raw.equals(restoredDraft)){revision=snapshot.revision;initial=snapshot.raw;}
        page=new LinearLayout(this);page.setOrientation(LinearLayout.VERTICAL);
        LinearLayout header=new LinearLayout(this);header.setGravity(Gravity.CENTER_VERTICAL);header.setPadding(dp(16),dp(6),dp(16),dp(6));
        FrameLayout left=new FrameLayout(this);View back=OxAction.icon(this,"back","返回",OxAction.Role.SECONDARY);back.setOnClickListener(v->requestClose());left.addView(back,new FrameLayout.LayoutParams(dp(44),dp(44),Gravity.START|Gravity.CENTER_VERTICAL));header.addView(left,new LinearLayout.LayoutParams(dp(80),dp(48)));
        TextView title=new TextView(this);title.setText("waifu.md");title.setTextSize(16);title.setGravity(Gravity.CENTER);title.setSingleLine(true);title.setEllipsize(TextUtils.TruncateAt.END);title.setTextColor(OxMaterial.foreground(SkinEngine.isDark()));header.addView(title,new LinearLayout.LayoutParams(0,-2,1));
        FrameLayout right=new FrameLayout(this);right.setMinimumHeight(dp(48));save=action("保存",OxAction.Role.PRIMARY);save.setContentDescription("保存切句规则");save.setOnClickListener(v->save());int side=Math.max(dp(80),(int)Math.ceil(save.getPaint().measureText("保存"))+dp(36));left.setLayoutParams(new LinearLayout.LayoutParams(side,dp(48)));right.addView(save,new FrameLayout.LayoutParams(-2,-2,Gravity.END|Gravity.CENTER_VERTICAL));header.addView(right,new LinearLayout.LayoutParams(side,-2));page.addView(header,new LinearLayout.LayoutParams(-1,-2));
        ScrollView scroll=new ScrollView(this);scroll.setFillViewport(true);scroll.setClipToPadding(false);
        LinearLayout body=new LinearLayout(this);body.setOrientation(LinearLayout.VERTICAL);body.setPadding(dp(24),dp(20),dp(24),dp(28));
        TextView owner=label(agent.name==null?agent.id:agent.name,16);body.addView(owner);
        summary=label(exists?"本Agent的切句规则 · 保存后从下一任务生效":"尚未创建文件 · 当前沿用全局设置",13);LinearLayout.LayoutParams summaryLp=new LinearLayout.LayoutParams(-1,-2);summaryLp.topMargin=dp(12);summaryLp.bottomMargin=dp(20);body.addView(summary,summaryLp);
        editor=OxInput.raw(this);editor.setContentDescription("waifu.md内容");editor.setTag("waifu-editor");editor.setTypeface(android.graphics.Typeface.MONOSPACE);editor.setTextSize(14);editor.setGravity(Gravity.TOP|Gravity.START);editor.setInputType(InputType.TYPE_CLASS_TEXT|InputType.TYPE_TEXT_FLAG_MULTI_LINE|InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS);editor.setMinHeight(dp(240));editor.setMaxHeight(dp(480));editor.setVerticalScrollBarEnabled(true);editor.setHorizontallyScrolling(false);editor.setOnTouchListener((view,event)->{int action=event.getActionMasked();if(action==android.view.MotionEvent.ACTION_DOWN||action==android.view.MotionEvent.ACTION_MOVE)view.getParent().requestDisallowInterceptTouchEvent(true);else if(action==android.view.MotionEvent.ACTION_UP||action==android.view.MotionEvent.ACTION_CANCEL)view.getParent().requestDisallowInterceptTouchEvent(false);return false;});editor.setText(restoredDraft);
        OxPresentation.dress(editor,SkinEngine.isDark());editor.setTextColor(OxMaterial.foreground(SkinEngine.isDark()));editor.setPadding(dp(16),dp(16),dp(16),dp(16));body.addView(editor,new LinearLayout.LayoutParams(-1,-2));
        if(state!=null){int length=editor.length(),start=Math.max(0,Math.min(length,state.getInt("waifu.start",0))),end=Math.max(0,Math.min(length,state.getInt("waifu.end",start)));editor.setSelection(Math.min(start,end),Math.max(start,end));}
        preview=action("预览切句",OxAction.Role.SECONDARY);preview.setOnClickListener(v->preview());addAction(body,preview);
        reset=action("恢复全局规则",OxAction.Role.SECONDARY);reset.setOnClickListener(v->reset());addAction(body,reset);
        reload=action("重新载入文件",OxAction.Role.SECONDARY);reload.setOnClickListener(v->{if(dirty())OxDialog.confirm(this,"重新载入文件","当前未保存的编辑会被替换。","载入",this::reload);else reload();});addAction(body,reload);
        scroll.addView(body,new ScrollView.LayoutParams(-1,-2));page.addView(scroll,new LinearLayout.LayoutParams(-1,0,1));setContentView(page);OxInsets.edgeToEdge(this);OxInsets.applyWithIme(page);
        try{snapshot.rules();}catch(IllegalArgumentException invalid){summary.setText(invalid.getMessage());summary.setTextColor(OxAction.ink(OxAction.Role.DANGER,SkinEngine.isDark()));}
        editor.addTextChangedListener(new TextWatcher(){public void beforeTextChanged(CharSequence s,int st,int c,int a){}public void onTextChanged(CharSequence s,int st,int before,int count){updateActions();}public void afterTextChanged(Editable text){}});updateActions();
        if(android.os.Build.VERSION.SDK_INT>=33){systemBack=this::requestClose;getOnBackInvokedDispatcher().registerOnBackInvokedCallback(android.window.OnBackInvokedDispatcher.PRIORITY_DEFAULT,systemBack);}
    }
    private void showReadError(String message){
        LinearLayout body=new LinearLayout(this);body.setOrientation(LinearLayout.VERTICAL);body.setPadding(dp(24),dp(24),dp(24),dp(24));
        body.addView(label("无法读取 waifu.md\n\n"+message,16));
        TextView recover=action("保留错误文件并恢复全局",OxAction.Role.PRIMARY);addAction(body,recover);
        TextView back=action("返回",OxAction.Role.SECONDARY);addAction(body,back);back.setOnClickListener(v->finish());
        recover.setOnClickListener(v->OxDialog.confirm(this,"保留错误文件并恢复全局","当前无法读取的规则会移到工作区保留副本，原始字节不截断或删除。","恢复",()->{
            recover.setEnabled(false);IO.execute(()->{Exception failure=null;String name=null;try{name=OxWaifuStore.quarantineInvalid(agentId);}catch(Exception error){failure=error;}final Exception result=failure;final String kept=name;
                OxRuntime.runOnUi(()->{if(isFinishing()||isDestroyed())return;recover.setEnabled(true);if(result!=null){OxDialog.toast(this,result.getMessage());return;}if(kept!=null)OxDialog.toast(this,"错误文件已保留为 "+kept);recreate();});});
        }));setContentView(body);OxInsets.edgeToEdge(this);OxInsets.applyWithIme(body);
    }
    private TextView label(String text,int size){TextView view=new TextView(this);view.setText(text);view.setTextSize(size);view.setTextColor(OxMaterial.muted(SkinEngine.isDark()));view.setLineSpacing(0,1.4f);return view;}
    private TextView action(String text,OxAction.Role role){TextView view=new TextView(this);view.setText(text);view.setTextSize(14);view.setGravity(Gravity.CENTER);view.setMinHeight(dp(44));view.setClickable(true);view.setFocusable(true);OxAction.apply(view,role);org.telegram.ox.ui.motion.OxMotion.press(view);return view;}
    private void addAction(LinearLayout parent,View action){LinearLayout.LayoutParams lp=new LinearLayout.LayoutParams(-1,-2);lp.topMargin=dp(16);parent.addView(action,lp);}
    private boolean dirty(){return editor!=null&&!editor.getText().toString().equals(initial);}
    private void updateActions(){if(editor==null)return;save.setEnabled(!busy&&(!exists||dirty()));preview.setEnabled(!busy);reset.setEnabled(!busy&&exists);reload.setEnabled(!busy);editor.setEnabled(!busy);}
    private void error(String message){summary.setText(message);summary.setTextColor(OxAction.ink(OxAction.Role.DANGER,SkinEngine.isDark()));OxPresentation.fieldError(editor,message);}
    private void preview(){
        try{
            OxWaifuConfig rules=OxWaifuConfig.parse(editor.getText().toString());String global=OxMode.getSplitMode();String example="第一句是开场。第二句带一个问号？第三句收尾！";List<OxSplitter.Segment> parts=rules.split(example,global,new Random(0));
            StringBuilder text=new StringBuilder("只预览，不保存或发送。\n当前模式：").append(rules.effectiveMode(global)).append("\n\n");
            if(parts.isEmpty())text.append("整段显示\n").append(example);else for(int i=0;i<parts.size();i++){OxSplitter.Segment part=parts.get(i);text.append(i+1).append(" · 间隔 ").append(part.delayMs).append(" ms\n").append(part.text).append("\n\n");}
            TextView document=label(text.toString(),14);OxDialog.fullScreen(this,"切句预览",document,"返回编辑",()->{});
        }catch(Exception failure){error(failure.getMessage());}
    }
    private void save(){
        if(busy)return;final String raw=editor.getText().toString(),expected=revision;
        try{OxWaifuConfig.parse(raw);}catch(Exception failure){error(failure.getMessage());return;}
        busy=true;updateActions();IO.execute(()->{
            Exception failure=null;try{OxWaifuStore.save(agentId,raw,expected);}catch(Exception error){failure=error;}
            final Exception result=failure;OxRuntime.runOnUi(()->{if(isFinishing()||isDestroyed())return;busy=false;updateActions();if(result!=null){error(result.getMessage());return;}setResult(RESULT_OK);finish();});
        });
    }
    private void reset(){
        if(busy)return;OxDialog.confirm(this,"恢复全局规则","移除此Agent的 waifu.md，未保存的编辑也会放弃；其他文件保留。","恢复",()->{
            busy=true;updateActions();final String expected=revision;IO.execute(()->{Exception failure=null;try{OxWaifuStore.remove(agentId,expected);}catch(Exception error){failure=error;}final Exception result=failure;OxRuntime.runOnUi(()->{if(isFinishing()||isDestroyed())return;busy=false;updateActions();if(result!=null){error(result.getMessage());return;}setResult(RESULT_OK);finish();});});
        });
    }
    private void reload(){try{OxWaifuStore.Snapshot current=OxWaifuStore.read(agentId);revision=current.revision;exists=current.exists;initial=current.editorText();editor.setText(initial);summary.setText(exists?"已载入当前文件":"尚未创建文件 · 当前沿用全局设置");summary.setTextColor(OxMaterial.muted(SkinEngine.isDark()));updateActions();}catch(Exception failure){error(failure.getMessage());}}
    private void requestClose(){if(busy){OxDialog.toast(this,"正在保存，请稍候");return;}if(dirty())OxDialog.confirm(this,"放弃修改","当前编辑尚未保存。","放弃",this::finish);else finish();}
    @Override public void onBackPressed(){requestClose();}
    @Override protected void onSaveInstanceState(Bundle state){
        if(agentId!=null)state.putString("waifu.agent",agentId);
        if(editor!=null){state.putString("waifu.revision",revision);state.putString("waifu.initial",initial);state.putBoolean("waifu.exists",exists);state.putString("waifu.draft",editor.getText().toString());state.putInt("waifu.start",editor.getSelectionStart());state.putInt("waifu.end",editor.getSelectionEnd());}super.onSaveInstanceState(state);
    }
    @Override protected void onDestroy(){if(android.os.Build.VERSION.SDK_INT>=33&&systemBack!=null)getOnBackInvokedDispatcher().unregisterOnBackInvokedCallback(systemBack);super.onDestroy();}
    private int dp(float value){return Math.round(value*getResources().getDisplayMetrics().density);}
}
