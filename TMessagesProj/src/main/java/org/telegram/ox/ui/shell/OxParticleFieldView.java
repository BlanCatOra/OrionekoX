package org.telegram.ox.ui.shell;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.os.SystemClock;
import android.view.View;

import androidx.annotation.NonNull;

/**
 * 粒子场（LB50 / LB34 / LB21 的共用绘制层）。
 *
 * <p>固定粒子预算：数量由面积算但封顶，避免大屏上粒子数失控。粒子只
 * 做装饰，不覆盖正文。触点吸引/排斥由 {@link #setTouch} 驱动。
 *
 * <p>三种形态通过 {@link #setShape} 切换：散点、聚拢、环形。形态由调用方
 * 按真实事件决定，本类不自己编造阶段。
 */
public final class OxParticleFieldView extends View {

    /** 形态。 */
    public enum Shape { SCATTER, GATHER, RING }

    private static final long FRAME_MS = 33;
    /** 粒子预算上限：超过这个数在低端机上会掉帧。 */
    private static final int MAX_PARTICLES = 120;
    /** 每 10000 平方像素一个粒子。 */
    private static final int AREA_PER_PARTICLE = 10000;

    private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private float[] px, py, vx, vy;
    private int count;
    private long lastFrame;
    private boolean running;
    private Shape shape = Shape.SCATTER;
    private float touchX = -1, touchY = -1;

    public OxParticleFieldView(@NonNull Context context) {
        super(context);
        paint.setColor(0x99C8EF6A);
        setLayerType(LAYER_TYPE_SOFTWARE, null);
    }

    /** 切换形态。 */
    public void setShape(@NonNull Shape s) {
        if (shape == s) return;
        shape = s;
        postInvalidateOnAnimation();
    }

    /** 触点位置，负值表示没有触点。 */
    public void setTouch(float x, float y) {
        touchX = x;
        touchY = y;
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
    protected void onSizeChanged(int w, int h, int o, int oh) {
        super.onSizeChanged(w, h, o, oh);
        int want = Math.max(12, Math.min(MAX_PARTICLES, (w * h) / AREA_PER_PARTICLE));
        if (px == null || px.length != want) {
            px = new float[want];
            py = new float[want];
            vx = new float[want];
            vy = new float[want];
            for (int i = 0; i < want; i++) {
                px[i] = (float) Math.random() * w;
                py[i] = (float) Math.random() * h;
                vx[i] = (float) (Math.random() - 0.5) * 0.6f;
                vy[i] = (float) (Math.random() - 0.5) * 0.6f;
            }
        }
        count = want;
    }

    @Override
    protected void onDraw(@NonNull Canvas canvas) {
        super.onDraw(canvas);
        if (!OxEffect.shouldDraw("ox_particles", isShown() && running)) return;
        if (px == null || count == 0) return;

        long now = SystemClock.uptimeMillis();
        if (lastFrame != 0 && now - lastFrame < FRAME_MS) {
            postInvalidateOnAnimation();
            return;
        }
        lastFrame = now;

        int w = getWidth(), h = getHeight();
        float cx = w / 2f, cy = h / 2f;
        for (int i = 0; i < count; i++) {
            if (shape == Shape.GATHER) {
                // 向中心收拢
                vx[i] += (cx - px[i]) * 0.0016f;
                vy[i] += (cy - py[i]) * 0.0016f;
            } else if (shape == Shape.RING) {
                // 绕中心做圆周
                float dx = px[i] - cx, dy = py[i] - cy;
                float len = (float) Math.sqrt(dx * dx + dy * dy);
                if (len > 1) {
                    vx[i] += (-dy / len) * 0.05f;
                    vy[i] += (dx / len) * 0.05f;
                }
            }
            if (touchX >= 0) {
                float dx = px[i] - touchX, dy = py[i] - touchY;
                float d2 = dx * dx + dy * dy;
                if (d2 < 40000f && d2 > 1f) {
                    float d = (float) Math.sqrt(d2);
                    vx[i] += (dx / d) * 0.12f;
                    vy[i] += (dy / d) * 0.12f;
                }
            }
            // 阻尼，避免越跑越快
            vx[i] *= 0.985f;
            vy[i] *= 0.985f;
            px[i] += vx[i];
            py[i] += vy[i];
            // 出界回绕
            if (px[i] < 0) px[i] += w;
            if (px[i] > w) px[i] -= w;
            if (py[i] < 0) py[i] += h;
            if (py[i] > h) py[i] -= h;
            canvas.drawCircle(px[i], py[i], 1.5f, paint);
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
