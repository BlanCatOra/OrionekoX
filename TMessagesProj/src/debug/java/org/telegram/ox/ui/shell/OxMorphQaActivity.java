package org.telegram.ox.ui.shell;

import android.app.Activity;
import android.content.SharedPreferences;
import android.os.Bundle;
import android.view.Gravity;
import android.view.View;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.TextView;
import org.json.JSONArray;
import org.json.JSONObject;
import java.io.File;
import java.io.FileOutputStream;
import java.nio.charset.StandardCharsets;

/** Debug-only native window, geometry and callback probes. No agent/session data. */
public final class OxMorphQaActivity extends Activity {
    private android.content.Context ui;
    private OxMaterialScene scene;private TextView anchor,action;private OxMorphMenu menu;
    private org.telegram.ox.ui.chat.OxAttachPanel attachments;
    private int actions,frames;private boolean intermediate;private final JSONArray checks=new JSONArray();private File folder;private String scenario;
    private SharedPreferences prefs(){return getSharedPreferences("orioneko_config",MODE_PRIVATE);}
    @Override public void onCreate(Bundle state){
        super.onCreate(state);getWindow().setWindowAnimations(0);overridePendingTransition(0,0);
        android.view.ContextThemeWrapper themed=new android.view.ContextThemeWrapper(this,getTheme());
        android.content.res.Configuration config=new android.content.res.Configuration(getResources().getConfiguration());config.fontScale=getIntent().getFloatExtra("font",config.fontScale);themed.applyOverrideConfiguration(config);ui=themed;
        folder=new File(getFilesDir(),"ox-morph-qa");folder.mkdirs();scenario=getIntent().getStringExtra("case");
        try{
            if("restore".equals(scenario)){restore();return;}
            File before=new File(folder,"before.json");
            if(!before.exists())write(before,new JSONObject().put("present",prefs().contains("material_reduce_motion")).put("value",prefs().getBoolean("material_reduce_motion",false)));
            prefs().edit().putBoolean("material_reduce_motion","reduced".equals(scenario)).commit();
            org.telegram.ox.ui.settings.OxSettingsActivity.loadSkinIfNeeded(this);
            scene=new OxMaterialScene(ui,"chat");setContentView(scene);OxInsets.edgeToEdge(this);OxInsets.applyBoth(scene);
            LinearLayout readings=new LinearLayout(ui);readings.setOrientation(1);readings.setPadding(dp(24),dp(24),dp(24),0);
            for(int i=0;i<12;i++){TextView row=new TextView(ui);row.setText("原生背景 · 真实窗口采样 · "+(i+1));row.setTextColor(i%2==0?0xFFB5DDE8:0xFFE4C6A3);row.setTextSize(20);row.setPadding(0,dp(18),0,dp(18));readings.addView(row);}scene.addView(readings);
            anchor=new TextView(ui);anchor.setText("＋");anchor.setTextSize(22);anchor.setContentDescription("测试附件胶囊");
            FrameLayout.LayoutParams lp=new FrameLayout.LayoutParams(dp(48),dp(48),Gravity.BOTTOM|Gravity.LEFT);lp.setMargins(dp(24),0,0,dp(24));scene.addView(anchor,lp);OxAction.apply(anchor,OxAction.Role.PRIMARY);
            if("ime".equals(scenario)){
                android.widget.EditText field=new android.widget.EditText(ui);field.setSingleLine(true);field.setHint("临时输入，不保存");field.setTag("qa-input");FrameLayout.LayoutParams inputLp=new FrameLayout.LayoutParams(dp(220),dp(48),Gravity.BOTTOM|Gravity.RIGHT);inputLp.setMargins(0,0,dp(24),dp(24));scene.addView(field,inputLp);field.requestFocus();field.postDelayed(()->((android.view.inputmethod.InputMethodManager)getSystemService(INPUT_METHOD_SERVICE)).showSoftInput(field,android.view.inputmethod.InputMethodManager.SHOW_IMPLICIT),500);
            }
            anchor.setOnClickListener(v->open());anchor.postDelayed(this::run,"ime".equals(scenario)?1600:600);
        }catch(Exception e){throw new RuntimeException(e);}
    }
    private void open(){
        LinearLayout content=new LinearLayout(ui);content.setOrientation(1);content.setPadding(dp(20),dp(20),dp(20),dp(20));
        TextView title=new TextView(ui);title.setText("从胶囊展开");title.setTextSize(19);title.setTypeface(null,android.graphics.Typeface.BOLD);title.setTextColor(OxMaterial.foreground(org.telegram.ox.ui.skin.SkinEngine.isDark()));content.addView(title);
        for(int i=0;i<3;i++){TextView row=new TextView(ui);row.setText("原生文字和图标保持清晰 "+(i+1));row.setTextSize(15);row.setTextColor(OxMaterial.foreground(org.telegram.ox.ui.skin.SkinEngine.isDark()));row.setPadding(0,dp(14),0,dp(14));content.addView(row);}
        action=new TextView(ui);action.setText("选择项目");action.setTextSize(15);action.setContentDescription("测试选择项目");content.addView(action,new LinearLayout.LayoutParams(-1,-2));OxAction.apply(action,OxAction.Role.PRIMARY);
        menu=new OxMorphMenu(anchor,content,340);OxMorphMenu owner=menu;action.setOnClickListener(v->owner.dismissThen(()->actions++));menu.show();
        owner.panelView().getViewTreeObserver().addOnPreDrawListener(()->{frames++;float reveal=owner.reveal();if(reveal>0&&reveal<1&&owner.panelView().getWidth()>anchor.getWidth())intermediate=true;return true;});
    }
    private void run(){
        if("attachment".equals(scenario)){
            attachments=new org.telegram.ox.ui.chat.OxAttachPanel(ui);attachments.show(anchor,new org.telegram.ox.ui.chat.OxAttachPanel.OnPick(){public void onPick(org.telegram.ox.ui.chat.OxAttachPanel.Kind kind){actions++;}public void onPickNoFile(String kind){actions++;}});
            later(650,()->{check("real attachment window showing",attachments.isShowing());save();});return;
        }
        if("ime".equals(scenario)){android.view.WindowInsets before=scene.getRootWindowInsets();check("IME visible before menu",before!=null&&before.isVisible(android.view.WindowInsets.Type.ime()));}
        open();
        if("reverse".equals(scenario)){reverseWhenMoving(android.os.SystemClock.uptimeMillis()+2000);return;}
        if("reduced".equals(scenario)){later(100,()->{check("reduced snaps open",menu.reveal()==1);geometry();menu.dismissThen(()->actions++);check("reduced closes and commits once",!menu.isShowing()&&actions==1);save();});return;}
        if("detach".equals(scenario)){later(100,()->{scene.removeView(anchor);later(100,()->{check("anchor detach closes window",!menu.isShowing());check("detach has no action",actions==0);save();});});return;}
        if("replace".equals(scenario)){replaceWhenMoving(android.os.SystemClock.uptimeMillis()+2000);return;}
        if("reduced_during".equals(scenario)){later(100,()->{prefs().edit().putBoolean("material_reduce_motion",true).commit();scene.invalidate();later(100,()->{check("runtime reduction settles",menu.reveal()==1);geometry();save();});});return;}
        later(650,()->{
            check("intermediate true bounds",intermediate);check("foreground never scaled",action.getScaleX()==1&&action.getScaleY()==1);
            check("opens completely",menu.isShowing()&&menu.reveal()==1);geometry();
            if("select".equals(scenario)){action.performClick();action.performClick();check("action waits for window close",actions==0);later(400,()->{check("one action only after close",actions==1&&!menu.isShowing());save();});}
            else if("follow".equals(scenario)){float before=menu.panelView().getX();anchor.setTranslationX(dp(220));later(150,()->{check("follows anchor",menu.panelView().getX()>before+dp(20));geometry();save();});}
            else if("close".equals(scenario)){menu.dismiss();later(400,()->{check("dismiss returns to page",!menu.isShowing());check("dismiss no action",actions==0);save();});}
            else if("ime".equals(scenario)){android.view.WindowInsets insets=scene.getRootWindowInsets();check("IME remains visible",insets!=null&&insets.isVisible(android.view.WindowInsets.Type.ime()));check("input focus retained",scene.findViewWithTag("qa-input").hasFocus());save();}
            else save();
        });
    }
    private void geometry(){
        View p=menu.panelView();android.graphics.RectF target=menu.targetBounds();check("final native bounds",Math.abs(p.getWidth()-target.width())<=1&&Math.abs(p.getHeight()-target.height())<=1);
        android.graphics.Rect frame=new android.graphics.Rect();scene.getWindowVisibleDisplayFrame(frame);int[] at=new int[2];p.getLocationOnScreen(at);
        check("inside visible viewport",at[0]>=frame.left&&at[1]>=frame.top&&at[0]+p.getWidth()<=frame.right+1&&at[1]+p.getHeight()<=frame.bottom+1);
        check("sharp foreground dimensions",action.getLayout()!=null&&action.getLayout().getHeight()<=action.getHeight()-action.getTotalPaddingTop()-action.getTotalPaddingBottom()+1);
        check("live glass background",p.getBackground() instanceof OxPopupSurface);
    }
    private void reverseWhenMoving(long deadline){
        float before=menu.reveal();
        if(before==0&&android.os.SystemClock.uptimeMillis()<deadline){later(10,()->reverseWhenMoving(deadline));return;}
        check("reverse interrupts real opening",before>0&&before<1);
        menu.dismiss();check("reverse retains current bounds",Math.abs(menu.reveal()-before)<.001f);
        later(450,()->{check("reverse finishes closed",!menu.isShowing()&&actions==0);save();});
    }
    private void replaceWhenMoving(long deadline){
        if(menu.reveal()<.1f&&android.os.SystemClock.uptimeMillis()<deadline){later(10,()->replaceWhenMoving(deadline));return;}
        check("replacement interrupts a live transition",menu.reveal()>=.1f);
        OxMorphMenu first=menu;first.dismissThen(()->actions++);open();later(650,()->{check("replacement cancels pending action",actions==0);check("only replacement showing",!first.isShowing()&&menu.isShowing());geometry();save();});
    }
    private void later(long delay,Runnable run){scene.postDelayed(run,delay);}
    private void check(String name,boolean pass){try{checks.put(new JSONObject().put("name",name).put("pass",pass));}catch(Exception e){throw new RuntimeException(e);}}
    private void save(){try{write(new File(folder,"state.json"),new JSONObject().put("nonce",getIntent().getStringExtra("nonce")).put("case",scenario).put("checks",checks).put("actions",actions).put("frames",frames).put("showing",menu!=null&&menu.isShowing()));}catch(Exception e){throw new RuntimeException(e);}}
    private void restore()throws Exception{JSONObject before=new JSONObject(new String(java.nio.file.Files.readAllBytes(new File(folder,"before.json").toPath()),StandardCharsets.UTF_8));SharedPreferences.Editor edit=prefs().edit();if(before.getBoolean("present"))edit.putBoolean("material_reduce_motion",before.getBoolean("value"));else edit.remove("material_reduce_motion");boolean ok=edit.commit()&&prefs().contains("material_reduce_motion")==before.getBoolean("present");if(before.getBoolean("present"))ok&=prefs().getBoolean("material_reduce_motion",false)==before.getBoolean("value");write(new File(folder,"restored.json"),new JSONObject().put("exact",ok));finish();}
    private void write(File file,JSONObject value)throws Exception{try(FileOutputStream out=new FileOutputStream(file)){out.write(value.toString().getBytes(StandardCharsets.UTF_8));out.getFD().sync();}}
    private int dp(float value){return Math.round(value*getResources().getDisplayMetrics().density);}
}
