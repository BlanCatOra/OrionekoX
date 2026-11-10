package org.telegram.ox.ui.settings;

import androidx.annotation.Nullable;
import android.content.Intent;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.graphics.drawable.GradientDrawable;
import android.os.Bundle;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.widget.FrameLayout;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;
import org.telegram.ox.ui.shell.*;
import org.telegram.ox.ui.skin.SkinEngine;
import org.telegram.ox.ui.icon.OxIconDrawable;
import org.telegram.ox.ui.icon.OxIcons;
import java.io.InputStream;

/** Global wallpaper library. Import owns a normalized copy, never the user's original. */
public final class OxWallpaperActivity extends OxMaterialActivity {
    private static final int PICK = 513;
    private static final java.util.concurrent.ExecutorService IO = java.util.concurrent.Executors.newSingleThreadExecutor();
    private OxMaterialScene scene;
    private LinearLayout column;
    private TextView importButton;
    private boolean importing;
    /** LB08 墨水扩散层；null 表示还没建或效果关着。 */
    @Nullable
    private org.telegram.ox.ui.shell.OxInkSpreadView inkLayer;

    @Override protected void onCreate(Bundle state) {
        super.onCreate(state);
        scene = new OxMaterialScene(this, "settings");
        // LB08：墨水扩散层。
        //
        // 挂在场景最上层、不接触摸——它只是切换时的视觉反馈。开关关着时
        // 不创建，省一层全屏 View。
        if (org.telegram.ox.ui.shell.OxEffect.shouldDraw("ink_spread", true)) {
            inkLayer = new org.telegram.ox.ui.shell.OxInkSpreadView(this);
            inkLayer.setClickable(false);
            inkLayer.setFocusable(false);
            inkLayer.setImportantForAccessibility(
                    android.view.View.IMPORTANT_FOR_ACCESSIBILITY_NO);
            inkLayer.setRunning(true);
            scene.addView(inkLayer, new android.widget.FrameLayout.LayoutParams(
                    android.view.ViewGroup.LayoutParams.MATCH_PARENT,
                    android.view.ViewGroup.LayoutParams.MATCH_PARENT));
        }
        LinearLayout root = new LinearLayout(this); root.setOrientation(LinearLayout.VERTICAL);
        LinearLayout header = new LinearLayout(this); header.setGravity(Gravity.CENTER_VERTICAL);
        header.setPadding(dp(12), 0, dp(12), 0);
        ImageView back = new ImageView(this);
        back.setImageDrawable(new OxIconDrawable(OxIcons.get("back")));
        back.setColorFilter(OxMaterial.foreground(SkinEngine.isDark()));
        back.setPadding(dp(12), dp(12), dp(12), dp(12)); back.setContentDescription("返回");
        back.setOnClickListener(v -> finish()); glass(back, 22);
        header.addView(back, new LinearLayout.LayoutParams(dp(44), dp(44)));
        TextView title = text("背景图片", 18); title.setGravity(Gravity.CENTER);
        header.addView(title, new LinearLayout.LayoutParams(0, dp(52), 1));
        header.addView(new View(this), new LinearLayout.LayoutParams(dp(44), dp(44)));
        root.addView(header, new LinearLayout.LayoutParams(-1, dp(56)));
        ScrollView scroll = new ScrollView(this); scroll.setClipToPadding(false); scroll.setVerticalScrollBarEnabled(false);
        column = new LinearLayout(this); column.setOrientation(LinearLayout.VERTICAL);
        column.setPadding(dp(20), dp(16), dp(20), dp(28)); scroll.addView(column);
        root.addView(scroll, new LinearLayout.LayoutParams(-1, 0, 1));
        scene.addView(root, new FrameLayout.LayoutParams(-1,-1)); setContentView(scene);
        OxInsets.edgeToEdge(this); OxInsets.applyBoth(scene); render();
    }

