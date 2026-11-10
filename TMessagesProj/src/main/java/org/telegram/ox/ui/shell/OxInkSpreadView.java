package org.telegram.ox.ui.shell;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.os.SystemClock;
import android.view.View;

import androidx.annotation.NonNull;

/**
 * 触点墨水扩散（LB08）。
 *
 * <p>壁纸/照片切换时从触点扩散一圈墨。快速重选时新的一圈接续旧的，
 * 不叠加成一片糊。解码失败由调用方回退，本类不参与。
 */
public final class OxInkSpreadView extends View {

    private static final long FRAME_MS = 33;
    private static final long SPREAD_MS = 620;

    private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private float cx = -1, cy = -1;
    private long start;
    private long lastFrame;
    private boolean running;

    public OxInkSpreadView(@NonNull Context context) {
        super(context);
        paint.setStyle(Paint.Style.FILL);
        paint.setColor(0x66C8EF6A);
        setLayerType(LAYER_TYPE_SOFTWARE, null);
    }

    public void setRunning(boolean on) {
        if (running == on) return;
        running = on;
        if (!on) invalidate();
    }

    /** 从某点扩散。连续调用会接续，不叠加。 */
    public void spreadFrom(float x, float y) {
        cx = x;
        cy = y;
        start = SystemClock.uptimeMillis();
        lastFrame = 0;
        postInvalidateOnAnimation();
    }

    @Override
    protected void onDraw(@NonNull Canvas canvas) {
        super.onDraw(canvas);
        if (!OxEffect.shouldDraw("ink_spread", isShown() && running)) return;
        if (cx < 0) return;

        long now = SystemClock.uptimeMillis();
        if (lastFrame != 0 && now - lastFrame < FRAME_MS) {
            postInvalidateOnAnimation();
            return;
        }
        lastFrame = now;

        float t = (now - start) / (float) SPREAD_MS;
        if (t > 1f) {
            cx = -1;
            return;
        }
        float radius = t * Math.max(getWidth(), getHeight()) * 0.75f;
        paint.setAlpha((int) (102 * (1f - t)));
        canvas.drawCircle(cx, cy, radius, paint);
        postInvalidateOnAnimation();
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
        // X-08：原来 catch (Throwable ignored) 把异常全吞了，出错看不到。
        // setRunning 只是改字段 + invalidate，正常不会抛；真抛了说明状态
        // 已经坏了，必须留痕。
        try {
            setRunning(false);
        } catch (Throwable failure) {
            org.telegram.ox.OxLog.e("OxInk", "stopLoop failed", failure);
        }
        invalidate();
    }
}
