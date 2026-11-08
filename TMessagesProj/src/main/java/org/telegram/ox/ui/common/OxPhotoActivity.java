package org.telegram.ox.ui.common;

import android.content.Intent;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.net.Uri;
import android.os.Bundle;
import android.view.Gravity;
import android.view.ViewGroup;
import android.widget.ImageView;
import android.widget.LinearLayout;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import java.io.File;
import java.io.FileOutputStream;
import java.io.InputStream;
import java.util.ArrayList;
import java.util.List;

/**
 * 「拍立得」卡片页。
 *
 * <p>从相册选图，存到应用私有目录，网格展示。
 * 点图看大图，长按删除。
 */
public class OxPhotoActivity extends OxCardPageActivity {

    private static final int REQ_PICK = 1001;
    private static final int GRID_COLS = 3;

    @NonNull
    private final List<File> photos = new ArrayList<>();

    @NonNull
    @Override
    protected String pageTitle() {
        return "拍立得";
    }

    @Override
    protected void buildContent(@NonNull LinearLayout col) {
        loadPhotos();

        if (photos.isEmpty()) {
            addNotice(col, "还没有照片",
                    "点下面的「选照片」，从相册挑几张存进来。");
        } else {
            col.addView(buildGrid());
        }

        col.addView(gap(16));

        LinearLayout c = card();
        c.addView(row("选照片", "从相册添加"));
        c.setClickable(true);
        c.setFocusable(true);
        c.setContentDescription("从相册选照片");
        c.setOnClickListener(v -> pickPhoto());
        org.telegram.ox.ui.motion.OxMotion.press(c);
        col.addView(c, cardLp());
    }

    /** 读已存的照片。 */
    private void loadPhotos() {
        photos.clear();
        File dir = photoDir();
        File[] all = dir.listFiles();
        if (all == null) return;
        java.util.Arrays.sort(all, (a, b) ->
                Long.compare(b.lastModified(), a.lastModified()));
        for (File f : all) {
            if (f.isFile() && f.getName().endsWith(".jpg")) photos.add(f);
        }
    }

    @NonNull
    private File photoDir() {
        File d = new File(getFilesDir(), "oxphotos");
        if (!d.exists()) d.mkdirs();
        return d;
    }

    /** 网格。 */
    @NonNull
    private android.view.View buildGrid() {
        LinearLayout wrap = new LinearLayout(this);
        wrap.setOrientation(LinearLayout.VERTICAL);

        LinearLayout row = null;
        for (int i = 0; i < photos.size(); i++) {
            if (i % GRID_COLS == 0) {
                row = new LinearLayout(this);
                row.setOrientation(LinearLayout.HORIZONTAL);
                LinearLayout.LayoutParams rlp = new LinearLayout.LayoutParams(
                        ViewGroup.LayoutParams.MATCH_PARENT,
                        ViewGroup.LayoutParams.WRAP_CONTENT);
                if (i > 0) rlp.topMargin = dp(8);
                wrap.addView(row, rlp);
            }
            final File f = photos.get(i);
            ImageView iv = new ImageView(this);
            iv.setScaleType(ImageView.ScaleType.CENTER_CROP);
            iv.setBackgroundColor(color("surfaceSunken", 0xFFF1EEE5));
            iv.setContentDescription("照片 " + (i + 1));
            iv.setClickable(true);
            iv.setFocusable(true);
            iv.setOnClickListener(v -> viewPhoto(f));
            iv.setOnLongClickListener(v -> {
                deletePhoto(f);
                return true;
            });
            Bitmap bmp = decodePhoto(f,dp(160),dp(160));
            if (bmp != null) iv.setImageBitmap(bmp);
            org.telegram.ox.ui.motion.OxMotion.press(iv);

            LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(0, dp(110), 1f);
            if (i % GRID_COLS > 0) lp.leftMargin = dp(8);
            row.addView(iv, lp);
        }
        // 补齐空位
        if (row != null) {
            int filled = photos.size() % GRID_COLS;
            if (filled > 0) {
                for (int i = filled; i < GRID_COLS; i++) {
                    android.view.View sp = new android.view.View(this);
                    LinearLayout.LayoutParams lp =
                            new LinearLayout.LayoutParams(0, dp(110), 1f);
                    lp.leftMargin = dp(8);
                    row.addView(sp, lp);
                }
            }
        }

        LinearLayout.LayoutParams wlp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        wlp.leftMargin = dp(GROUP_MARGIN_H);
        wlp.rightMargin = dp(GROUP_MARGIN_H);
        wrap.setLayoutParams(wlp);
        return wrap;
    }

    /** 选照片。 */
    private void pickPhoto() {
        try {
            Intent i = new Intent(Intent.ACTION_PICK);
            i.setType("image/*");
            startActivityForResult(i, REQ_PICK);
        } catch (Throwable t) {
            org.telegram.ox.OxLog.w("OxPhoto", "打开相册失败", t);
            toast("打不开相册");
        }
    }

