package org.telegram.ox.ui.shell;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.os.SystemClock;
import android.view.View;

import androidx.annotation.NonNull;

/**
 * 点阵波纹（LB18 / LB43 的共用绘制层）。
 *
 * <p>网格点阵，从触点向外扩散一圈亮环。只画装饰，不覆盖正文。
 * 帧率上限 30fps，不可见或关闭时立即停。
 */
public final class OxDotRippleView extends View {

    private static final long FRAME_MS = 33;
    private static final float DOT_STEP = 22f;
    private static final float DOT_R = 1.6f;
    /** 一圈波纹走完的时长。 */
    private static final long RIPPLE_MS = 900;

    private final Paint dot = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Paint ring = new Paint(Paint.ANTI_ALIAS_FLAG);
    private long start;
    private float cx = -1, cy = -1;
    private long lastFrame;
    private boolean running;

    public OxDotRippleView(@NonNull Context context) {
        super(context);
        dot.setColor(0x33FFFFFF);
        ring.setColor(0xCC7BD86A);
        ring.setStyle(Paint.Style.STROKE);
        ring.setStrokeWidth(1.5f * getResources().getDisplayMetrics().density);
        setLayerType(LAYER_TYPE_SOFTWARE, null);
    }

    public void setRunning(boolean on) {
        if (running == on) return;
        running = on;
        if (on) {
            start = SystemClock.uptimeMillis();
            lastFrame = 0;
            postInvalidateOnAnimation();
        } else {
            invalidate();
        }
    }

    /** 在某个位置触发一圈波纹。 */
    public void rippleAt(float x, float y) {
        cx = x;
        cy = y;
        start = SystemClock.uptimeMillis();
        postInvalidateOnAnimation();
    }

    @Override
    protected void onDraw(@NonNull Canvas canvas) {
        super.onDraw(canvas);
        if (!OxEffect.shouldDraw("dot_ripple", isShown() && running)) return;

        long now = SystemClock.uptimeMillis();
        if (lastFrame != 0 && now - lastFrame < FRAME_MS) {
            postInvalidateOnAnimation();
            return;
        }
        lastFrame = now;

        int w = getWidth(), h = getHeight();
        for (float y = DOT_STEP; y < h; y += DOT_STEP) {
            for (float x = DOT_STEP; x < w; x += DOT_STEP) {
                canvas.drawCircle(x, y, DOT_R, dot);
            }
        }
        if (cx >= 0) {
            float t = (now - start) / (float) RIPPLE_MS;
            if (t <= 1f) {
                float radius = t * Math.max(w, h) * 0.6f;
                ring.setAlpha((int) (200 * (1f - t)));
                canvas.drawCircle(cx, cy, radius, ring);
                postInvalidateOnAnimation();
            } else {
                cx = -1;
            }
        }
    }
}