    private void render() {
        column.removeAllViews();
        TextView subtitle = text("让每个页面，都有你的底色。", 22);
        subtitle.setTypeface(org.telegram.ox.ui.font.OxFonts.medium(this));
        column.addView(subtitle);
        TextView detail = text("首页、聊天与所有子页共用图片；可在「页面背景」分别调节强度。", 13);
        detail.setTextColor(OxMaterial.muted(SkinEngine.isDark())); detail.setLineSpacing(dp(4),1);
        detail.setPadding(0,dp(10),0,dp(20)); column.addView(detail);
        importButton = text(importing ? "正在保存图片…" : "从相册或文件选择",15);
        importButton.setGravity(Gravity.CENTER); importButton.setContentDescription("自定义背景图片");
        glass(importButton,24); importButton.setEnabled(!importing);
        importButton.setOnClickListener(v -> pick());
        column.addView(importButton, new LinearLayout.LayoutParams(-1,dp(48)));
        TextView section = text("预设与已保存图片", 13); section.setTextColor(OxMaterial.muted(SkinEngine.isDark()));
        section.setPadding(0,dp(26),0,dp(12)); column.addView(section);
        String[] ids={"rain","snow_light","snow_crystal","snow_night","snow_drift","custom"};
        String[] names={"雨天","霜蓝","冰晶","雪夜","流雪","自选图片"};
        LinearLayout row=null;
        for (int i=0;i<ids.length;i++) {
            if ("custom".equals(ids[i]) && !new java.io.File(getFilesDir(),"ox-wallpaper.jpg").exists()) continue;
            if (i%2==0) {
                row=new LinearLayout(this);
                LinearLayout.LayoutParams rp=new LinearLayout.LayoutParams(-1,-2); rp.bottomMargin=dp(14);
                column.addView(row,rp);
            }
            FrameLayout tile=new FrameLayout(this);
            String id=ids[i]; boolean selected=id.equals(OxWallpaper.selectedId());
            tile.setContentDescription(names[i]+(selected?"，已选中":"，选择背景"));
            GradientDrawable outline=new GradientDrawable(); outline.setColor(0xFF25272B);
            outline.setCornerRadius(dp(org.telegram.ox.ui.shell.OxDimens.R_CARD)); outline.setStroke(dp(selected?2:0),0xFFF5F5F7);
            tile.setBackground(outline);tile.setClipToOutline(true);
            ImageView image=new ImageView(this); image.setScaleType(ImageView.ScaleType.CENTER_CROP);
            image.setImageBitmap(thumbnail(id));
            FrameLayout.LayoutParams ip=new FrameLayout.LayoutParams(-1,-1); int inset=selected?dp(2):0;
            ip.setMargins(inset,inset,inset,inset);tile.addView(image,ip);
            TextView label=text(names[i]+(selected?"  ✓":""),14);label.setTextColor(0xFFF5F5F7);
            label.setGravity(Gravity.CENTER_VERTICAL);label.setPadding(dp(12),0,dp(12),0);
            label.setBackground(new android.graphics.drawable.GradientDrawable(GradientDrawable.Orientation.TOP_BOTTOM,
                    new int[]{0x00111315,0xE0111315}));
            FrameLayout.LayoutParams lp=new FrameLayout.LayoutParams(-1,dp(56),Gravity.BOTTOM); tile.addView(label,lp);
            tile.setOnClickListener(v->{
                if(importing)return;
                // LB08：从触点扩散一圈墨。
                //
                // 快速重选时新的一圈接续旧的（spreadFrom 内部重置 start，
                // 不叠加成一片糊）。触点坐标用点击位置，不是控件中心——
                // 用户手指在哪，墨就从哪散开。
                if (inkLayer != null) {
                    // 触点要换算到 inkLayer 的坐标系。
                    //
                    // v.getX() 已经是相对父容器的坐标，再加 getLeft() 会
                    // 重复累加（实测算出 (1000,0)，墨从右上角散开）。
                    // 用两个 View 的屏幕坐标相减才准。
                    int[] tilePos = new int[2];
                    int[] layerPos = new int[2];
                    v.getLocationOnScreen(tilePos);
                    inkLayer.getLocationOnScreen(layerPos);
                    inkLayer.spreadFrom(
                            tilePos[0] - layerPos[0] + v.getWidth() / 2f,
                            tilePos[1] - layerPos[1] + v.getHeight() / 2f);
                }
                OxWallpaper.select(id);render();scene.refreshBackdrop();
            });
            LinearLayout.LayoutParams tp=new LinearLayout.LayoutParams(0,dp(208),1);if(i%2==0)tp.rightMargin=dp(10);
            row.addView(tile,tp);
            if(i==ids.length-2 && !new java.io.File(getFilesDir(),"ox-wallpaper.jpg").exists())
                row.addView(new View(this),new LinearLayout.LayoutParams(0,dp(208),1));
        }
        TextView note=text("图片仅保存在本机。重新选择不会修改相册中的原图。",12);
        note.setTextColor(OxMaterial.muted(SkinEngine.isDark()));column.addView(note);
    }

    private Bitmap thumbnail(String id) {
        try {
            BitmapFactory.Options options=new BitmapFactory.Options();options.inSampleSize=8;
            if("custom".equals(id)) return BitmapFactory.decodeFile(new java.io.File(getFilesDir(),"ox-wallpaper.jpg").getPath(),options);
            OxWallpaper.Builtin builtin=OxWallpaper.Builtin.valueOf(id.toUpperCase(java.util.Locale.ROOT));
            try(InputStream input=getAssets().open(builtin.asset)){return BitmapFactory.decodeStream(input,null,options);}
        }catch(Exception e){return null;}
    }

    private void pick() {
        Intent intent=new Intent(Intent.ACTION_OPEN_DOCUMENT);intent.addCategory(Intent.CATEGORY_OPENABLE);
        intent.setType("image/*");
        try {startActivityForResult(intent,PICK);}
        catch(android.content.ActivityNotFoundException e){org.telegram.ox.ui.component.OxDialog.toast(this,"没有可用的图片选择器");}
    }

    @Override protected void onActivityResult(int request,int result,Intent data){
        super.onActivityResult(request,result,data);
        if(request!=PICK||result!=RESULT_OK||data==null||data.getData()==null)return;
        importing=true;render();android.net.Uri uri=data.getData();
        IO.execute(()->{
            String failure=null;
            try{OxWallpaper.importImage(getApplicationContext(),uri);}catch(Exception e){failure=e.getMessage();}
            final String error=failure;
            runOnUiThread(()->{importing=false;if(isFinishing()||isDestroyed())return;
                render();scene.refreshBackdrop();
                org.telegram.ox.ui.component.OxDialog.toast(this,error==null?"背景图片已应用到所有页面":error);
            });
        });
    }
    private TextView text(String value,int size){TextView t=new TextView(this);t.setText(value);t.setTextSize(size);
        t.setTextColor(OxMaterial.foreground(SkinEngine.isDark()));t.setIncludeFontPadding(false);return t;}
    private void glass(View view,float radius){OxMaterial.apply(view,OxMaterial.resolve(OxMaterial.Layer.CONTROL,
            org.telegram.ox.OxMode.getMaterialStudy(),radius),OxMaterial.surface(SkinEngine.isDark()),0);}
    private int dp(float value){return Math.round(value*getResources().getDisplayMetrics().density);}
}