    @Override
    protected void onActivityResult(int req, int result, @Nullable Intent data) {
        super.onActivityResult(req, result, data);
        if (req != REQ_PICK || result != RESULT_OK || data == null) return;
        Uri uri = data.getData();
        if (uri == null) return;
        try {
            InputStream in = getContentResolver().openInputStream(uri);
            if (in == null) return;
            File out = new File(photoDir(), "p_" + System.currentTimeMillis() + ".jpg");
            FileOutputStream fos = new FileOutputStream(out);
            byte[] buf = new byte[8192];
            int n;
            while ((n = in.read(buf)) > 0) fos.write(buf, 0, n);
            fos.close();
            in.close();
            rebuild();
        } catch (Throwable t) {
            org.telegram.ox.OxLog.w("OxPhoto", "保存照片失败", t);
            toast("保存失败：" + t.getMessage());
        }
    }

    /** 看大图。 */
    private void viewPhoto(@NonNull File f) {
        android.app.Dialog d = new android.app.Dialog(this,
                android.R.style.Theme_Black_NoTitleBar_Fullscreen);
        org.telegram.ox.ui.shell.OxPresentation.own(d,this);
        ImageView iv = new ImageView(this);
        iv.setScaleType(ImageView.ScaleType.FIT_CENTER);
        Bitmap bmp = decodePhoto(f,getResources().getDisplayMetrics().widthPixels,
                getResources().getDisplayMetrics().heightPixels);
        if (bmp == null) {toast("无法读取这张照片");return;}
        iv.setImageBitmap(bmp);
        iv.setOnClickListener(v -> d.dismiss());
        android.widget.FrameLayout viewer = new android.widget.FrameLayout(this);
        viewer.setBackgroundColor(0xFF090A0C);
        viewer.addView(iv, new android.widget.FrameLayout.LayoutParams(-1,-1));
        android.widget.TextView close = new android.widget.TextView(this);
        close.setText("×");close.setTextSize(26);close.setTextColor(0xFFF5F5F7);
        close.setGravity(android.view.Gravity.CENTER);close.setContentDescription("关闭照片");
        close.setOnClickListener(v -> d.dismiss());
        android.widget.FrameLayout.LayoutParams cp = new android.widget.FrameLayout.LayoutParams(dp(44),dp(44),
                android.view.Gravity.TOP|android.view.Gravity.END);
        cp.setMargins(dp(16),dp(20),dp(16),0);viewer.addView(close,cp);
        d.setContentView(viewer);
        d.show();
        d.setOnDismissListener(dialog->iv.setImageDrawable(null));
        if (d.getWindow()!=null) d.getWindow().setLayout(-1,-1);
        viewer.post(() -> {
            if (!d.isShowing() || !org.telegram.ox.ui.shell.OxMaterial.enabled()) return;
            close.setVisibility(android.view.View.INVISIBLE);
            org.telegram.ox.ui.shell.OxPopupSurface.apply(close,viewer,22,true);
            close.setVisibility(android.view.View.VISIBLE);
        });
    }

    @Nullable private Bitmap decodePhoto(File file,int width,int height){
        try{
            BitmapFactory.Options options=new BitmapFactory.Options();options.inJustDecodeBounds=true;
            BitmapFactory.decodeFile(file.getAbsolutePath(),options);
            if(options.outWidth<=0||options.outHeight<=0)return null;
            options.inSampleSize=OxImageBounds.sampleSize(options.outWidth,options.outHeight,width,height);
            options.inJustDecodeBounds=false;
            Bitmap decoded=BitmapFactory.decodeFile(file.getAbsolutePath(),options);if(decoded==null)return null;
            androidx.exifinterface.media.ExifInterface exif=new androidx.exifinterface.media.ExifInterface(file);
            int orientation=exif.getAttributeInt(androidx.exifinterface.media.ExifInterface.TAG_ORIENTATION,1);
            android.graphics.Matrix matrix=new android.graphics.Matrix();
            switch(orientation){
                case 2:matrix.setScale(-1,1);break;
                case 3:matrix.setRotate(180);break;
                case 4:matrix.setScale(1,-1);break;
                case 5:matrix.setRotate(90);matrix.postScale(-1,1);break;
                case 6:matrix.setRotate(90);break;
                case 7:matrix.setRotate(-90);matrix.postScale(-1,1);break;
                case 8:matrix.setRotate(-90);break;
                default:return decoded;
            }
            Bitmap rotated=Bitmap.createBitmap(decoded,0,0,decoded.getWidth(),decoded.getHeight(),matrix,true);
            if(rotated!=decoded)decoded.recycle();return rotated;
        }catch(Exception|OutOfMemoryError error){
            org.telegram.ox.OxLog.w("OxPhoto","照片解码失败",error);return null;
        }
    }

    /** 删照片。 */
    private void deletePhoto(@NonNull File f) {
        org.telegram.ox.ui.component.OxDialog.confirm(this, "删除照片",
                "删了就找不回来了。", "删除", () -> {
                    if (f.delete()) rebuild();
                }, true);
    }

    private void rebuild() {
        content.removeAllViews();
        buildContent(content);
    }

    private void toast(@NonNull String msg) {
        org.telegram.ox.ui.component.OxDialog.toast(this, msg);
    }

    @NonNull
    private android.view.View gap(float h) {
        android.view.View v = new android.view.View(this);
        v.setLayoutParams(new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT, dp(h)));
        return v;
    }
}
