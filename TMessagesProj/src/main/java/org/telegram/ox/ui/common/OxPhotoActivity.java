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
import android.widget.TextView;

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

        // 照片页的可选特效层（LeiBox share_sheet）。
        //
        // 分享面板收拢效果：挂在内容区最前，装饰在照片网格背后，
        // 不挡点击、不进无障碍树、开关关着时 GONE。
        boolean alive = !isFinishing() && !isDestroyed();
        if (org.telegram.ox.ui.shell.OxEffect.shouldDraw("share_sheet", alive)) {
            android.view.View sheet = new org.telegram.ox.ui.shell.OxShareSheetView(this);
            sheet.setClickable(false);
            sheet.setFocusable(false);
            sheet.setImportantForAccessibility(
                    android.view.View.IMPORTANT_FOR_ACCESSIBILITY_NO);
            int h = Math.round(160 * getResources().getDisplayMetrics().density);
            col.addView(sheet, new LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT, h));
        }

        if (photos.isEmpty()) {
            addNotice(col, "还没有照片",
                    "点下面的「选照片」，从相册挑几张存进来。");
        } else {
            // LB03 纵深浏览：手势入口。
            //
            // 只在效果开着时出现，且和普通网格并列——用户想回到列表随时
            // 能切回来。真实图片路径直接喂给绘制层，不是画色块。
            if (org.telegram.ox.ui.shell.OxEffect.shouldDraw("depth_browse", alive)) {
                col.addView(buildDepthBrowse());
            }
            col.addView(buildGrid());
        }

        col.addView(gap(org.telegram.ox.ui.shell.OxSpace.BASE));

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
    /**
     * 纵深浏览区（LB03）。
     *
     * <p>真实照片按 Z 轴排开，拖动推进/后退。下面的普通网格仍在——这就是
     * 「手势/普通列表双入口」：手势是这里，列表是网格。
     */
    @NonNull
    private android.view.View buildDepthBrowse() {
        LinearLayout box = new LinearLayout(this);
        box.setOrientation(LinearLayout.VERTICAL);

        org.telegram.ox.ui.shell.OxDepthBrowseView browse =
                new org.telegram.ox.ui.shell.OxDepthBrowseView(this);
        java.util.List<String> paths = new ArrayList<>();
        for (File photo : photos) paths.add(photo.getAbsolutePath());
        browse.setImages(paths);
        browse.setIndex(0);
        browse.setRunning(true);
        browse.setContentDescription("纵深浏览，" + photos.size() + " 张照片，拖动切换");
        int h = Math.round(260 * getResources().getDisplayMetrics().density);
        box.addView(browse, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, h));

        // 拖动推进：横向滑动按控件宽度的一半换算成一张。
        final float[] downX = {0f};
        final int[] startIndex = {0};
        browse.setOnTouchListener((v, event) -> {
            switch (event.getActionMasked()) {
                case android.view.MotionEvent.ACTION_DOWN:
                    downX[0] = event.getX();
                    startIndex[0] = currentDepthIndex;
                    return true;
                case android.view.MotionEvent.ACTION_MOVE: {
                    float span = Math.max(1f, v.getWidth() * 0.5f);
                    int delta = Math.round((downX[0] - event.getX()) / span);
                    int next = Math.max(0, Math.min(photos.size() - 1, startIndex[0] + delta));
                    if (next != currentDepthIndex) {
                        currentDepthIndex = next;
                        browse.setIndex(next);
                    }
                    return true;
                }
                case android.view.MotionEvent.ACTION_UP:
                case android.view.MotionEvent.ACTION_CANCEL:
                    return true;
                default:
                    return false;
            }
        });
        return box;
    }

    /** 纵深浏览当前停在第几张；拖动时更新。 */
    private int currentDepthIndex;

    private android.view.View buildGrid() {
        LinearLayout wrap = new LinearLayout(this);
        wrap.setOrientation(LinearLayout.VERTICAL);

        LinearLayout row = null;
        final java.util.Map<String, String> captions = loadCaptions();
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
            final String paperText = paperCaption(f, captions);
            // L05：相纸呈现——白边 + 底部注释（留言优先，没留言用日期）。
            // 拍立得的样子就是「照片压在一张白纸上、下面手写日期」，
            // 直接铺一张 ImageView 是相册，不是拍立得。
            LinearLayout paper = new LinearLayout(this);
            paper.setOrientation(LinearLayout.VERTICAL);
            paper.setBackground(paperBackground());
            paper.setContentDescription("照片 " + (i + 1) + "，" + paperText);
            paper.setClickable(true);
            paper.setFocusable(true);
            paper.setOnClickListener(v -> viewPhoto(f));
            paper.setOnLongClickListener(v -> {
                showPhotoActions(f);
                return true;
            });

            ImageView iv = new ImageView(this);
            iv.setScaleType(ImageView.ScaleType.CENTER_CROP);
            iv.setBackgroundColor(color("surfaceSunken", 0xFFF1EEE5));
            Bitmap bmp = decodePhoto(f, dp(160), dp(160));
            if (bmp != null) iv.setImageBitmap(bmp);
            int pad = dp(6);
            paper.setPadding(pad, pad, pad, 0);
            paper.addView(iv, new LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT, dp(96)));

            // 日期注释：手写感的衬线小字，居中。
            TextView caption = new TextView(this);
            caption.setText(paperText);
            caption.setTextSize(android.util.TypedValue.COMPLEX_UNIT_SP, 10.5f);
            caption.setTypeface(org.telegram.ox.ui.font.OxFonts.serif(this));
            caption.setIncludeFontPadding(false);
            caption.setGravity(android.view.Gravity.CENTER);
            caption.setTextColor(0xFF3A3A38);
            LinearLayout.LayoutParams capLp = new LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT, dp(22));
            paper.addView(caption, capLp);

            org.telegram.ox.ui.motion.OxMotion.press(paper);

            LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(0, dp(124), 1f);
            if (i % GRID_COLS > 0) lp.leftMargin = dp(8);
            row.addView(paper, lp);
        }
        // 补齐空位
        if (row != null) {
            int filled = photos.size() % GRID_COLS;
            if (filled > 0) {
                for (int i = filled; i < GRID_COLS; i++) {
                    android.view.View sp = new android.view.View(this);
                    LinearLayout.LayoutParams lp =
                            new LinearLayout.LayoutParams(0, dp(124), 1f);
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

    /** 相纸底：暖白 + 轻投影感的描边。 */
    @NonNull
    private android.graphics.drawable.GradientDrawable paperBackground() {
        android.graphics.drawable.GradientDrawable d =
                new android.graphics.drawable.GradientDrawable();
        d.setShape(android.graphics.drawable.GradientDrawable.RECTANGLE);
        // 相纸是暖白，不跟随深色皮肤变黑——这是实物照片的质感。
        d.setColor(0xFFFDFCF8);
        d.setCornerRadius(dp(org.telegram.ox.ui.shell.OxDimens.R_HAIR));
        d.setStroke(Math.max(1, dp(0.5f)), 0x1A000000);
        return d;
    }

    /**
     * 照片留言（L05.2）。
     *
     * <p>存 {@code files/oxphotos/captions.json}，键是文件名，值是用户写的话。
     * 不存进 EXIF——那是原图数据，不该被应用改写；也不存 prefs——照片删了
     * 留言要跟着走，同目录文件最省心。
     */
    @NonNull
    private java.util.Map<String, String> loadCaptions() {
        java.util.Map<String, String> out = new java.util.LinkedHashMap<>();
        File f = new File(new File(getFilesDir(), "oxphotos"), "captions.json");
        if (!f.exists()) return out;
        try (java.io.BufferedReader r = new java.io.BufferedReader(
                new java.io.InputStreamReader(new java.io.FileInputStream(f),
                        java.nio.charset.StandardCharsets.UTF_8))) {
            org.json.JSONObject o = new org.json.JSONObject(r.readLine());
            java.util.Iterator<String> it = o.keys();
            while (it.hasNext()) {
                String k = it.next();
                out.put(k, o.optString(k, ""));
            }
        } catch (Throwable unreadable) {
            // 坏文件就当没有留言，不让它挡住照片列表。
        }
        return out;
    }

    /** 写一条留言。空串表示删除。 */
    private void saveCaption(@NonNull String name, @NonNull String text) {
        java.util.Map<String, String> all = loadCaptions();
        if (text.trim().isEmpty()) all.remove(name);
        else all.put(name, text.trim());
        org.json.JSONObject o = new org.json.JSONObject();
        try {
            for (java.util.Map.Entry<String, String> e : all.entrySet()) {
                o.put(e.getKey(), e.getValue());
            }
        } catch (Throwable ignored) {
            return;
        }
        File dir = new File(getFilesDir(), "oxphotos");
        if (!dir.exists() && !dir.mkdirs()) return;
        File f = new File(dir, "captions.json");
        try (java.io.FileOutputStream out = new java.io.FileOutputStream(f)) {
            out.write(o.toString().getBytes(java.nio.charset.StandardCharsets.UTF_8));
        } catch (Throwable cannotWrite) {
            toast("留言没保存上");
        }
    }

    /** 拍立得底部那行字：有留言用留言，没有才用日期。 */
    @NonNull
    private String paperCaption(@NonNull File f, @NonNull java.util.Map<String, String> captions) {
        String note = captions.get(f.getName());
        return note == null || note.isEmpty() ? photoDate(f) : note;
    }

    /** 照片日期注释：yyyy.MM.dd。 */
    @NonNull
    private static String photoDate(@NonNull File f) {
        return new java.text.SimpleDateFormat("yyyy.MM.dd", java.util.Locale.getDefault())
                .format(new java.util.Date(f.lastModified()));
    }

    /** 长按照片：查看 / 分享 / 裁切 / 删除。 */
    private void showPhotoActions(@NonNull File f) {
        String[] labels = {"查看", "分享", "写留言", "裁切", "删除"};
        org.telegram.ox.ui.component.OxDialog.list(this, labels, which -> {
            if (which == 0) {
                viewPhoto(f);
            } else if (which == 1) {
                sharePhoto(f);
            } else if (which == 2) {
                editCaption(f);
            } else if (which == 3) {
                cropPhoto(f);
            } else if (which == 4) {
                deletePhoto(f);
            }
        });
    }

    /**
     * 系统分享（LB40）。
     *
     * <p>真实文件走 FileProvider 的 content:// URI，交给系统选择器。
     * 不虚构成员、不虚构邀请后端——这是本地导出，不是社交分享。
     *
     * <p>同时驱动 share_sheet 的收拢动画：面板从展开收到收起，表示
     * 「分享面板已经弹出去」。动画是反馈，不是功能本身。
     */
    /**
     * 写/改照片留言（L05.2）。
     *
     * <p>预填已有留言，方便改。清空保存等于删除留言，回到显示日期。
     */
    private void editCaption(@NonNull File f) {
        String current = loadCaptions().get(f.getName());
        android.widget.EditText input = new android.widget.EditText(this);
        input.setText(current == null ? "" : current);
        input.setSelection(input.getText().length());
        input.setHint("写点什么，留空则显示日期");
        org.telegram.ox.ui.component.OxDialog.editText(this, "写留言",
                input, "保存", text -> {
                    saveCaption(f.getName(), text == null ? "" : text);
                    // loadPhotos 只重读文件列表，不重建视图——留言写进去了
                    // 但卡片还是旧文字（实测 captions.json 有值、卡片仍显示日期）。
                    // recreate 才会重新走一遍渲染。
                    recreate();
                });
    }

    private void sharePhoto(@NonNull File f) {
        if (!f.exists()) {
            toast("文件不在了");
            return;
        }
        try {
            android.net.Uri uri = androidx.core.content.FileProvider.getUriForFile(
                    this, getPackageName() + ".oxfiles", f);
            android.content.Intent send = new android.content.Intent(
                    android.content.Intent.ACTION_SEND);
            send.setType("image/jpeg");
            send.putExtra(android.content.Intent.EXTRA_STREAM, uri);
            send.addFlags(android.content.Intent.FLAG_GRANT_READ_URI_PERMISSION);
            // Android 12+ 必须显式 setClipData。
            //
            // 只加 FLAG_GRANT_READ_URI_PERMISSION 不够——选择器进程读不到
            // EXTRA_STREAM 里的 URI，实测 11 条 Permission Denial。
            // setClipData 把 URI 放进 clip，系统才会把授权一起传过去。
            android.content.ClipData clip = android.content.ClipData.newRawUri("photo", uri);
            send.setClipData(clip);
            android.content.Intent chooser =
                    android.content.Intent.createChooser(send, "分享照片");
            chooser.addFlags(android.content.Intent.FLAG_GRANT_READ_URI_PERMISSION);
            startActivity(chooser);
            // 面板收拢：展开态 → 收起态。
            playShareSheetCollapse();
        } catch (Throwable failure) {
            // 拿不到 URI 就如实报错，不假装分享成功。
            toast("分享失败：" + (failure.getMessage() == null
                    ? failure.getClass().getSimpleName() : failure.getMessage()));
        }
    }

    /** 播一次分享面板收拢（LB40）。层是临时的，播完移除。 */
    private void playShareSheetCollapse() {
        if (isFinishing() || isDestroyed()) return;
        if (!org.telegram.ox.ui.shell.OxEffect.shouldDraw("share_sheet", true)) return;
        final org.telegram.ox.ui.shell.OxShareSheetView sheet =
                new org.telegram.ox.ui.shell.OxShareSheetView(this);
        sheet.setClickable(false);
        sheet.setFocusable(false);
        sheet.setImportantForAccessibility(
                android.view.View.IMPORTANT_FOR_ACCESSIBILITY_NO);
        // 宿主是 content（LinearLayout），不是 Activity 本身。
        //
        // OxCardPageActivity 没有 addView；内容区是 content。用
        // LinearLayout.LayoutParams 加进去，播完移除。
        if (content == null) return;
        int h = Math.round(160 * getResources().getDisplayMetrics().density);
        content.addView(sheet, new android.widget.LinearLayout.LayoutParams(
                android.view.ViewGroup.LayoutParams.MATCH_PARENT, h));
        sheet.setRunning(true);
        sheet.setOpen(true);
        // 展开一帧后收拢——「弹出去再收回来」。
        sheet.postDelayed(() -> sheet.setOpen(false), 120);
        sheet.postDelayed(() -> {
            sheet.setRunning(false);
            content.removeView(sheet);
        }, 900);
    }

    /**
     * 裁切：按正方形居中裁切并覆盖原文件。
     *
     * <p>拍立得是方片，裁成 1:1 才像相纸。裁切后写回同一路径，日期
     * 注释跟着原文件的修改时间走，所以先记下再恢复。
     */
    /**
     * 裁切：交互式把手 + 实时尺寸提示 + 取消（LB23）。
     *
     * <p>原来固定居中裁成 1:1——用户没法调范围，脸偏一点就只能重选。
     * 现在用 OxCropHandlesView：四角可拖、底部实时显示裁切尺寸、取消
     * 直接退出不动原图。
     *
     * <p>裁切框是相对 View 的坐标，原图有 FIT_CENTER 留的黑边，所以
     * 要减掉偏移再除缩放，才是原图上的像素位置。这段映射抽成静态
     * mapCropToImage，E01 那轮已有单测钉住。
     */
    private void cropPhoto(@NonNull File f) {
        android.graphics.Bitmap src;
        try {
            src = android.graphics.BitmapFactory.decodeFile(f.getPath());
        } catch (Throwable unreadable) {
            src = null;
        }
        if (src == null) {
            toast("读不到这张照片");
            return;
        }
        final android.graphics.Bitmap raw = src;
        final android.app.Dialog dialog = new android.app.Dialog(this);
        dialog.requestWindowFeature(android.view.Window.FEATURE_NO_TITLE);

        android.widget.FrameLayout root = new android.widget.FrameLayout(this);
        root.setBackgroundColor(0xFF0A0C0E);

        android.widget.ImageView preview = new android.widget.ImageView(this);
        preview.setScaleType(android.widget.ImageView.ScaleType.FIT_CENTER);
        preview.setImageBitmap(raw);
        root.addView(preview, new android.widget.FrameLayout.LayoutParams(-1, -1));

        final org.telegram.ox.ui.shell.OxCropHandlesView crop =
                new org.telegram.ox.ui.shell.OxCropHandlesView(this);
        root.addView(crop, new android.widget.FrameLayout.LayoutParams(-1, -1));

        android.widget.LinearLayout bar = new android.widget.LinearLayout(this);
        bar.setOrientation(android.widget.LinearLayout.HORIZONTAL);
        bar.setGravity(android.view.Gravity.CENTER_VERTICAL);
        bar.setBackgroundColor(0xCC15181A);
        bar.setPadding(dp(16), dp(10), dp(16), dp(10));

        final android.widget.TextView hint = new android.widget.TextView(this);
        hint.setText("拖四角调整裁切范围");
        hint.setTextSize(android.util.TypedValue.COMPLEX_UNIT_SP, 12f);
        hint.setTextColor(0xFFB8BDC4);
        bar.addView(hint, new android.widget.LinearLayout.LayoutParams(0, -2, 1f));

        // 实时尺寸提示：拖把手时跟着变。
        crop.setOnSize((w, h) -> hint.setText(w + " × " + h));

        android.widget.TextView cancel = new android.widget.TextView(this);
        cancel.setText("取消");
        cancel.setTextSize(android.util.TypedValue.COMPLEX_UNIT_SP, 14f);
        cancel.setTextColor(0xFFD0D2D6);
        cancel.setPadding(dp(16), dp(8), dp(16), dp(8));
        cancel.setClickable(true);
        cancel.setOnClickListener(v -> {
            // 取消：回到初始框，再关掉。原图一点不动。
            crop.cancel();
            dialog.dismiss();
        });
        bar.addView(cancel, new android.widget.LinearLayout.LayoutParams(-2, -2));

        android.widget.TextView save = new android.widget.TextView(this);
        save.setText("保存");
        save.setTextSize(android.util.TypedValue.COMPLEX_UNIT_SP, 14f);
        save.setTextColor(0xFF141210);
        save.setBackgroundColor(0xFFC8EF6A);
        save.setPadding(dp(20), dp(8), dp(20), dp(8));
        save.setClickable(true);
        save.setOnClickListener(v -> {
            try {
                android.graphics.RectF box = crop.currentBox();
                int[] mapped = org.telegram.ox.ui.shell.OxCropHandlesView.mapCropToImage(
                        new float[]{box.left, box.top, box.right, box.bottom},
                        crop.getWidth(), crop.getHeight(),
                        raw.getWidth(), raw.getHeight());
                android.graphics.Rect srcRect = new android.graphics.Rect(
                        mapped[0], mapped[1], mapped[0] + mapped[2], mapped[1] + mapped[3]);
                android.graphics.Bitmap piece = android.graphics.Bitmap.createBitmap(
                        raw, srcRect.left, srcRect.top,
                        Math.max(1, srcRect.width()), Math.max(1, srcRect.height()));
                File tmp = new File(f.getParentFile(), f.getName() + ".tmp");
                try (java.io.FileOutputStream out = new java.io.FileOutputStream(tmp)) {
                    piece.compress(android.graphics.Bitmap.CompressFormat.JPEG, 92, out);
                }
                if (piece != raw) piece.recycle();
                if (!tmp.renameTo(f)) {
                    // rename 失败就退回复制，不让用户以为裁好了。
                    try (java.io.FileInputStream in = new java.io.FileInputStream(tmp);
                         java.io.FileOutputStream out = new java.io.FileOutputStream(f)) {
                        byte[] buf = new byte[8192];
                        int n;
                        while ((n = in.read(buf)) > 0) out.write(buf, 0, n);
                    }
                    //noinspection ResultOfMethodCallIgnored
                    tmp.delete();
                }
                dialog.dismiss();
                loadPhotos();
                toast("已裁切");
            } catch (Throwable failure) {
                toast("裁切失败：" + (failure.getMessage() == null
                        ? failure.getClass().getSimpleName() : failure.getMessage()));
            }
        });
        bar.addView(save, new android.widget.LinearLayout.LayoutParams(-2, -2));

        android.widget.FrameLayout.LayoutParams barLp = new android.widget.FrameLayout.LayoutParams(
                -1, -2, android.view.Gravity.BOTTOM);
        root.addView(bar, barLp);

        dialog.setContentView(root);
        // 全屏：裁切页要盖住整个屏幕，不然背后还能看到照片列表。
        android.view.Window win = dialog.getWindow();
        if (win != null) {
            win.setLayout(android.view.ViewGroup.LayoutParams.MATCH_PARENT,
                    android.view.ViewGroup.LayoutParams.MATCH_PARENT);
            win.setBackgroundDrawable(new android.graphics.drawable.ColorDrawable(0xFF0A0C0E));
        }
        dialog.setOnDismissListener(d -> raw.recycle());
        dialog.show();
        // show() 之后再设一次：部分 ROM 在 show 时会重置窗口尺寸。
        if (win != null) {
            win.setLayout(android.view.ViewGroup.LayoutParams.MATCH_PARENT,
                    android.view.ViewGroup.LayoutParams.MATCH_PARENT);
        }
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
