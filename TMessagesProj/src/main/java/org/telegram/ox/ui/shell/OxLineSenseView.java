package org.telegram.ox.ui.shell;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.graphics.Path;
import android.os.SystemClock;
import android.view.View;

import androidx.annotation.NonNull;

/**
 * Ox 图标的线条感应（LB39）。
 *
 * <p>静态时是一条细线轮廓；触摸时线条从触点向两端亮起。这是自有标记，
 * 不涉及任何外部品牌。
 *
 * <p>不逐帧常驻：只有触摸后的 600ms 内重绘，之后回到静态。
 */
public final class OxLineSenseView extends View {

    private static final long FRAME_MS = 33;
    private static final long SENSE_MS = 600;

    private final Paint line = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Paint glow = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Path path = new Path();
    private long touchAt;
    private long lastFrame;
    private boolean running;

    public OxLineSenseView(@NonNull Context context) {
        super(context);
        line.setColor(0xFFC8EF6A);
        line.setStyle(Paint.Style.STROKE);
        line.setStrokeWidth(2f * getResources().getDisplayMetrics().density);
        line.setStrokeCap(Paint.Cap.ROUND);
        glow.setColor(0x66C8EF6A);
        glow.setStyle(Paint.Style.STROKE);
        glow.setStrokeWidth(5f * getResources().getDisplayMetrics().density);
        glow.setStrokeCap(Paint.Cap.ROUND);
        setLayerType(LAYER_TYPE_SOFTWARE, null);
    }

    public void setRunning(boolean on) {
        if (running == on) return;
        running = on;
        if (!on) invalidate();
    }

    /** 触摸感应：线条亮起 600ms。 */
    public void sense() {
        touchAt = SystemClock.uptimeMillis();
        lastFrame = 0;
        postInvalidateOnAnimation();
    }

    @Override
    protected void onDraw(@NonNull Canvas canvas) {
        super.onDraw(canvas);
        if (!OxEffect.shouldDraw("ox_line", isShown() && running)) return;

        long now = SystemClock.uptimeMillis();
        if (lastFrame != 0 && now - lastFrame < FRAME_MS) {
            postInvalidateOnAnimation();
            return;
        }
        lastFrame = now;

        float w = getWidth(), h = getHeight();
        // 一个简化的 Ox 角形：两条折线，像一对耳朵。
        path.reset();
        path.moveTo(w * 0.18f, h * 0.78f);
        path.lineTo(w * 0.36f, h * 0.24f);
        path.lineTo(w * 0.5f, h * 0.56f);
        path.lineTo(w * 0.64f, h * 0.24f);
        path.lineTo(w * 0.82f, h * 0.78f);

        float t = touchAt == 0 ? 1f : Math.min(1f, (now - touchAt) / (float) SENSE_MS);
        if (t < 1f) {
            // 感应中：先画一层光晕，再画主线。
            glow.setAlpha((int) (102 * (1f - t)));
            canvas.drawPath(path, glow);
            postInvalidateOnAnimation();
        } else {
            touchAt = 0;
        }
        canvas.drawPath(path, line);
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
