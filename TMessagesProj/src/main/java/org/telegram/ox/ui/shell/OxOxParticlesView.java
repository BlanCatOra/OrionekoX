package org.telegram.ox.ui.shell;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.os.SystemClock;
import android.view.View;

import androidx.annotation.NonNull;

/**
 * 自有 Ox 标记的可选粒子聚散（LB50）。
 *
 * <p>粒子从四周聚成 Ox 角形，再散开。粒子预算固定 80，触点可扰动。
 * {@link #freeze()} 保持静帧；{@link #release()} 释放数组，离页时调。
 *
 * <p>形态来自固定模板，不随内容变化——这是标记，不是数据可视化。
 */
public final class OxOxParticlesView extends View {

    private static final long FRAME_MS = 33;
    /** 粒子预算。 */
    private static final int BUDGET = 80;
    /** 聚散周期。 */
    private static final long CYCLE_MS = 3600;

    /** Ox 角形轮廓的采样点（归一化坐标）。 */
    private static final float[][] SHAPE = {
            {0.18f, 0.78f}, {0.27f, 0.51f}, {0.36f, 0.24f},
            {0.43f, 0.40f}, {0.50f, 0.56f}, {0.57f, 0.40f},
            {0.64f, 0.24f}, {0.73f, 0.51f}, {0.82f, 0.78f},
    };

    private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private float[] px, py, tx, ty;
    private long lastFrame;
    private boolean running;
    private boolean frozen;
    private float touchX = -1, touchY = -1;

    public OxOxParticlesView(@NonNull Context context) {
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

    /** 静帧：停止推进但保留最后一帧。 */
    public void freeze() {
        frozen = true;
    }

    /** 继续。 */
    public void resume() {
        frozen = false;
        lastFrame = 0;
        postInvalidateOnAnimation();
    }

    /** 触点扰动。负值表示没有触点。 */
    public void setTouch(float x, float y) {
        touchX = x;
        touchY = y;
    }

    /** 释放数组。离页时调，避免持有大数组。 */
    public void release() {
        px = null;
        py = null;
        tx = null;
        ty = null;
        running = false;
        invalidate();
    }

    @Override
    protected void onSizeChanged(int w, int h, int o, int oh) {
        super.onSizeChanged(w, h, o, oh);
        if (px == null) {
            px = new float[BUDGET];
            py = new float[BUDGET];
            tx = new float[BUDGET];
            ty = new float[BUDGET];
            java.util.Random rng = new java.util.Random(0xB0A7L);
            for (int i = 0; i < BUDGET; i++) {
                px[i] = rng.nextFloat() * w;
                py[i] = rng.nextFloat() * h;
            }
        }
        // 目标位置：沿 Ox 角形轮廓均匀分布。
        for (int i = 0; i < BUDGET; i++) {
            float[] p = SHAPE[i % SHAPE.length];
            // 同一采样点上的粒子做小幅抖动，避免完全重叠。
            float jitter = (i / SHAPE.length) * 0.012f;
            tx[i] = (p[0] + jitter) * w;
            ty[i] = (p[1] + jitter) * h;
        }
    }

    @Override
    protected void onDraw(@NonNull Canvas canvas) {
        super.onDraw(canvas);
        // 静帧时不受 shouldDraw 的减动效拦截。
        //
        // shouldDraw 在减动效下返回 false（「不画」），但 LB50 要的是
        // 「静帧」——停住但看得见。两者不冲突：动效关掉的是推进，不是画面。
        // 所以这里用 enabled() 判断开关，减动效只影响是否推进。
        boolean draw = frozen
                ? (isShown() && OxEffect.enabled("ox_particles"))
                : OxEffect.shouldDraw("ox_particles", isShown() && running);
        if (!draw) return;
        if (px == null) return;
        if (frozen) {
            drawAll(canvas);
            return;
        }

        long now = SystemClock.uptimeMillis();
        if (lastFrame != 0 && now - lastFrame < FRAME_MS) {
            postInvalidateOnAnimation();
            return;
        }
        lastFrame = now;

        // 聚散：前半程聚拢，后半程散开。
        float phase = (now % CYCLE_MS) / (float) CYCLE_MS;
        float gather = phase < 0.5f ? phase * 2f : (1f - phase) * 2f;
        float k = 0.02f + gather * 0.06f;
        for (int i = 0; i < BUDGET; i++) {
            px[i] += (tx[i] - px[i]) * k;
            py[i] += (ty[i] - py[i]) * k;
            // 触点扰动：附近粒子被推开。
            if (touchX >= 0) {
                float dx = px[i] - touchX, dy = py[i] - touchY;
                float d2 = dx * dx + dy * dy;
                if (d2 < 10000f && d2 > 1f) {
                    float d = (float) Math.sqrt(d2);
                    px[i] += (dx / d) * 1.2f;
                    py[i] += (dy / d) * 1.2f;
                }
            }
        }
        drawAll(canvas);
        postInvalidateOnAnimation();
    }

    private void drawAll(@NonNull Canvas canvas) {
        paint.setAlpha(200);
        for (int i = 0; i < BUDGET; i++) {
            canvas.drawCircle(px[i], py[i], 1.8f, paint);
        }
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
