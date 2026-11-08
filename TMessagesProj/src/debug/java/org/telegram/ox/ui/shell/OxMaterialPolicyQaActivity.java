package org.telegram.ox.ui.shell;

import android.app.Activity;
import android.content.SharedPreferences;
import android.graphics.Matrix;
import android.graphics.RectF;
import android.os.Bundle;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.TextView;
import org.json.JSONArray;
import org.json.JSONObject;
import org.telegram.ox.OxMode;
import org.telegram.ox.ui.home.OxHomeView;
import org.telegram.ox.ui.skin.SkinEngine;
import java.io.File;
import java.io.FileOutputStream;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;

/** Whitelisted visual preferences only; never snapshots the full configuration. */
public final class OxMaterialPolicyQaActivity extends Activity {
    private static final String[] BOOLEANS={"material_reduce_transparency","material_increase_contrast","exp_modern_material"};
    private static final String[] STRINGS={"material_study","wallpaper_id"};
    private final ArrayList<View> samples=new ArrayList<>();
    private final ArrayList<String> roles=new ArrayList<>();
    private final ArrayList<OxMaterial.Spec> specs=new ArrayList<>();
    private File folder;
    private int focusAttempts;
    @Override public void onCreate(Bundle state) {
        super.onCreate(state);
        // Measurements compare card pixels, not the system's Activity cross-fade.
        overridePendingTransition(0,0);getWindow().setWindowAnimations(0);
        folder=new File(getFilesDir(),"ox-material-policy-qa");
        try {
            if(!folder.isDirectory()&&!folder.mkdirs())throw new java.io.IOException("QA directory");
            if("restore".equals(getIntent().getStringExtra("kind"))){restore();return;}
            snapshot();
            SharedPreferences.Editor editor=prefs().edit();
            String mode=getIntent().getStringExtra("mode");
            editor.putBoolean("material_reduce_transparency","reduce".equals(mode)||"both".equals(mode));
            editor.putBoolean("material_increase_contrast","contrast".equals(mode)||"both".equals(mode));
            editor.putBoolean("exp_modern_material",true);
            editor.putString("material_study",getIntent().getStringExtra("study"));
            editor.putString("wallpaper_id",getIntent().getStringExtra("wallpaper"));
            editor.putInt("wallpaper_strength_home",100);
            if(!editor.commit())throw new java.io.IOException("Visual preference write failed");
            org.telegram.ox.ui.settings.OxSettingsActivity.loadSkinIfNeeded(this);
            SkinEngine.setDark(!getIntent().getBooleanExtra("light",false));
            OxWallpaper.invalidate();
            OxMaterialScene scene=new OxMaterialScene(this,"controls".equals(getIntent().getStringExtra("kind"))?"settings":"home");setContentView(scene);
            OxInsets.edgeToEdge(this);OxInsets.applyBoth(scene);
            OxMaterialScene.styleSystemBars(this,SkinEngine.isDark());
            if("cards".equals(getIntent().getStringExtra("kind")))cards(scene);
            else if("controls".equals(getIntent().getStringExtra("kind")))controls(scene);
            else if("actions".equals(getIntent().getStringExtra("kind")))actions(scene);
            else policy(scene);
            scene.postDelayed(this::report,450);
        }catch(Exception error){android.util.Log.e("OxMaterialPolicyQa","Own visual probe failed",error);}
    }
    private SharedPreferences prefs(){return getSharedPreferences("orioneko_config",MODE_PRIVATE);}
    private void snapshot() throws Exception {
        File file=new File(folder,"before.json");if(file.exists())return;
        JSONObject before=new JSONObject();SharedPreferences p=prefs();
        for(String key:BOOLEANS)before.put(key,new JSONObject().put("present",p.contains(key)).put("value",p.getBoolean(key,false)).put("type","boolean"));
        for(String key:STRINGS)before.put(key,new JSONObject().put("present",p.contains(key)).put("value",p.getString(key,"")).put("type","string"));
        before.put("wallpaper_strength_home",new JSONObject().put("present",p.contains("wallpaper_strength_home")).put("value",p.getInt("wallpaper_strength_home",100)).put("type","int"));
        write(file,before);
    }
    private void restore() throws Exception {
        File file=new File(folder,"before.json");JSONObject before=new JSONObject(new String(java.nio.file.Files.readAllBytes(file.toPath()),StandardCharsets.UTF_8));
        SharedPreferences.Editor editor=prefs().edit();
        for(java.util.Iterator<String> it=before.keys();it.hasNext();){String key=it.next();JSONObject value=before.getJSONObject(key);
            if(!value.getBoolean("present"))editor.remove(key);
            else switch(value.getString("type")){
                case "boolean":editor.putBoolean(key,value.getBoolean("value"));break;
                case "int":editor.putInt(key,value.getInt("value"));break;
                default:editor.putString(key,value.getString("value"));
            }
        }
        if(!editor.commit())throw new java.io.IOException("Restore failed");
        boolean exact=true;
        for(java.util.Iterator<String> it=before.keys();it.hasNext();){String key=it.next();JSONObject value=before.getJSONObject(key);
            exact&=prefs().contains(key)==value.getBoolean("present");
            if(value.getBoolean("present"))switch(value.getString("type")){
                case "boolean":exact&=prefs().getBoolean(key,false)==value.getBoolean("value");break;
                case "int":exact&=prefs().getInt(key,0)==value.getInt("value");break;
                default:exact&=prefs().getString(key,"").equals(value.getString("value"));
            }
        }
        write(new File(folder,"restored.json"),new JSONObject().put("nonce",getIntent().getStringExtra("nonce")).put("exact",exact));finish();
    }
    private void policy(OxMaterialScene scene){
        LinearLayout column=new LinearLayout(this);column.setOrientation(LinearLayout.VERTICAL);
        FrameLayout.LayoutParams lp=new FrameLayout.LayoutParams(-1,-2,Gravity.CENTER);lp.setMargins(dp(16),0,dp(16),0);scene.addView(column,lp);
        OxMaterial.Study study=OxMode.getMaterialStudy();
        add(column,"content",OxMaterial.resolve(OxMaterial.Layer.CONTENT,study,18));
        add(column,"control",OxMaterial.resolve(OxMaterial.Layer.CONTROL,study,18));
        add(column,"lifted",OxMaterial.resolve(OxMaterial.Layer.LIFTED,study,18));
        add(column,"settings",OxMaterial.settingsGroup(study));
        FrameLayout popup=add(column,"popup",OxMaterial.resolve(OxMaterial.Layer.PRESENTATION,study,18));
        popup.post(()->OxPopupSurface.apply(popup,getWindow().getDecorView(),18,SkinEngine.isDark()));
    }
    private FrameLayout add(LinearLayout column,String role,OxMaterial.Spec spec){
        FrameLayout frame=new FrameLayout(this);frame.setContentDescription("材质验收 "+role);
        LinearLayout.LayoutParams lp=new LinearLayout.LayoutParams(-1,dp(78));lp.bottomMargin=dp(12);column.addView(frame,lp);
        OxMaterial.apply(frame,spec,OxMaterial.surface(SkinEngine.isDark()),0);
        TextView label=new TextView(this);label.setText(role);label.setTextColor(OxMaterial.foreground(SkinEngine.isDark()));label.setTextSize(13);
        FrameLayout.LayoutParams text=new FrameLayout.LayoutParams(-2,-2,Gravity.TOP|Gravity.START);text.setMargins(dp(12),dp(8),0,0);frame.addView(label,text);
        samples.add(frame);roles.add(role);specs.add(spec);return frame;
    }
    private void controls(OxMaterialScene scene){
        android.content.res.Configuration config=new android.content.res.Configuration(getResources().getConfiguration());
        config.fontScale=getIntent().getFloatExtra("fontScale",1f);
        android.content.Context context=createConfigurationContext(config);
        LinearLayout column=new LinearLayout(context);column.setOrientation(LinearLayout.VERTICAL);
        FrameLayout.LayoutParams lp=new FrameLayout.LayoutParams(-1,-2,Gravity.CENTER);lp.setMargins(dp(20),0,dp(20),0);scene.addView(column,lp);
        View[] controls=org.telegram.ox.ui.settings.OxSettingsControlsQa.build(context);
        String[] names={"row-action","page-action","field","multiline-field"};
        for(int i=0;i<controls.length;i++){
            LinearLayout.LayoutParams row=new LinearLayout.LayoutParams(-1,-2);row.bottomMargin=dp(16);column.addView(controls[i],row);
            samples.add(controls[i]);roles.add(names[i]);specs.add(OxMaterial.resolve(OxMaterial.Layer.CONTROL,OxMode.getMaterialStudy(),22));
        }
    }
    private void actions(OxMaterialScene scene){
        LinearLayout column=new LinearLayout(this);column.setOrientation(LinearLayout.VERTICAL);
        FrameLayout.LayoutParams lp=new FrameLayout.LayoutParams(-1,-2,Gravity.CENTER);lp.setMargins(dp(16),0,dp(16),0);scene.addView(column,lp);
        for(OxAction.Role role:OxAction.Role.values()){
            TextView view=new TextView(this);view.setText(role.name());view.setClickable(true);view.setContentDescription(role.name());
            LinearLayout.LayoutParams row=new LinearLayout.LayoutParams(-1,dp(78));row.bottomMargin=dp(12);column.addView(view,row);
            OxAction.apply(view,role);samples.add(view);roles.add(role.name());
            specs.add(OxAction.spec(OxMaterial.resolve(OxMaterial.Layer.CONTROL,OxMode.getMaterialStudy(),39),role,39,
                    OxMode.isReducedTransparency()||OxMode.isIncreasedContrast()));
        }
    }
    private void cards(OxMaterialScene scene){
        android.view.ContextThemeWrapper context=new android.view.ContextThemeWrapper(this,getTheme());
        android.content.res.Configuration config=new android.content.res.Configuration(getResources().getConfiguration());config.fontScale=getIntent().getFloatExtra("font",config.fontScale);context.applyOverrideConfiguration(config);
        OxHomeView home=new OxHomeView(context);scene.addView(home,new FrameLayout.LayoutParams(-1,-1));home.setEditing(true);
        Bundle state=new Bundle();home.saveEditState(state);ArrayList<String> draft=new ArrayList<>();
        draft.add("memory@policy-qa|"+getIntent().getStringExtra("size")+"|false");
        for(String entry:state.getStringArrayList("ox.cards.before")){int last=entry.lastIndexOf('|');draft.add(entry.substring(0,last+1)+"true");}
        state.putStringArrayList("ox.cards.draft",draft);home.restoreEditState(state);home.setEditing(false);
        home.post(()->{
            View wrapper=home.findViewWithTag("wrap:memory@policy-qa");
            if(wrapper instanceof ViewGroup){View card=((ViewGroup)wrapper).getChildAt(0);samples.add(card);roles.add("card");specs.add(OxMaterial.resolve(OxMaterial.Layer.CONTENT,OxMode.getMaterialStudy(),18));}
        });
    }
    private void report(){
        if(isFinishing()||isDestroyed())return;
        if(!hasWindowFocus()&&focusAttempts++<30){getWindow().getDecorView().postDelayed(this::report,100);return;}
        try{
            JSONArray array=new JSONArray();
            for(int i=0;i<samples.size();i++){
                View view=samples.get(i);JSONArray text=new JSONArray();ink(view,text);JSONArray metrics=new JSONArray();textMetrics(view,metrics);
                OxMaterial.Spec spec=specs.get(i);JSONObject item=new JSONObject().put("role",roles.get(i)).put("bounds",bounds(view,0,0,view.getWidth(),view.getHeight()))
                        .put("ink",text).put("alpha",spec.alpha).put("blur",spec.blur).put("strength",spec.strength).put("border",spec.border)
                        .put("background",view.getBackground().getClass().getSimpleName()).put("text_metrics",metrics);
                if(view instanceof TextView){TextView textView=(TextView)view;android.text.Layout layout=textView.getLayout();
                    boolean clipped=false;if(layout!=null)for(int line=0;line<layout.getLineCount();line++)clipped|=layout.getEllipsisCount(line)>0||layout.getLineWidth(line)>view.getWidth()-view.getPaddingLeft()-view.getPaddingRight()+1;
                    item.put("text_clipped",clipped).put("lines",textView.getLineCount()).put("padding_top",view.getPaddingTop()).put("padding_bottom",view.getPaddingBottom());
                }
                array.put(item);
            }
            write(new File(folder,"state.json"),new JSONObject().put("nonce",getIntent().getStringExtra("nonce")).put("samples",array)
                    .put("clear_context",OxMaterialScene.find(samples.get(0)).clearContext()).put("dark",SkinEngine.isDark()));
        }catch(Exception error){android.util.Log.e("OxMaterialPolicyQa","Own receipt failed",error);}
    }
    private void ink(View view,JSONArray result) throws Exception {
        if(view instanceof TextView){TextView text=(TextView)view;android.text.Layout layout=text.getLayout();
            if(layout!=null)for(int line=0;line<layout.getLineCount();line++)result.put(bounds(view,text.getTotalPaddingLeft()+layout.getLineLeft(line)-text.getScrollX(),text.getTotalPaddingTop()+layout.getLineTop(line)-text.getScrollY(),text.getTotalPaddingLeft()+layout.getLineRight(line)-text.getScrollX(),text.getTotalPaddingTop()+layout.getLineBottom(line)-text.getScrollY()));
        }
        if(view instanceof ViewGroup){ViewGroup group=(ViewGroup)view;for(int i=0;i<group.getChildCount();i++)ink(group.getChildAt(i),result);}
    }
    private void textMetrics(View view,JSONArray result)throws Exception{
        if(view instanceof TextView){TextView text=(TextView)view;android.text.Layout layout=text.getLayout();
            if(layout!=null)result.put(new JSONObject().put("tag",String.valueOf(view.getTag())).put("bounds",bounds(view,0,0,view.getWidth(),view.getHeight()))
                    .put("layout_height",layout.getHeight()).put("available_height",view.getHeight()-text.getTotalPaddingTop()-text.getTotalPaddingBottom()).put("font",text.getResources().getConfiguration().fontScale));
        }
        if(view instanceof ViewGroup){ViewGroup group=(ViewGroup)view;for(int i=0;i<group.getChildCount();i++)textMetrics(group.getChildAt(i),result);}
    }
    private JSONArray bounds(View view,float l,float t,float r,float b)throws Exception{
        Matrix matrix=new Matrix();view.transformMatrixToGlobal(matrix);RectF rect=new RectF(l,t,r,b);matrix.mapRect(rect);
        return new JSONArray().put(rect.left).put(rect.top).put(rect.right).put(rect.bottom);
    }
    private void write(File file,JSONObject value)throws Exception{try(FileOutputStream output=new FileOutputStream(file)){output.write(value.toString().getBytes(StandardCharsets.UTF_8));output.getFD().sync();}}
    private int dp(float value){return Math.round(value*getResources().getDisplayMetrics().density);}
}
