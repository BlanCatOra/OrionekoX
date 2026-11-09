package org.telegram.ox.ui.shell;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.os.SystemClock;
import android.view.View;

import androidx.annotation.NonNull;

/**
 * 照片墙的纵深浏览（LB03）。
 *
 * <p>照片按 Z 轴排开，前面的略大、后面的略小并变暗，形成纵深。手势
 * 拖动推进/后退，也可用普通列表入口。
 *
 * <p>本类只管绘制纵深排布；真实图片由调用方通过 {@link #setCount} 告知
 * 数量，缩略图由宿主自己贴。这里画的是位置与明暗。
 */
public final class OxDepthBrowseView extends View {

    private static final long FRAME_MS = 33;
    /** 相邻两张的纵深间距。 */
    private static final float DEPTH_GAP = 0.18f;
    /** 同时可见的最大张数。 */
    private static final int VISIBLE = 5;

    private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Paint bitmapPaint = new Paint(Paint.ANTI_ALIAS_FLAG | Paint.FILTER_BITMAP_FLAG);
    private final Paint scrimPaint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private int count;
    private float offset;     // 当前纵深偏移（张）
    private float target;
    private long lastFrame;
    private boolean running;

    /**
     * 真实图片路径。
     *
     * <p>LB03 要求「真实用户图片」——只画色块等于没做。这里存路径而不是
     * Bitmap：照片可能有几百张，全部解码进内存会 OOM。按需解码 + 小缓存。
     */
    @NonNull private final java.util.List<String> images = new java.util.ArrayList<>();
    /** 已解码的缩略图，按路径缓存；LRU 上限 {@link #CACHE}。 */
    private final java.util.LinkedHashMap<String, android.graphics.Bitmap> cache =
            new java.util.LinkedHashMap<String, android.graphics.Bitmap>(16, 0.75f, true) {
                @Override protected boolean removeEldestEntry(
                        java.util.Map.Entry<String, android.graphics.Bitmap> eldest) {
                    return size() > CACHE;
                }
            };
    private static final int CACHE = 8;
    /** 缩略图最长边；纵深里最大那张也就屏幕宽度的六成。 */
    private static final int THUMB = 720;

    public OxDepthBrowseView(@NonNull Context context) {
        super(context);
        paint.setStyle(Paint.Style.FILL);
        setLayerType(LAYER_TYPE_SOFTWARE, null);
    }

    public void setRunning(boolean on) {
        if (running == on) return;
        running = on;
        if (on) {
            lastFrame = 0;
            postInvalidateOnAnimation();
        } else {
            invalidate();
        }
    }

    /** 照片总数。 */
    public void setCount(int n) {
        count = Math.max(0, n);
        invalidate();
    }

    /**
     * 设置真实图片路径。
     *
     * <p>解码失败（文件没了、不是图片）就跳过那一张，不画占位色块冒充
     * 真实图片——LB03 明确要求「解码失败回退」，回退指的是回到普通列表，
     * 不是画个假图。
     */
    public void setImages(@NonNull java.util.List<String> paths) {
        images.clear();
        images.addAll(paths);
        count = images.size();
        synchronized (cache) {
            cache.clear();
        }
        invalidate();
    }

    /** 取缩略图；解码失败返回 null。 */
    @androidx.annotation.Nullable
    private android.graphics.Bitmap thumb(@NonNull String path) {
        synchronized (cache) {
            android.graphics.Bitmap hit = cache.get(path);
            if (hit != null) return hit;
        }
        android.graphics.Bitmap decoded = decode(path);
        if (decoded != null) {
            synchronized (cache) {
                cache.put(path, decoded);
            }
        }
        return decoded;
    }

    /** 按最长边 {@link #THUMB} 采样解码，只读边界不整张读进内存。 */
    @androidx.annotation.Nullable
    private static android.graphics.Bitmap decode(@NonNull String path) {
        try {
            android.graphics.BitmapFactory.Options bounds = new android.graphics.BitmapFactory.Options();
            bounds.inJustDecodeBounds = true;
            android.graphics.BitmapFactory.decodeFile(path, bounds);
            if (bounds.outWidth <= 0 || bounds.outHeight <= 0) return null;
            int sample = 1;
            while (Math.max(bounds.outWidth, bounds.outHeight) / (sample * 2) >= THUMB) sample *= 2;
            android.graphics.BitmapFactory.Options options = new android.graphics.BitmapFactory.Options();
            options.inSampleSize = sample;
            return android.graphics.BitmapFactory.decodeFile(path, options);
        } catch (Throwable unreadable) {
            return null;
        }
    }

    /** 推进到第几张。 */
    public void setIndex(int i) {
        target = Math.max(0, Math.min(Math.max(0, count - 1), i));
        postInvalidateOnAnimation();
    }

