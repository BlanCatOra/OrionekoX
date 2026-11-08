package org.telegram.ox.ui.shell;

import android.app.Activity;
import android.app.Dialog;
import android.content.Intent;
import android.graphics.Canvas;
import android.graphics.Matrix;
import android.graphics.Paint;
import android.os.Bundle;
import android.view.Gravity;
import android.view.View;
import android.widget.FrameLayout;
import org.json.JSONArray;
import org.json.JSONObject;
import java.io.File;
import java.io.FileOutputStream;
import java.nio.charset.StandardCharsets;

/** Own-window pixels only. No preferences, credentials or business records are changed. */
public final class OxBackdropQaActivity extends Activity {
    private FrameLayout panel, parent;
    private Dialog dialog;
    private View source;
    private int stage;
    private boolean crossWindow;
    @Override public void onCreate(Bundle state) {
        super.onCreate(state);
        org.telegram.ox.ui.settings.OxSettingsActivity.loadSkinIfNeeded(this);
        OxMaterialScene scene=new OxMaterialScene(this,"home");
        View pattern=new View(this) {
            final Paint paint=new Paint();
            @Override protected void onDraw(Canvas canvas) {
                int[] colors={0xFF237C93,0xFFBD7045,0xFF293D65,0xFF9F9449};
                float cell=dp(62);
                for(int y=0;y*cell<getHeight();y++)for(int x=0;x*cell<getWidth();x++) {
                    paint.setColor(colors[(x+y)%colors.length]);
                    canvas.drawRect(x*cell,y*cell,(x+1)*cell,(y+1)*cell,paint);
                }
            }
        };
        scene.addView(pattern,new FrameLayout.LayoutParams(-1,-1));
        setContentView(scene);OxInsets.edgeToEdge(this);OxInsets.applyBoth(scene);
        OxMaterialScene.styleSystemBars(this,true);source=getWindow().getDecorView();
        crossWindow=getIntent().getBooleanExtra("cross",false);
        FrameLayout host=scene;
        if(crossWindow) {
            dialog=new Dialog(this);host=new FrameLayout(this);dialog.setContentView(host);
            dialog.getWindow().setBackgroundDrawableResource(android.R.color.transparent);
            dialog.getWindow().clearFlags(android.view.WindowManager.LayoutParams.FLAG_DIM_BEHIND);
            dialog.show();dialog.getWindow().setLayout(-1,-1);
        }
        parent=new FrameLayout(this);parent.setClipChildren(false);host.addView(parent,new FrameLayout.LayoutParams(-1,-1));
        panel=new FrameLayout(this);panel.setContentDescription("背景采样面板");
        parent.addView(panel,new FrameLayout.LayoutParams(dp(300),dp(240),Gravity.CENTER));
        panel.post(()->{OxPopupSurface.apply(panel,source,24,true);applyStage();});
    }
    @Override protected void onNewIntent(Intent intent) {super.onNewIntent(intent);setIntent(intent);applyStage();}
    private void applyStage() {
        if(panel==null||panel.getWidth()==0)return;
        stage=getIntent().getIntExtra("stage",0);
        panel.setScaleX(stage==1||stage==5?.72f:stage==4?.88f:1);
        panel.setScaleY(stage==1||stage==5?.72f:stage==4?.88f:1);
        panel.setTranslationX(stage==0?0:dp(14));panel.setTranslationY(stage==0?0:dp(24));
        panel.setRotation(stage==4?7:0);
        parent.setScaleX(stage==3?.84f:1);parent.setScaleY(stage==3?.84f:1);
        parent.setScrollY(stage==3?dp(18):0);
        if(stage!=5)panel.invalidate();
        final String nonce=getIntent().getStringExtra("nonce");
        panel.postDelayed(()->writeState(nonce),450);
    }
    private void writeState(String nonce) {
        try {
            Matrix matrix=new Matrix();panel.transformMatrixToGlobal(matrix);
            float inset=dp(70);float[] points={inset,inset,panel.getWidth()-inset,inset,
                    panel.getWidth()-inset,panel.getHeight()-inset,inset,panel.getHeight()-inset};
            matrix.mapPoints(points);JSONArray polygon=new JSONArray();for(float p:points)polygon.put(p);
            JSONObject state=new JSONObject().put("nonce",nonce).put("stage",stage).put("cross",crossWindow)
                    .put("sample_polygon",polygon).put("study",org.telegram.ox.OxMode.getMaterialStudy().name());
            File folder=new File(getFilesDir(),"ox-backdrop-qa");if(!folder.isDirectory()&&!folder.mkdirs())throw new java.io.IOException("QA directory");
            try(FileOutputStream stream=new FileOutputStream(new File(folder,"state.json"))) {
                stream.write(state.toString().getBytes(StandardCharsets.UTF_8));stream.getFD().sync();
            }
        }catch(Exception e){android.util.Log.e("OxBackdropQa","Own rendering probe failed",e);}
    }
    private int dp(float value){return Math.round(value*getResources().getDisplayMetrics().density);}
    @Override public void onDestroy(){if(dialog!=null)dialog.dismiss();super.onDestroy();}
}
