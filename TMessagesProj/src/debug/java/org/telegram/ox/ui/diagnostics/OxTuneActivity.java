package org.telegram.ox.ui.diagnostics;

import android.os.Bundle;
import android.view.*;
import android.graphics.Rect;
import org.json.*;
import org.telegram.ox.OxMode;
import java.io.*;
import java.lang.reflect.Field;
import java.nio.charset.StandardCharsets;
import java.util.*;

/** Read-only diagnostic subclass; same simple name keeps the real editor scene mapping. */
public final class OxTuneActivity extends org.telegram.ox.ui.settings.OxTuneActivity {
    private boolean recorded;
    @Override protected void onCreate(Bundle saved){
        super.onCreate(saved);
        getWindow().getDecorView().getViewTreeObserver().addOnPreDrawListener(()->{
            if(recorded)return !getIntent().getBooleanExtra("freeze",false);recorded=true;
            try{
                String nonce=getIntent().getStringExtra("nonce");if(nonce==null||!nonce.matches("[a-z0-9-]{1,50}"))throw new IllegalArgumentException("nonce");
                Set<String> suppressed=new HashSet<>();String raw=getIntent().getStringExtra("suppress");if(raw!=null)for(String name:raw.split(",")){if(!Arrays.asList("HueBar","ValueBar","SliderTrack").contains(name))throw new IllegalArgumentException("suppression");suppressed.add(name);}
                JSONArray nodes=new JSONArray();collect(getWindow().getDecorView(),nodes,suppressed);
                JSONObject result=new JSONObject().put("nonce",nonce).put("modern_material",OxMode.isModernMaterialEnabled()).put("refraction",OxMode.isMaterialRefractionEnabled()).put("study",OxMode.getMaterialStudy().name()).put("suppressed",new JSONArray(suppressed)).put("nodes",nodes);
                File folder=new File(getFilesDir(),"ox-tune-diagnostic");folder.mkdirs();try(FileOutputStream out=new FileOutputStream(new File(folder,nonce+".json"))){out.write(result.toString().getBytes(StandardCharsets.UTF_8));out.getFD().sync();}
                if(getIntent().getBooleanExtra("freeze",false)){getWindow().getDecorView().post(this::finish);return false;}
            }catch(Exception error){android.util.Log.e("OxTuneDiagnostic","Probe failed",error);}
            return true;
        });
    }
    private void collect(View view,JSONArray nodes,Set<String> suppressed)throws Exception{
        Rect visible=new Rect();boolean onScreen=view.getGlobalVisibleRect(visible);String name=view.getClass().getSimpleName();
        JSONObject node=new JSONObject().put("class",view.getClass().getName()).put("tag",String.valueOf(view.getTag())).put("w",view.getWidth()).put("h",view.getHeight()).put("visible",view.getVisibility()).put("onscreen",onScreen).put("screen",visible.toShortString()).put("background",view.getBackground()==null?"none":view.getBackground().getClass().getSimpleName());
        for(String key:new String[]{"progress","base","radius","trackH","thumbR"})try{Field field=view.getClass().getDeclaredField(key);field.setAccessible(true);Object value=field.get(view);if(value instanceof Number)node.put(key,String.valueOf(value));}catch(NoSuchFieldException ignored){}
        if(suppressed.contains(name)){if(getIntent().getBooleanExtra("software",false)){view.setLayerType(View.LAYER_TYPE_SOFTWARE,null);node.put("software",true);}else{view.setAlpha(0);node.put("suppressed",true);}}nodes.put(node);
        if(view instanceof ViewGroup){ViewGroup group=(ViewGroup)view;for(int i=0;i<group.getChildCount();i++)collect(group.getChildAt(i),nodes,suppressed);}
    }
}
