package org.telegram.ox.ui.shell;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.os.SystemClock;
import android.view.View;

import androidx.annotation.NonNull;

/**
 * 思考强度的图形复杂度反馈（LB21）。
 *
 * <p>档位由真实后端能力决定（调用方通过 {@link #setLevel} 传入），
 * 本类只把档位映射成图形复杂度：档位越高，节点越多、连线越密。
 *
 * <p>粒子是可选装饰：{@link #setDecorated} 关掉只剩骨架，不影响档位
 * 本身的表达。
 */
public final class OxThinkingShapeView extends View {

    private static final long FRAME_MS = 40;
    /** 最高档位。 */
    public static final int MAX_LEVEL = 5;

    private final Paint node = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Paint edge = new Paint(Paint.ANTI_ALIAS_FLAG);
    private int level = 1;
    private boolean decorated = true;
    private long lastFrame;
    private boolean running;

    public OxThinkingShapeView(@NonNull Context context) {
        super(context);
        node.setColor(0xFFC8EF6A);
        edge.setColor(0x55C8EF6A);
        edge.setStyle(Paint.Style.STROKE);
        edge.setStrokeWidth(1f * getResources().getDisplayMetrics().density);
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
     * 设置档位。
     *
     * <p>只接受 1..{@link #MAX_LEVEL}；越界夹住。档位来自后端真实能力，
     * 本类不自己推断。
     */
    public void setLevel(int l) {
        level = Math.max(1, Math.min(MAX_LEVEL, l));
        invalidate();
    }

    /** 粒子装饰开关。关掉只剩骨架。 */
    public void setDecorated(boolean on) {
        decorated = on;
        invalidate();
    }

    @Override
    protected void onDraw(@NonNull Canvas canvas) {
        super.onDraw(canvas);
        if (!OxEffect.shouldDraw("thinking_shape", isShown() && running)) return;

        long now = SystemClock.uptimeMillis();
        if (lastFrame != 0 && now - lastFrame < FRAME_MS) {
            postInvalidateOnAnimation();
            return;
        }
        lastFrame = now;

        float cx = getWidth() / 2f, cy = getHeight() / 2f;
        float r = Math.min(getWidth(), getHeight()) * 0.3f;
        // 节点数随档位增加：3 → 7。
        int nodes = 3 + (level - 1) * 1;
        float[] xs = new float[nodes], ys = new float[nodes];
        for (int i = 0; i < nodes; i++) {
            double a = i * 2 * Math.PI / nodes - Math.PI / 2;
            xs[i] = cx + (float) Math.cos(a) * r;
            ys[i] = cy + (float) Math.sin(a) * r;
        }
        // 连线：相邻连成环，档位 ≥3 再加对角。
        for (int i = 0; i < nodes; i++) {
            int j = (i + 1) % nodes;
            canvas.drawLine(xs[i], ys[i], xs[j], ys[j], edge);
            if (level >= 3 && nodes > 3) {
                int k = (i + 2) % nodes;
                canvas.drawLine(xs[i], ys[i], xs[k], ys[k], edge);
            }
        }
        // 粒子装饰：沿连线流动的小点。
        if (decorated) {
            float t = (now % 1600) / 1600f;
            for (int i = 0; i < nodes; i++) {
                int j = (i + 1) % nodes;
                float px = xs[i] + (xs[j] - xs[i]) * t;
                float py = ys[i] + (ys[j] - ys[i]) * t;
                node.setAlpha(140);
                canvas.drawCircle(px, py, 1.6f, node);
            }
        }
        // 节点本身。
        node.setAlpha(255);
        for (int i = 0; i < nodes; i++) {
            canvas.drawCircle(xs[i], ys[i], 3f + level * 0.4f, node);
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
