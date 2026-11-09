package org.telegram.ox.ui.shell;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.graphics.Path;
import android.os.SystemClock;
import android.view.View;

import androidx.annotation.NonNull;

/**
 * 液体物体外观样本（LB52）。
 *
 * <p>流场与玻璃层分别控制：流场决定轮廓的起伏，玻璃层决定表面高光。
 * 两者独立开关，关掉流场只剩静态形状。
 *
 * <p>轮廓只用正弦叠加，不做真实流体模拟——这是外观样本，不是物理演示。
 */
public final class OxLiquidObjectView extends View {

    private static final long FRAME_MS = 40;
    /** 轮廓采样点。 */
    private static final int POINTS = 72;

    /** 流场开关。 */
    public boolean flow = true;
    /** 玻璃层开关。 */
    public boolean glass = true;

    private final Paint fill = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Paint shine = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Path path = new Path();
    private long lastFrame;
    private boolean running;

    public OxLiquidObjectView(@NonNull Context context) {
        super(context);
        fill.setColor(0x33C8EF6A);
        shine.setColor(0x44FFFFFF);
        shine.setStyle(Paint.Style.STROKE);
        shine.setStrokeWidth(1.4f * getResources().getDisplayMetrics().density);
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

    @Override
    protected void onDraw(@NonNull Canvas canvas) {
        super.onDraw(canvas);
        if (!OxEffect.shouldDraw("liquid_object", isShown() && running)) return;

        long now = SystemClock.uptimeMillis();
        if (lastFrame != 0 && now - lastFrame < FRAME_MS) {
            postInvalidateOnAnimation();
            return;
        }
        lastFrame = now;

        float cx = getWidth() / 2f, cy = getHeight() / 2f;
        float base = Math.min(getWidth(), getHeight()) * 0.32f;
        float t = now / 1000f;

        path.reset();
        for (int i = 0; i <= POINTS; i++) {
            double a = i * 2 * Math.PI / POINTS;
            float wobble = 0f;
            if (flow) {
                // 两个不同频率的正弦叠加，轮廓不规则但不乱跳。
                wobble = (float) (Math.sin(a * 3 + t * 1.7) * base * 0.06f
                        + Math.sin(a * 5 - t * 2.3) * base * 0.035f);
            }
            float r = base + wobble;
            float x = cx + (float) Math.cos(a) * r;
            float y = cy + (float) Math.sin(a) * r;
            if (i == 0) path.moveTo(x, y); else path.lineTo(x, y);
        }
        path.close();
        canvas.drawPath(path, fill);
        if (glass) {
            canvas.drawPath(path, shine);
        }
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
