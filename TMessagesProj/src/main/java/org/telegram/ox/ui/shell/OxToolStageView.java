package org.telegram.ox.ui.shell;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.os.SystemClock;
import android.view.View;

import androidx.annotation.NonNull;

/**
 * 真实工具阶段的粒子形态切换（LB34）。
 *
 * <p>阶段由真实工具事件驱动：调用中、成功、失败、取消各一种形态。本类
 * 不自己编造思考过程——没有事件就没有形态。
 *
 * <p>四种形态：CALLING 环形收拢、SUCCEEDED 向外散开、FAILED 下坠、
 * CANCELLED 原地淡出。
 */
public final class OxToolStageView extends View {

    /** 工具阶段。 */
    /**
     * L-04：这个枚举是 UI 层的视图状态。根包的 {@link org.telegram.ox.OxToolStage}
     * 是同一组值，由 {@code OxToolStageRules} 产出，UI 层做一次映射。
     */
    public enum Stage { IDLE, CALLING, SUCCEEDED, FAILED, CANCELLED }

    private static final long FRAME_MS = 33;
    private static final int PARTICLES = 24;

    private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final float[] px = new float[PARTICLES];
    private final float[] py = new float[PARTICLES];
    private final float[] vx = new float[PARTICLES];
    private final float[] vy = new float[PARTICLES];
    private Stage stage = Stage.IDLE;
    private long stageAt;
    private long lastFrame;
    private boolean running;

    public OxToolStageView(@NonNull Context context) {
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

    /**
     * 切到某个阶段。
     *
     * <p>只接受真实事件：调用方在工具开始/成功/失败/取消时调，本类不
     * 自己推进阶段。
     */
    public void setStage(@NonNull Stage next) {
        if (stage == next) return;
        stage = next;
        stageAt = SystemClock.uptimeMillis();
        lastFrame = 0;
        postInvalidateOnAnimation();
    }

    @Override
    protected void onSizeChanged(int w, int h, int o, int oh) {
        super.onSizeChanged(w, h, o, oh);
        java.util.Random rng = new java.util.Random(0xBEEF);
        for (int i = 0; i < PARTICLES; i++) {
            px[i] = rng.nextFloat() * w;
            py[i] = rng.nextFloat() * h;
            vx[i] = 0;
            vy[i] = 0;
        }
    }

    @Override
    protected void onDraw(@NonNull Canvas canvas) {
        super.onDraw(canvas);
        // 没有阶段就不画：不伪造思考。
        if (stage == Stage.IDLE) return;
        if (!OxEffect.shouldDraw("tool_particles", isShown() && running)) return;

        long now = SystemClock.uptimeMillis();
        if (lastFrame != 0 && now - lastFrame < FRAME_MS) {
            postInvalidateOnAnimation();
            return;
        }
        lastFrame = now;

        float cx = getWidth() / 2f, cy = getHeight() / 2f;
        float elapsed = (now - stageAt) / 1000f;
        for (int i = 0; i < PARTICLES; i++) {
            switch (stage) {
                case CALLING:
                    // 向中心收拢。
                    vx[i] += (cx - px[i]) * 0.02f;
                    vy[i] += (cy - py[i]) * 0.02f;
                    break;
                case SUCCEEDED:
                    // 从中心向外散开。
                    vx[i] += (px[i] - cx) * 0.03f;
                    vy[i] += (py[i] - cy) * 0.03f;
                    break;
                case FAILED:
                    // 下坠。
                    vy[i] += 0.35f;
                    break;
                case CANCELLED:
                    // 原地淡出，不动。
                    break;
                default:
                    break;
            }
            vx[i] *= 0.96f;
            vy[i] *= 0.96f;
            px[i] += vx[i];
            py[i] += vy[i];
            // 淡出：取消阶段 1.2s 内消失。
            int alpha = 220;
            if (stage == Stage.CANCELLED) {
                alpha = (int) Math.max(0, 220 * (1f - elapsed / 1.2f));
                if (alpha <= 0) continue;
            }
            paint.setAlpha(alpha);
            canvas.drawCircle(px[i], py[i], 2f, paint);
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
