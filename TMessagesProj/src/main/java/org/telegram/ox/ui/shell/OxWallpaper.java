package org.telegram.ox.ui.shell;

import org.telegram.ox.OxRuntime;

import android.content.Context;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.graphics.drawable.BitmapDrawable;
import android.graphics.drawable.Drawable;
import android.view.View;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.telegram.ox.OxLog;

import java.io.InputStream;

/**
 * 壁纸。
 *
 * <p>为什么需要：Liquid Glass 的前提是底下有东西可透。
 * 纯色背景下玻璃效果出不来 —— 这是 webui 和抖音参考里
 * 反复确认过的一条（@Vyre 的液态玻璃必须配壁纸）。
 *
 * <p>当前内置一张「忧郁雨天」，打包在 {@code assets/oxwall/rain.webp}。
 * 841×1870，对应 411×914 视口，2 倍图。
 *
 * <p>用法：给页面根 View 调 {@link #apply}，它会设成背景并处理缩放。
 */
public final class OxWallpaper {

    /** 内置壁纸。 */
    public enum Builtin {
        /** 忧郁雨天。 */
        RAIN("oxwall/rain.webp"),
        SNOW_LIGHT("oxwall/snow-light.jpg"),
        SNOW_CRYSTAL("oxwall/snow-crystal.jpg"),
        SNOW_NIGHT("oxwall/snow-night.jpg"),
        SNOW_DRIFT("oxwall/snow-drift.jpg"),
        /** 无壁纸，纯色。 */
        NONE(null);

        @Nullable public final String asset;

        Builtin(@Nullable String asset) {
            this.asset = asset;
        }
    }

    /** 缓存。壁纸是大图，不重复解码。 */
    @Nullable private static Bitmap sCache;
    @Nullable private static String sCachedFor;
    private static final android.util.LruCache<String, Bitmap> renderedCache =
            new android.util.LruCache<String, Bitmap>(16 * 1024) {
                @Override protected int sizeOf(String key, Bitmap value) {
                    return Math.max(1, value.getAllocationByteCount() / 1024);
                }
            };

    private OxWallpaper() {
    }

    /** Cached background-only texture. No foreground text is rasterized or blurred. */
    @Nullable public static Bitmap rendered(Context context, boolean dark, float blurDp,
                                           int width, int height) {
        Bitmap source = selected(context);
        if (source == null || width <= 0 || height <= 0) return null;
        float scale = Math.max((float) width / source.getWidth(),
                (float) height / source.getHeight()) * 1.07f;
        float radius = blurDp * context.getResources().getDisplayMetrics().density / scale;
        String key = sCachedFor + "/" + dark + "/" + Math.round(radius * 10);
        Bitmap cached = renderedCache.get(key);
        if (cached != null) return cached;
        float bounded = Math.min(1f, Math.min(1080f / source.getWidth(), 2400f / source.getHeight()));
        float downsample = blurDp > 0 ? bounded * .25f : bounded;
        Bitmap out = Bitmap.createBitmap(Math.max(1, Math.round(source.getWidth() * downsample)),
                Math.max(1, Math.round(source.getHeight() * downsample)), Bitmap.Config.ARGB_8888);
        android.graphics.Canvas canvas = new android.graphics.Canvas(out);
        android.graphics.Paint p = new android.graphics.Paint(android.graphics.Paint.FILTER_BITMAP_FLAG);
        if (dark) {
            android.graphics.ColorMatrix saturation = new android.graphics.ColorMatrix();
            saturation.setSaturation(.68f);
            android.graphics.ColorMatrix brightness = new android.graphics.ColorMatrix(new float[]{
                    .4f,0,0,0,0, 0,.4f,0,0,0, 0,0,.4f,0,0, 0,0,0,1,0});
            brightness.postConcat(saturation);
            p.setColorFilter(new android.graphics.ColorMatrixColorFilter(brightness));
        }
        canvas.drawBitmap(source, null, new android.graphics.Rect(0, 0, out.getWidth(), out.getHeight()), p);
        if (blurDp > 0) {
            // Stack blur's triangular kernel has sigma approximately radius / sqrt(6).
            OxRuntime.stackBlur(out,
                    Math.max(1, Math.round(radius * downsample * 2.45f)));
        }
        renderedCache.put(key, out);
        return out;
    }

