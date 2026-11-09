package org.telegram.ox.ui.shell;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.os.SystemClock;
import android.view.View;

import androidx.annotation.NonNull;

/**
 * 连接/安装等待中的轨道点阵（LB36）。
 *
 * <p>三个点沿椭圆轨道绕中心转。只在真实等待状态绘制：{@link #setWaiting}
 * 关掉立即停，离页也停。不伪造进度，只表示「还在等」。
 */
public final class OxOrbitDotsView extends View {

    private static final long FRAME_MS = 40;
    private static final long CYCLE_MS = 1800;
    private static final float DOT_R = 3f;

    private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private long lastFrame;
    private boolean waiting;

    public OxOrbitDotsView(@NonNull Context context) {
        super(context);
        paint.setColor(0xFFC8EF6A);
        setLayerType(LAYER_TYPE_SOFTWARE, null);
    }

    /** 真实等待状态。false 立即停绘。 */
    public void setWaiting(boolean on) {
        if (waiting == on) return;
        waiting = on;
        if (on) {
            lastFrame = 0;
            postInvalidateOnAnimation();
        } else {
            invalidate();
        }
    }

    @Override
    protected void onDraw(@NonNull Canvas canvas) {
        super.onDraw(canvas);
        if (!waiting) return;
        if (!OxEffect.shouldDraw("orbit_dots", isShown())) return;

        long now = SystemClock.uptimeMillis();
        if (lastFrame != 0 && now - lastFrame < FRAME_MS) {
            postInvalidateOnAnimation();
            return;
        }
        lastFrame = now;

        float cx = getWidth() / 2f, cy = getHeight() / 2f;
        float rx = Math.min(getWidth(), getHeight()) * 0.28f;
        float ry = rx * 0.55f;
        float base = (now % CYCLE_MS) / (float) CYCLE_MS * 360f;
        for (int i = 0; i < 3; i++) {
            double angle = Math.toRadians(base + i * 120);
            float x = cx + (float) Math.cos(angle) * rx;
            float y = cy + (float) Math.sin(angle) * ry;
            paint.setAlpha(i == 0 ? 255 : (i == 1 ? 170 : 110));
            canvas.drawCircle(x, y, DOT_R, paint);
        }
        postInvalidateOnAnimation();
    }
}