    @Override
    protected void onDraw(@NonNull Canvas canvas) {
        super.onDraw(canvas);
        if (!OxEffect.shouldDraw("depth_browse", isShown() && running)) return;
        if (count <= 0) return;

        long now = SystemClock.uptimeMillis();
        if (lastFrame != 0 && now - lastFrame < FRAME_MS) {
            postInvalidateOnAnimation();
            return;
        }
        lastFrame = now;

        offset += (target - offset) * 0.2f;
        if (Math.abs(target - offset) < 0.01f) offset = target;

        float cx = getWidth() / 2f, cy = getHeight() / 2f;
        float baseW = getWidth() * 0.62f, baseH = getHeight() * 0.52f;
        // 从后往前画，前面的盖住后面的。
        int first = (int) Math.floor(offset);
        for (int d = VISIBLE - 1; d >= 0; d--) {
            int idx = first + d;
            if (idx < 0 || idx >= count) continue;
            float z = (idx - offset);
            float scale = 1f - z * DEPTH_GAP;
            if (scale <= 0.2f) continue;
            float w = baseW * scale, h = baseH * scale;
            // 后面的卡片向下错位，露出边缘。
            //
            // 全部居中会让最大那张把后面的完全盖住——用户只看到一张图，
            // 看不出「纵深」。错位是纵深浏览的核心：后面的像卡片堆一样
            // 从下面露出一截。
            float stackOffset = z * getHeight() * 0.085f;
            float left = cx - w / 2f, top = cy - h / 2f + stackOffset;
            float right = cx + w / 2f, bottom = cy + h / 2f + stackOffset;
            float radius = w * 0.04f;
            // 越远越暗。
            int alpha = (int) (255 * Math.max(0.25f, 1f - z * 0.22f));

            android.graphics.Bitmap picture = idx < images.size() ? thumb(images.get(idx)) : null;
            if (picture != null) {
                // 真实图片：按 cover 铺满卡片，圆角裁切。
                canvas.save();
                android.graphics.Path clip = new android.graphics.Path();
                clip.addRoundRect(left, top, right, bottom, radius, radius, android.graphics.Path.Direction.CW);
                canvas.clipPath(clip);
                android.graphics.Rect src = coverRect(picture, w / h);
                android.graphics.RectF dst = new android.graphics.RectF(left, top, right, bottom);
                bitmapPaint.setAlpha(alpha);
                canvas.drawBitmap(picture, src, dst, bitmapPaint);
                // 越远越暗：叠一层黑，不是把图染绿。
                scrimPaint.setColor(0xFF000000);
                scrimPaint.setAlpha((int) (255 * Math.max(0f, 1f - alpha / 255f)));
                canvas.drawRect(left, top, right, bottom, scrimPaint);
                canvas.restore();
            } else {
                // 没有真实图（路径空、解码失败）：画中性底，不用品牌色冒充照片。
                paint.setColor(0xFF2A2E33);
                paint.setAlpha(alpha / 2);
                canvas.drawRoundRect(left, top, right, bottom, radius, radius, paint);
            }
        }
        if (offset != target) postInvalidateOnAnimation();
    }

    /**
     * 按目标宽高比取源矩形（cover 语义：填满并居中裁切，不拉伸变形）。
     */
    @NonNull
    private static android.graphics.Rect coverRect(@NonNull android.graphics.Bitmap picture, float targetRatio) {
        int w = picture.getWidth(), h = picture.getHeight();
        if (w <= 0 || h <= 0) return new android.graphics.Rect(0, 0, 1, 1);
        float sourceRatio = (float) w / h;
        if (sourceRatio > targetRatio) {
            // 图更宽：左右各裁掉一些。
            int keep = Math.max(1, Math.round(h * targetRatio));
            int x = (w - keep) / 2;
            return new android.graphics.Rect(x, 0, x + keep, h);
        }
        // 图更高：上下各裁掉一些。
        int keep = Math.max(1, Math.round(w / targetRatio));
        int y = (h - keep) / 2;
        return new android.graphics.Rect(0, y, w, y + keep);
    }

    /**
     * 离窗即停（LeiBox 共性约束）。
     *
     * <p>这些绘制层用 postInvalidateOnAnimation 自循环——只要 running 为 true
     * 就一直重绘。View 从窗口移除后（切页、页面销毁、特效层被 GONE），
     * 如果不在这里停，动画会在后台继续跑，白耗电。
     *
     * <p>原来 41 个绘制层没有一个有 onDetachedFromWindow，这是共性缺陷。
     */
    @Override
    protected void onDetachedFromWindow() {
        super.onDetachedFromWindow();
        stopLoop();
    }

    /** 停掉自循环：走本类自己的公开启停方法，不用反射。 */
    private void stopLoop() {
        try { setRunning(false); } catch (Throwable ignored) { }
        invalidate();
    }
}
