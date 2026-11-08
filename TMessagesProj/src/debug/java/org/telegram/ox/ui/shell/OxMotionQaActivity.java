package org.telegram.ox.ui.shell;

import android.app.Activity;
import android.content.SharedPreferences;
import android.os.Bundle;
import android.os.SystemClock;
import android.view.Gravity;
import android.view.MotionEvent;
import android.view.View;
import android.view.ViewGroup;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.TextView;
import org.json.JSONArray;
import org.json.JSONObject;
import org.telegram.ox.ui.motion.OxMotion;
import java.io.File;
import java.io.FileOutputStream;
import java.nio.charset.StandardCharsets;

/** Isolated native animation/lifecycle probes. No terminal, agent or user records. */
public final class OxMotionQaActivity extends Activity {
    private LinearLayout column,fold; private TextView button;private FrameLayout host;
    private OxFluidHint hint;private org.telegram.ox.ui.terminal.OxTerminalView terminal;
    private int keys,actions,newTabs;
    private int clicks,longClicks;private long down;private final JSONArray checks=new JSONArray();
    private File folder;private String scenario;private long settle;
    private SharedPreferences prefs(){return getSharedPreferences("orioneko_config",MODE_PRIVATE);}
    @Override public void onCreate(Bundle state){
        super.onCreate(state);overridePendingTransition(0,0);getWindow().setWindowAnimations(0);
        folder=new File(getFilesDir(),"ox-motion-qa");
        try{
            if(!folder.isDirectory()&&!folder.mkdirs())throw new java.io.IOException("QA directory");
            if("restore".equals(getIntent().getStringExtra("case"))){restore();return;}
            File before=new File(folder,"before.json");
            if(!before.exists())write(before,new JSONObject().put("present",prefs().contains("material_reduce_motion")).put("value",prefs().getBoolean("material_reduce_motion",false)));
            prefs().edit().putBoolean("material_reduce_motion",false).commit();
            org.telegram.ox.ui.settings.OxSettingsActivity.loadSkinIfNeeded(this);
            scenario=getIntent().getStringExtra("case");
            host=new OxMaterialScene(this,scenario.startsWith("hint_")?"terminal":"settings");setContentView(host);OxInsets.edgeToEdge(this);OxInsets.applyBoth(host);
            column=new LinearLayout(this);column.setOrientation(LinearLayout.VERTICAL);
            FrameLayout.LayoutParams lp=new FrameLayout.LayoutParams(-1,-2,Gravity.CENTER);lp.setMargins(dp(24),0,dp(24),0);host.addView(column,lp);
            button=new TextView(this);button.setText("保存");button.setClickable(true);button.setFocusable(true);button.setTextSize(16);
            column.addView(button,new LinearLayout.LayoutParams(-1,dp(48)));
            button.setOnClickListener(v->clicks++);button.setOnLongClickListener(v->{longClicks++;return true;});OxMotion.press(button);OxAction.apply(button,OxAction.Role.PRIMARY);
            fold=new LinearLayout(this);fold.setOrientation(LinearLayout.VERTICAL);fold.setVisibility(View.GONE);
            for(int i=0;i<3;i++){TextView text=new TextView(this);text.setText("真实内容行 "+(i+1));text.setGravity(Gravity.CENTER);text.setTextColor(OxMaterial.foreground(org.telegram.ox.ui.skin.SkinEngine.isDark()));fold.addView(text,new LinearLayout.LayoutParams(-1,dp(48)));}
            OxMaterial.apply(fold,OxMaterial.settingsGroup(org.telegram.ox.OxMode.getMaterialStudy()),OxMaterial.surface(org.telegram.ox.ui.skin.SkinEngine.isDark()),0);
            column.addView(fold,new LinearLayout.LayoutParams(-1,-2));
            settle=Math.max(OxMotion.duration("slow"),OxMotion.duration("fast"))+180;
            if(scenario.startsWith("hint_")){
                android.content.res.Configuration config=new android.content.res.Configuration(getResources().getConfiguration());
                if("hint_large".equals(scenario))config.fontScale=1.6f;
                terminal=new org.telegram.ox.ui.terminal.OxTerminalView(createConfigurationContext(config));
                terminal.setOnKey(key->keys++);terminal.setOnAction(action->actions++);terminal.setOnNewTab(()->newTabs++);
                host.addView(terminal,new FrameLayout.LayoutParams(-1,-1));hint=findHint(terminal);column.setVisibility(View.INVISIBLE);
            }
            column.postDelayed(this::runCase,450);
        }catch(Exception e){android.util.Log.e("OxMotionQa","Own probe failed",e);}
    }
    private void later(long ms,Runnable action){column.postDelayed(action,ms);}
    private void check(String name,boolean pass){try{checks.put(new JSONObject().put("name",name).put("pass",pass));}catch(Exception ignored){}}
    private boolean unitScale(){return Math.abs(button.getScaleX()-1)<.001&&Math.abs(button.getScaleY()-1)<.001;}
    private void touch(int action,float x,float y){if(action==MotionEvent.ACTION_DOWN)down=SystemClock.uptimeMillis();MotionEvent e=MotionEvent.obtain(down,SystemClock.uptimeMillis(),action,x,y,0);button.dispatchTouchEvent(e);e.recycle();}
    private void finishCase(){later(80,()->{try{write(new File(folder,"state.json"),new JSONObject().put("nonce",getIntent().getStringExtra("nonce")).put("case",scenario).put("checks",checks).put("fold_visible",fold.getVisibility()==View.VISIBLE).put("fold_height",fold.getHeight()).put("height_policy",fold.getLayoutParams().height).put("scale",button.getScaleX()).put("clicks",clicks).put("long_clicks",longClicks));}catch(Exception e){throw new RuntimeException(e);}});}
    private OxFluidHint findHint(View view){if(view instanceof OxFluidHint)return (OxFluidHint)view;if(view instanceof ViewGroup)for(int i=0;i<((ViewGroup)view).getChildCount();i++){OxFluidHint found=findHint(((ViewGroup)view).getChildAt(i));if(found!=null)return found;}return null;}
    private void hintChecks(String label){
        check("hint visible",hint.getVisibility()==View.VISIBLE);
        TextView labelView=(TextView)hint.getChildAt(0);check("current hint text",labelView.getText().toString().equals(label));
        check("inside horizontal viewport",hint.getX()>=terminal.getPaddingLeft()&&hint.getX()+hint.getWidth()<=terminal.getWidth()-terminal.getPaddingRight()+1);
        check("inside vertical viewport",hint.getY()>=terminal.getPaddingTop()&&hint.getY()+hint.getHeight()<=terminal.getHeight()-terminal.getPaddingBottom()+1);
        check("long hint does not execute keys",keys==0&&actions==0&&newTabs==0);
        if("hint_switch".equals(scenario)){
            View key=terminal.findViewWithTag("key:⌘C");View keypad=(View)key.getParent().getParent();int[] location=new int[2],origin=new int[2];keypad.getLocationInWindow(location);terminal.getLocationInWindow(origin);
            check("hint avoids entire keypad",hint.getY()+hint.getHeight()<=location[1]-origin[1]);
        }
        check("foreground text fits",labelView.getLayout()!=null&&labelView.getLayout().getHeight()<=hint.getHeight()-labelView.getTotalPaddingTop()-labelView.getTotalPaddingBottom()+1);
    }
    private View component(View view,String tag){
        if(tag.equals(view.getTag(org.telegram.ox.R.id.ox_component)))return view;
        if(view instanceof ViewGroup)for(int i=0;i<((ViewGroup)view).getChildCount();i++){View found=component(((ViewGroup)view).getChildAt(i),tag);if(found!=null)return found;}return null;
    }
    private void runSettings(){
        org.telegram.ox.ui.settings.OxSettingsView settings=new org.telegram.ox.ui.settings.OxSettingsView(this);
        host.addView(settings,new FrameLayout.LayoutParams(-1,-1));
        View head=component(settings,"group:关于");fold=(LinearLayout)component(settings,"body:关于");
        if("settings_reduced".equals(scenario)){
            prefs().edit().putBoolean("material_reduce_motion",true).commit();head.performClick();
            check("real settings reduced open immediate",fold.getVisibility()==View.VISIBLE&&fold.getLayoutParams().height==-2);
            check("real settings expanded label",head.getContentDescription().toString().contains("已展开"));
            head.performClick();check("real settings reduced close immediate",fold.getVisibility()==View.GONE);
            check("real settings collapsed label",head.getContentDescription().toString().contains("已收起"));finishCase();return;
        }
        later(100,()->{head.performClick();later(50,head::performClick);later(100,head::performClick);
            later(settle+160,()->{check("real settings latest open retained",fold.getVisibility()==View.VISIBLE&&fold.getHeight()>0);check("real settings requested label agrees",head.getContentDescription().toString().contains("已展开"));check("real settings height policy retained",fold.getLayoutParams().height==-2);finishCase();});});
    }
    private void runCase(){
        if(scenario.startsWith("settings_")){runSettings();return;}
        if(scenario.startsWith("hint_")){runHint();return;}
        switch(scenario){
            case "reverse_open":
                OxMotion.unfold(fold,true);later(45,()->OxMotion.unfold(fold,false));later(90,()->OxMotion.unfold(fold,true));
                later(settle+120,()->{check("last open request remains visible",fold.getVisibility()==View.VISIBLE);check("full content height",fold.getHeight()==dp(144));check("wrap policy restored",fold.getLayoutParams().height==-2);finishCase();});break;
            case "reverse_closed":
                OxMotion.unfold(fold,true);later(45,()->OxMotion.unfold(fold,false));later(90,()->OxMotion.unfold(fold,true));later(135,()->OxMotion.unfold(fold,false));
                later(settle+180,()->{check("last close request remains hidden",fold.getVisibility()==View.GONE);check("wrap policy restored",fold.getLayoutParams().height==-2);finishCase();});break;
            case "fixed_height":
                fold.getLayoutParams().height=dp(88);OxMotion.unfold(fold,true);later(settle,()->{check("fixed open height",fold.getHeight()==dp(88));check("fixed layout policy",fold.getLayoutParams().height==dp(88));OxMotion.unfold(fold,false);later(settle,()->{check("fixed close policy",fold.getLayoutParams().height==dp(88));finishCase();});});break;
            case "detach_fold":
                OxMotion.unfold(fold,true);later(45,()->{column.removeView(fold);column.addView(fold);});
                later(settle,()->{check("detached target settled",fold.getVisibility()==View.VISIBLE&&fold.getLayoutParams().height==-2);finishCase();});break;
            case "reduced_fold":
                prefs().edit().putBoolean("material_reduce_motion",true).commit();OxMotion.unfold(fold,true);
                check("reduced open immediate",fold.getVisibility()==View.VISIBLE&&fold.getLayoutParams().height==-2&&fold.getAlpha()==1);
                OxMotion.unfold(fold,false);check("reduced close immediate",fold.getVisibility()==View.GONE&&fold.getLayoutParams().height==-2);finishCase();break;
            case "toggle_target":
                OxMotion.unfold(fold,true);later(45,()->{OxMotion.unfold(fold,false);
                    try{check("closing reports requested state",!(Boolean)OxMotion.class.getMethod("isUnfolded",View.class).invoke(null,fold));}catch(Exception e){check("requested state API available",false);}
                    OxMotion.unfold(fold,true);later(settle,()->{check("reopen after target toggle",fold.getVisibility()==View.VISIBLE&&fold.getHeight()==dp(144));finishCase();});});break;
            case "press_click":
                touch(MotionEvent.ACTION_DOWN,dp(20),dp(20));later(100,()->{check("pressed scale",button.getScaleX()<.995&&button.getScaleX()>.85);touch(MotionEvent.ACTION_UP,dp(20),dp(20));later(settle,()->{check("click retained",clicks==1);check("release settled",unitScale());finishCase();});});break;
            case "press_cancel":
                touch(MotionEvent.ACTION_DOWN,dp(20),dp(20));later(70,()->{touch(MotionEvent.ACTION_CANCEL,dp(20),dp(20));later(settle,()->{check("cancel does not click",clicks==0);check("cancel restores scale",unitScale());finishCase();});});break;
            case "press_leave":
                touch(MotionEvent.ACTION_DOWN,dp(20),dp(20));later(70,()->{touch(MotionEvent.ACTION_MOVE,-dp(80),-dp(80));later(settle,()->{check("leaving touch restores scale",unitScale());touch(MotionEvent.ACTION_UP,-dp(80),-dp(80));check("outside release no click",clicks==0);finishCase();});});break;
            case "press_disable_held":
                touch(MotionEvent.ACTION_DOWN,dp(20),dp(20));later(100,()->{button.setEnabled(false);later(100,()->{check("disabling held view restores scale",unitScale());touch(MotionEvent.ACTION_UP,dp(20),dp(20));check("disabled held view no click",clicks==0);finishCase();});});break;
            case "press_disabled":
                button.setEnabled(false);touch(MotionEvent.ACTION_DOWN,dp(20),dp(20));later(100,()->{touch(MotionEvent.ACTION_UP,dp(20),dp(20));check("disabled no scale",unitScale());check("disabled no click",clicks==0);finishCase();});break;
            case "press_reduced":
                prefs().edit().putBoolean("material_reduce_motion",true).commit();touch(MotionEvent.ACTION_DOWN,dp(20),dp(20));
                later(100,()->{check("runtime reduced no scale",unitScale());touch(MotionEvent.ACTION_UP,dp(20),dp(20));later(80,()->{check("reduced click retained",clicks==1);check("reduced release settled",unitScale());finishCase();});});break;
            case "press_detach":
                touch(MotionEvent.ACTION_DOWN,dp(20),dp(20));later(90,()->{column.removeView(button);column.addView(button,0);later(80,()->{check("detach restores pressed view",unitScale());finishCase();});});break;
            case "press_long":
                touch(MotionEvent.ACTION_DOWN,dp(20),dp(20));later(android.view.ViewConfiguration.getLongPressTimeout()+150,()->{touch(MotionEvent.ACTION_UP,dp(20),dp(20));later(settle,()->{check("long click retained",longClicks==1);check("long press no click",clicks==0);check("long release settled",unitScale());finishCase();});});break;
            default:check("known case",false);finishCase();
        }
    }
    private void runHint(){
        View plus=terminal.findViewWithTag("plus"),gear=terminal.findViewWithTag("gear"),interrupt=terminal.findViewWithTag("key:⌘C");
        switch(scenario){
            case "hint_long":plus.performLongClick();later(settle,()->{hintChecks("新建终端会话");finishCase();});break;
            case "hint_switch":plus.performLongClick();later(70,()->interrupt.performLongClick());later(settle+120,()->{hintChecks("Ctrl+C · 中断当前命令");finishCase();});break;
            case "hint_reopen":plus.performLongClick();later(60,()->hint.dismiss(true));later(100,gear::performLongClick);later(settle+160,()->{hintChecks("终端设置");finishCase();});break;
            case "hint_reduced":prefs().edit().putBoolean("material_reduce_motion",true).commit();plus.performLongClick();check("reduced hint immediate",hint.getVisibility()==View.VISIBLE&&hint.getAlpha()==1);hint.dismiss(true);check("reduced hide immediate",hint.getVisibility()==View.GONE);finishCase();break;
            case "hint_detach":plus.performLongClick();later(60,()->{((ViewGroup)plus.getParent()).removeView(plus);check("anchor detach hides hint",hint.getVisibility()==View.GONE);finishCase();});break;
            case "hint_click":interrupt.performClick();check("ordinary click retains key",keys==1&&actions==0&&newTabs==0);finishCase();break;
            case "hint_focus":gear.setFocusableInTouchMode(true);gear.requestFocus();later(settle,()->{hintChecks("终端设置");check("focus retained by anchor",gear.hasFocus()&&!hint.hasFocus());finishCase();});break;
            case "hint_large":hint.show(plus,"已配置的密码可在确认后填入当前终端",0);later(settle,()->{hintChecks("已配置的密码可在确认后填入当前终端");finishCase();});break;
            case "hint_timeout":hint.show(plus,"新建终端会话",180);later(settle+350,()->{check("timeout hides hint",hint.getVisibility()==View.GONE);finishCase();});break;
            case "hint_follow":plus.performLongClick();later(settle,()->{float before=hint.getY();plus.setTranslationY(dp(45));later(settle,()->{hintChecks("新建终端会话");check("hint follows moved anchor",Math.abs(hint.getY()-before)>dp(20));finishCase();});});break;
            case "hint_idle":hint.show(plus,"新建终端会话",0);later(settle,()->{hintChecks("新建终端会话");finishCase();});break;
            default:check("known hint case",false);finishCase();
        }
    }
    private void restore()throws Exception{
        JSONObject before=new JSONObject(new String(java.nio.file.Files.readAllBytes(new File(folder,"before.json").toPath()),StandardCharsets.UTF_8));SharedPreferences.Editor e=prefs().edit();if(before.getBoolean("present"))e.putBoolean("material_reduce_motion",before.getBoolean("value"));else e.remove("material_reduce_motion");boolean ok=e.commit();ok&=prefs().contains("material_reduce_motion")==before.getBoolean("present");if(before.getBoolean("present"))ok&=prefs().getBoolean("material_reduce_motion",false)==before.getBoolean("value");write(new File(folder,"restored.json"),new JSONObject().put("nonce",getIntent().getStringExtra("nonce")).put("exact",ok));finish();
    }
    private void write(File file,JSONObject value)throws Exception{try(FileOutputStream stream=new FileOutputStream(file)){stream.write(value.toString().getBytes(StandardCharsets.UTF_8));stream.getFD().sync();}}
    private int dp(float v){return Math.round(v*getResources().getDisplayMetrics().density);}
}