    /**
     * 给一个 View 设壁纸背景。
     *
     * @param view    目标，通常是页面根容器
     * @param builtin 哪张
     * @param dim     调暗系数，0–1。1 = 原样，0.4 = 压到 40%
     * @return 成功返回 true
     */
    public static boolean apply(@NonNull View view, @NonNull Builtin builtin, float dim) {
        if (builtin == Builtin.NONE) {
            view.setBackground(null);
            return false;
        }
        Bitmap bmp = load(view.getContext(), builtin);
        if (bmp == null) {
            view.setBackground(null);
            return false;
        }
        // 调暗按 webui 的 brightness 公式做，不是叠黑色。
        //
        // webui 深色下是 filter: brightness(.4) saturate(.68)，
        // 直接把像素乘 0.4 并把饱和度降到 68%。
        // 之前用「叠半透明黑」，算出来的像素比 webui 暗一档
        // （实测 y880 区域 #0F1211 vs webui #404345）。
        Bitmap shaded = (dim < 0.99f) ? shade(bmp, dim) : bmp;
        BitmapDrawable d = new BitmapDrawable(view.getResources(), shaded);
        d.setGravity(android.view.Gravity.FILL);
        view.setBackground(d);
        return true;
    }

    /**
     * 按 brightness / saturate 调暗一张位图。
     *
     * @param src  源图
     * @param dim  brightness 系数，0–1
     * @return 新位图，失败返回原图
     */
    @NonNull
    private static Bitmap shade(@NonNull Bitmap src, float dim) {
        try {
            int w = src.getWidth();
            int h = src.getHeight();
            Bitmap out = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888);
            int[] px = new int[w * h];
            src.getPixels(px, 0, w, 0, 0, w, h);
            // webui: brightness(.4) saturate(.68)
            final float sat = 0.68f;
            for (int i = 0; i < px.length; i++) {
                int c = px[i];
                int r = (int) (((c >> 16) & 0xFF) * dim);
                int g = (int) (((c >> 8) & 0xFF) * dim);
                int b = (int) ((c & 0xFF) * dim);
                // 饱和度：向亮度靠拢
                int lum = (r * 2126 + g * 7152 + b * 722) / 10000;
                r = (int) (lum + (r - lum) * sat);
                g = (int) (lum + (g - lum) * sat);
                b = (int) (lum + (b - lum) * sat);
                px[i] = 0xFF000000
                        | (Math.min(255, Math.max(0, r)) << 16)
                        | (Math.min(255, Math.max(0, g)) << 8)
                        | Math.min(255, Math.max(0, b));
            }
            out.setPixels(px, 0, w, 0, 0, w, h);
            return out;
        } catch (Throwable t) {
            OxLog.ignorable("OxWallpaper", "调暗失败，用原图", t);
            return src;
        }
    }

    /**
     * 解码壁纸，带缓存。
     *
     * @return null 表示读不到
     */
    @Nullable
    public static Bitmap load(@NonNull Context ctx, @NonNull Builtin builtin) {
        if (builtin == Builtin.NONE) return null;
        return decode(ctx, builtin.name().toLowerCase(java.util.Locale.ROOT), builtin.asset);
    }

    public static String selectedId() { return org.telegram.ox.OxMode.getWallpaperId(); }

    public static String selectedName() {
        switch (selectedId()) {
            case "snow_light": return "霜蓝";
            case "snow_crystal": return "冰晶";
            case "snow_night": return "雪夜";
            case "snow_drift": return "流雪";
            case "custom": return "自选图片";
            default: return "雨天";
        }
    }

    public static void select(String id) {
        org.telegram.ox.OxMode.setWallpaperId(id);
        invalidate();
    }

    @Nullable public static Bitmap selected(Context ctx) {
        String id = selectedId();
        if ("custom".equals(id)) {
            java.io.File file = new java.io.File(ctx.getFilesDir(), "ox-wallpaper.jpg");
            Bitmap custom = decode(ctx, "custom/" + file.lastModified(), null);
            if (custom != null) return custom;
        }
        Builtin builtin;
        try { builtin = Builtin.valueOf(id.toUpperCase(java.util.Locale.ROOT)); }
        catch (IllegalArgumentException e) { builtin = Builtin.RAIN; }
        return load(ctx, builtin);
    }

    @Nullable private static synchronized Bitmap decode(Context ctx, String key, String asset) {
        if (sCache != null && key.equals(sCachedFor)) return sCache;
        try {
            BitmapFactory.Options bounds = new BitmapFactory.Options();
            bounds.inJustDecodeBounds = true;
            try (InputStream in = open(ctx, asset)) { BitmapFactory.decodeStream(in, null, bounds); }
            BitmapFactory.Options options = new BitmapFactory.Options();
            options.inSampleSize = sampleSize(bounds.outWidth, bounds.outHeight, 3200);
            Bitmap bmp;
            try (InputStream in = open(ctx, asset)) { bmp = BitmapFactory.decodeStream(in, null, options); }
            if (bmp != null) { sCache = bmp; sCachedFor = key; }
            return bmp;
        } catch (Exception | OutOfMemoryError e) {
            OxLog.w("OxWallpaper", "背景图读取失败", e);
            return null;
        }
    }

    private static InputStream open(Context ctx, String asset) throws java.io.IOException {
        return asset == null ? new java.io.FileInputStream(new java.io.File(ctx.getFilesDir(), "ox-wallpaper.jpg"))
                : ctx.getAssets().open(asset);
    }

    public static int sampleSize(int width, int height, int maximum) {
        int sample = 1;
        while (Math.max(width, height) / sample > maximum) sample *= 2;
        return sample;
    }

    /** Decode off the UI thread, normalize EXIF, and atomically own the imported bytes. */
    public static void importImage(Context ctx, android.net.Uri uri) throws java.io.IOException {
        java.io.File staged = java.io.File.createTempFile("ox-wallpaper-", ".img", ctx.getCacheDir());
        Bitmap bitmap = null;
        try {
            try (InputStream input = ctx.getContentResolver().openInputStream(uri);
                 java.io.OutputStream output = new java.io.FileOutputStream(staged)) {
                if (input == null) throw new java.io.IOException("无法读取图片");
                byte[] buffer = new byte[32768]; int read; long total = 0;
                while ((read = input.read(buffer)) != -1) {
                    total += read;
                    if (total > 48L * 1024 * 1024) throw new java.io.IOException("图片超过 48 MB，请选择较小的图片");
                    output.write(buffer, 0, read);
                }
            }
            BitmapFactory.Options bounds = new BitmapFactory.Options(); bounds.inJustDecodeBounds = true;
            BitmapFactory.decodeFile(staged.getPath(), bounds);
            if (bounds.outWidth <= 0 || bounds.outHeight <= 0) throw new java.io.IOException("这个文件不是可读取的图片");
            BitmapFactory.Options options = new BitmapFactory.Options();
            options.inSampleSize = sampleSize(bounds.outWidth, bounds.outHeight, 2560);
            bitmap = BitmapFactory.decodeFile(staged.getPath(), options);
            if (bitmap == null) throw new java.io.IOException("图片解码失败");
            android.graphics.Matrix transform = new android.graphics.Matrix();
            int orientation = 1;
            try {
                orientation = new android.media.ExifInterface(staged.getPath()).getAttributeInt(
                        android.media.ExifInterface.TAG_ORIENTATION, 1);
            } catch (java.io.IOException ignored) { /* Non-EXIF image format. */ }
            switch (orientation) {
                case 2: transform.setScale(-1, 1); break;
                case 3: transform.setRotate(180); break;
                case 4: transform.setScale(1, -1); break;
                case 5: transform.setRotate(90); transform.postScale(-1, 1); break;
                case 6: transform.setRotate(90); break;
                case 7: transform.setRotate(270); transform.postScale(-1, 1); break;
                case 8: transform.setRotate(270); break;
            }
            if (!transform.isIdentity()) {
                Bitmap rotated = Bitmap.createBitmap(bitmap, 0, 0, bitmap.getWidth(), bitmap.getHeight(), transform, true);
                if (rotated != bitmap) { bitmap.recycle(); bitmap = rotated; }
            }
            android.util.AtomicFile target = new android.util.AtomicFile(new java.io.File(ctx.getFilesDir(), "ox-wallpaper.jpg"));
            java.io.FileOutputStream stream = null;
            try {
                stream = target.startWrite();
                if (!bitmap.compress(Bitmap.CompressFormat.JPEG, 94, stream)) throw new java.io.IOException("图片保存失败");
                target.finishWrite(stream);
            } catch (Exception e) {
                if (stream != null) target.failWrite(stream);
                throw new java.io.IOException("图片保存失败，已保留原背景", e);
            }
            select("custom");
        } catch (OutOfMemoryError e) {
            throw new java.io.IOException("图片过大，请换一张较小的图片", e);
        } finally {
            staged.delete();
            if (bitmap != null) bitmap.recycle();
        }
    }

    /**
     * 壁纸中部的平均色。
     *
     * <p>给对比度计算用：材质是半透明的，实际底色是卡片色和壁纸色的混合，
     * 算文字色时得知道底下是什么颜色。
     *
     * <p>取中部 1/3 区域采样，避开顶部和底部的极端明暗。
     *
     * @return ARGB，读不到返回中灰
     */
    public static int sampleMid() {
        Bitmap bmp = sCache;
        if (bmp == null) return 0xFF7A8B96;
        try {
            int x0 = bmp.getWidth() / 3;
            int x1 = bmp.getWidth() * 2 / 3;
            int y0 = bmp.getHeight() / 3;
            int y1 = bmp.getHeight() * 2 / 3;
            long r = 0, g = 0, b = 0;
            int n = 0;
            // 每 8 像素采一个点，够用且快
            for (int y = y0; y < y1; y += 8) {
                for (int x = x0; x < x1; x += 8) {
                    int c = bmp.getPixel(x, y);
                    r += (c >> 16) & 0xFF;
                    g += (c >> 8) & 0xFF;
                    b += c & 0xFF;
                    n++;
                }
            }
            if (n == 0) return 0xFF7A8B96;
            return 0xFF000000
                    | ((int) (r / n) << 16)
                    | ((int) (g / n) << 8)
                    | (int) (b / n);
        } catch (Throwable t) {
            OxLog.ignorable("OxWallpaper", "壁纸采样失败", t);
            return 0xFF7A8B96;
        }
    }

    /**
     * 壁纸中部的<b>最亮</b>区域色。
     *
     * <p>给对比度计算用。为什么不用平均值：壁纸明暗不均，
     * 平均值会让亮区上的卡片文字对比不够（实测右侧三张卡文字偏淡）。
     * 按最亮算，保证最坏情况下也够。
     *
     * @return ARGB，读不到返回浅灰
     */
    /**
     * 按归一化坐标采样壁纸颜色。
     *
     * <p>B02 要求「对照同一壁纸、同一材质设置检查四种卡片尺寸，定位并消除
     * 1×2 异常偏色」。
     *
     * <p>原来所有卡片都用 {@link #sampleBright()}——壁纸中央 50% 区域里
     * 最亮的那个像素。壁纸明暗不均时，左侧的卡片（比如改成 1×2 的记忆卡）
     * 实际背景比那个最亮值暗得多，算出来的卡片底色就偏亮，视觉上卡片
     * 比背景还暗，看起来像「偏色」。
     *
     * <p>这里按卡片在屏幕上的实际位置取一小块区域的平均色，卡片色跟它
     * 混合才是它真正叠在什么上面。
     *
     * @param fx 横向位置，0 = 最左，1 = 最右
     * @param fy 纵向位置，0 = 最上，1 = 最下
     */
    public static int sampleAt(float fx, float fy) {
        Bitmap bmp = sCache;
        if (bmp == null) return 0xFFB0B8B4;
        try {
            int w = bmp.getWidth();
            int h = bmp.getHeight();
            // 取卡片中心附近 1/8 宽高的区域，避开边缘
            int cx = Math.round(Math.max(0f, Math.min(1f, fx)) * w);
            int cy = Math.round(Math.max(0f, Math.min(1f, fy)) * h);
            int rw = Math.max(1, w / 8);
            int rh = Math.max(1, h / 8);
            int x0 = Math.max(0, cx - rw / 2);
            int x1 = Math.min(w, cx + rw / 2);
            int y0 = Math.max(0, cy - rh / 2);
            int y1 = Math.min(h, cy + rh / 2);
            long sr = 0, sg = 0, sb = 0;
            int n = 0;
            for (int y = y0; y < y1; y += 3) {
                for (int x = x0; x < x1; x += 3) {
                    int c = bmp.getPixel(x, y);
                    sr += (c >> 16) & 0xFF;
                    sg += (c >> 8) & 0xFF;
                    sb += c & 0xFF;
                    n++;
                }
            }
            if (n == 0) return sampleBright();
            return 0xFF000000
                    | ((int) (sr / n) << 16)
                    | ((int) (sg / n) << 8)
                    | (int) (sb / n);
        } catch (Throwable t) {
            org.telegram.ox.OxLog.ignorable("OxWallpaper", "按位置采样失败", t);
            return sampleBright();
        }
    }

    public static int sampleBright() {
        Bitmap bmp = sCache;
        if (bmp == null) return 0xFFB0B8B4;
        try {
            int x0 = bmp.getWidth() / 4;
            int x1 = bmp.getWidth() * 3 / 4;
            int y0 = bmp.getHeight() / 4;
            int y1 = bmp.getHeight() * 3 / 4;
            int bestLum = -1;
            int bestColor = 0xFFB0B8B4;
            for (int y = y0; y < y1; y += 12) {
                for (int x = x0; x < x1; x += 12) {
                    int c = bmp.getPixel(x, y);
                    int r = (c >> 16) & 0xFF;
                    int g = (c >> 8) & 0xFF;
                    int b = c & 0xFF;
                    // 近似亮度
                    int lum = (r * 2126 + g * 7152 + b * 722) / 10000;
                    if (lum > bestLum) {
                        bestLum = lum;
                        bestColor = c;
                    }
                }
            }
            return bestColor;
        } catch (Throwable t) {
            OxLog.ignorable("OxWallpaper", "壁纸亮区采样失败", t);
            return 0xFFB0B8B4;
        }
    }

    /** 清缓存。换壁纸时调。 */
    public static void invalidate() {
        renderedCache.evictAll();
        sCache = null;
        sCachedFor = null;
    }

    /** 当前壁纸是否可用。 */
    public static boolean available(@NonNull Context ctx, @NonNull Builtin builtin) {
        return load(ctx, builtin) != null;
    }
}
