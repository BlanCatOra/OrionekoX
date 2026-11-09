package org.telegram.ox.ui.shell;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.os.SystemClock;
import android.view.View;

import androidx.annotation.NonNull;

/**
 * 皮肤预览的空间环形切换（LB13）。
 *
 * <p>样本排在一个椭圆环上，当前项转到正前方（最大最亮），其余按角度
 * 缩小变暗。{@link #setIndex} 切换，{@link #setRunning} 控制是否逐帧。
 *
 * <p>不做自动旋转：用户手动切换才动，避免「自己转个不停」。
 */
public final class OxSpatialRingView extends View {

    private static final long FRAME_MS = 33;
    /** 转到目标位置的速度。 */
    private static final float EASE = 0.16f;

    private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private int count;
    private int index;
    private float angle;      // 当前旋转角
    private float target;     // 目标旋转角
    private long lastFrame;
    private boolean running;

    public OxSpatialRingView(@NonNull Context context) {
        super(context);
        paint.setColor(0xFFC8EF6A);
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

    /** 样本数量。 */
    public void setCount(int n) {
        count = Math.max(0, n);
        invalidate();
    }

    /** 切到第几个。角度按最短路径转过去。 */
    public void setIndex(int i) {
        if (count == 0) return;
        index = Math.max(0, Math.min(count - 1, i));
        float step = 360f / count;
        float want = -index * step;
        // 走最短路径，不绕远。
        while (want - angle > 180f) want -= 360f;
        while (want - angle < -180f) want += 360f;
        target = want;
        postInvalidateOnAnimation();
    }

    @Override
    protected void onDraw(@NonNull Canvas canvas) {
        super.onDraw(canvas);
        if (!OxEffect.shouldDraw("spatial_ring", isShown() && running)) return;
        if (count <= 0) return;

        long now = SystemClock.uptimeMillis();
        if (lastFrame != 0 && now - lastFrame < FRAME_MS) {
            postInvalidateOnAnimation();
            return;
        }
        lastFrame = now;

        angle += (target - angle) * EASE;
        if (Math.abs(target - angle) < 0.2f) angle = target;

        float cx = getWidth() / 2f, cy = getHeight() / 2f;
        float rx = getWidth() * 0.34f, ry = getHeight() * 0.22f;
        float step = 360f / count;
        for (int i = 0; i < count; i++) {
            double a = Math.toRadians(angle + i * step);
            float x = cx + (float) Math.cos(a) * rx;
            float y = cy + (float) Math.sin(a) * ry;
            // 正前方（sin 最大）最大最亮。
            float front = (float) ((Math.sin(a) + 1f) / 2f);
            float r = 4f + front * 6f;
            paint.setAlpha((int) (90 + front * 165));
            canvas.drawCircle(x, y, r, paint);
        }
        if (angle != target) postInvalidateOnAnimation();
    }
}
