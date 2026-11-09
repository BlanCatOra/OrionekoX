package org.telegram.ox.ui.shell;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.os.SystemClock;
import android.view.View;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

/**
 * 壁纸/照片切换的触点墨水扩散（LB08）。
 *
 * <p>与 {@link OxInkSpreadView} 的区别：这里管的是「切换流程」——触点位置、
 * 连续重选的接续、解码失败的回退。扩散本身复用同一套画法。
 *
 * <p>快速重选：新的一次切换直接接管当前扩散，不叠加成一片糊。
 * 解码失败：{@link #fail()} 立即回到上一张，不留空白。
 */
public final class OxInkSwitchView extends View {

    private static final long FRAME_MS = 33;
    private static final long SPREAD_MS = 620;

    private final Paint ink = new Paint(Paint.ANTI_ALIAS_FLAG);
    private float cx = -1, cy = -1;
    private long start;
    private long lastFrame;
    private boolean running;
    private boolean failed;

    public OxInkSwitchView(@NonNull Context context) {
        super(context);
        ink.setColor(0x66C8EF6A);
        setLayerType(LAYER_TYPE_SOFTWARE, null);
    }

    public void setRunning(boolean on) {
        if (running == on) return;
        running = on;
        if (!on) invalidate();
    }

    /**
     * 开始一次切换。
     *
     * <p>连续调用直接接管：旧的扩散被新的覆盖，不叠加。
     */
    public void begin(float x, float y) {
        cx = x;
        cy = y;
        start = SystemClock.uptimeMillis();
        lastFrame = 0;
        failed = false;
        postInvalidateOnAnimation();
    }

    /**
     * 解码失败。
     *
     * <p>立即结束扩散并标记失败——调用方据此回退到上一张，不留空白。
     */
    public void fail() {
        failed = true;
        start = 0;
        cx = -1;
        invalidate();
    }

    /** 是否处于失败状态。 */
    public boolean failed() {
        return failed;
    }

    @Override
    protected void onDraw(@NonNull Canvas canvas) {
        super.onDraw(canvas);
        if (!OxEffect.shouldDraw("ink_spread", isShown() && running)) return;
        if (cx < 0 || start == 0) return;

        long now = SystemClock.uptimeMillis();
        if (lastFrame != 0 && now - lastFrame < FRAME_MS) {
            postInvalidateOnAnimation();
            return;
        }
        lastFrame = now;

        float t = (now - start) / (float) SPREAD_MS;
        if (t > 1f) {
            start = 0;
            cx = -1;
            return;
        }
        float radius = t * Math.max(getWidth(), getHeight()) * 0.75f;
        ink.setAlpha((int) (102 * (1f - t)));
        canvas.drawCircle(cx, cy, radius, ink);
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
        try { setRunning(false); } catch (Throwable ignored) { }
        invalidate();
    }
}
