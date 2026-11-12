package org.telegram.ox;

import android.content.Context;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.graphics.Rect;
import android.graphics.RectF;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import java.io.File;
import java.io.FileOutputStream;

/**
 * 头像图片的读写与圆裁。
 *
 * <p>E01 要求「资料编辑首先显示可点击的头像，其次名字；选择图片后支持
 * 裁切、缩放和保存」。
 *
 * <p>原来 {@code OxAgent.avatarPath} 这个字段存在、导入导出也认它，但
 * 资料页从不读它——头像永远显示名字首字母。用户即使手动把路径填进编辑
 * 框，界面上也看不到图。
 *
 * <p>这里补上读的一侧：{@link #load} 解码并圆裁，{@link #save} 把用户
 * 选的图存成头像母版。
 */
public final class OxAvatar {

    /** 头像母版最大边长。太大浪费内存，头像显示也就 96dp。 */
    private static final int MAX_SIDE = 512;
    /** 单文件上限。超过多半是原图直接丢进来，不接。 */
    private static final long MAX_BYTES = 8L * 1024 * 1024;

    /** 头像缓存：最多 8 张，避免每个页面各解一遍同一张图。 */
    private static final int CACHE_MAX = 8;
    private static final java.util.LinkedHashMap<String, Bitmap> CACHE =
            new java.util.LinkedHashMap<String, Bitmap>(16, 0.75f, true) {
                @Override protected boolean removeEldestEntry(
                        java.util.Map.Entry<String, Bitmap> eldest) {
                    return size() > CACHE_MAX;
                }
            };

    private OxAvatar() {
    }

    /**
     * 读一张头像，圆裁好。
     *
     * @return 没有头像、文件读不出、太大时返回 null——调用方退回首字母
     */
    @Nullable
    public static Bitmap load(@Nullable String path) {
        if (path == null || path.isEmpty()) return null;
        try {
            File f = new File(path);
            if (!f.isFile() || f.length() <= 0 || f.length() > MAX_BYTES) return null;
            final String key = cacheKey(path, f.lastModified(), f.length());
            synchronized (CACHE) {
                Bitmap cached = CACHE.get(key);
                if (cached != null && !cached.isRecycled()) return cached;
            }
            Bitmap raw = BitmapFactory.decodeFile(path);
            if (raw == null) return null;
            Bitmap scaled = scaleDown(raw, MAX_SIDE);
            if (scaled != raw) raw.recycle();
            Bitmap out = circle(scaled);
            synchronized (CACHE) {
                CACHE.put(key, out);
            }
            return out;
        } catch (Throwable t) {
            OxLog.ignorable("OxAvatar", "读头像失败", t);
            return null;
        }
    }

    /**
     * M3.5：缓存键 = 路径 + 修改时间 + 文件大小。
     *
     * <p>用 mtime/size 而不是手动版本号：重新裁剪会覆盖同一个文件，
     * 键自然变化，不需要调用方记得来清缓存；同时又能对「只更新这张头像」
     * 做精确失效，而不是清空所有图。
     */
    @NonNull
    static String cacheKey(@NonNull String path, long modified, long length) {
        return path + "|" + modified + "|" + length;
    }

    /** 只失效某个路径的缓存（换了头像时调用；不清其它图）。 */
    public static void invalidate(@Nullable String path) {
        if (path == null || path.isEmpty()) return;
        String prefix = path + "|";
        synchronized (CACHE) {
            CACHE.keySet().removeIf(key -> key.startsWith(prefix));
        }
    }

    /**
     * 把一张图存成头像母版。
     *
     * <p>存到 {@code files/oxavatars/<name>.png}，返回绝对路径。
     * 调用方把这个路径写进 {@code OxAgent.avatarPath}。
     *
     * @param name 文件名（一般用 agent id）
     * @return 保存后的绝对路径，失败返回 null
     */
    @Nullable
    public static String save(@NonNull Context ctx, @NonNull String name,
                              @NonNull Bitmap bitmap) {
        try {
            File dir = new File(ctx.getFilesDir(), "oxavatars");
            if (!dir.exists() && !dir.mkdirs()) return null;
            File out = new File(dir, safeName(name) + ".png");
            Bitmap scaled = scaleDown(bitmap, MAX_SIDE);
            try (FileOutputStream fos = new FileOutputStream(out)) {
                scaled.compress(Bitmap.CompressFormat.PNG, 100, fos);
            } finally {
                if (scaled != bitmap) scaled.recycle();
            }
            return out.getAbsolutePath();
        } catch (Throwable t) {
            OxLog.w("OxAvatar", "存头像失败", t);
            return null;
        }
    }

    /** 删掉某个 agent 的头像文件。 */
    public static void delete(@NonNull Context ctx, @NonNull String name) {
        try {
            File f = new File(new File(ctx.getFilesDir(), "oxavatars"),
                    safeName(name) + ".png");
            if (f.exists()) f.delete();
        } catch (Throwable t) {
            OxLog.ignorable("OxAvatar", "删头像失败", t);
        }
    }

    /** 等比缩到不超过 maxSide。已经够小就原样返回。 */
    @NonNull
    private static Bitmap scaleDown(@NonNull Bitmap src, int maxSide) {
        int w = src.getWidth();
        int h = src.getHeight();
        int longer = Math.max(w, h);
        if (longer <= maxSide) return src;
        float ratio = (float) maxSide / longer;
        int nw = Math.max(1, Math.round(w * ratio));
        int nh = Math.max(1, Math.round(h * ratio));
        Bitmap out = Bitmap.createScaledBitmap(src, nw, nh, true);
        return out == null ? src : out;
    }

    /**
     * 圆形裁切。
     *
     * <p>取中心正方形再套圆——头像框是圆的，方图直接贴上去会露出四角。
     */
    @NonNull
    private static Bitmap circle(@NonNull Bitmap src) {
        int w = src.getWidth();
        int h = src.getHeight();
        int side = Math.min(w, h);
        int left = (w - side) / 2;
        int top = (h - side) / 2;
        Bitmap out = Bitmap.createBitmap(side, side, Bitmap.Config.ARGB_8888);
        Canvas c = new Canvas(out);
        Paint p = new Paint(Paint.ANTI_ALIAS_FLAG);
        p.setFilterBitmap(true);
        // 先把中心方形画到整张画布上
        c.drawBitmap(src, new Rect(left, top, left + side, top + side),
                new RectF(0, 0, side, side), p);
        // 再用 DST_IN 把方形裁成圆
        Paint mask = new Paint(Paint.ANTI_ALIAS_FLAG);
        mask.setXfermode(new android.graphics.PorterDuffXfermode(
                android.graphics.PorterDuff.Mode.DST_IN));
        c.drawCircle(side / 2f, side / 2f, side / 2f, mask);
        if (out != src) src.recycle();
        return out;
    }

    /** 文件名安全化。 */
    @NonNull
    private static String safeName(@NonNull String name) {
        StringBuilder sb = new StringBuilder();
        for (int i = 0; i < name.length() && sb.length() < 64; i++) {
            char ch = name.charAt(i);
            if ((ch >= 'a' && ch <= 'z') || (ch >= 'A' && ch <= 'Z')
                    || (ch >= '0' && ch <= '9') || ch == '-' || ch == '_') {
                sb.append(ch);
            } else {
                sb.append('_');
            }
        }
        return sb.length() == 0 ? "default" : sb.toString();
    }
}
