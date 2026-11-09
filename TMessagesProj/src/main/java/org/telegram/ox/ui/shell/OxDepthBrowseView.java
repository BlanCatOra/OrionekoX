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
    private int count;
    private float offset;     // 当前纵深偏移（张）
    private float target;
    private long lastFrame;
    private boolean running;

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
            // 越远越暗。
            int alpha = (int) (255 * Math.max(0.25f, 1f - z * 0.22f));
            paint.setColor((alpha << 24) | 0xC8EF6A);
            paint.setAlpha(alpha / 3);
            canvas.drawRoundRect(cx - w / 2f, cy - h / 2f, cx + w / 2f, cy + h / 2f,
                    w * 0.04f, w * 0.04f, paint);
        }
        if (offset != target) postInvalidateOnAnimation();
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
