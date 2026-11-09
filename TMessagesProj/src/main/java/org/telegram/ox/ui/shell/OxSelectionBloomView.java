package org.telegram.ox.ui.shell;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.graphics.RectF;
import android.os.SystemClock;
import android.view.View;

import androidx.annotation.NonNull;

/**
 * 日记的可选文字选区花朵反馈（LB19）。
 *
 * <p>选区两端各开一朵小花，随选区变化重新定位。原生选区、复制菜单与
 * 拖拽手柄全部保留——本类只是叠在选区之上的装饰，不拦截触摸、不改变
 * 选区行为。
 */
public final class OxSelectionBloomView extends View {

    private static final long FRAME_MS = 33;
    /** 一朵花的花瓣数。 */
    private static final int PETALS = 5;
    /** 开花时长。 */
    private static final long BLOOM_MS = 420;

    private final Paint petal = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final RectF sel = new RectF();
    private long start;
    private long lastFrame;
    private boolean running;
    private boolean hasSelection;

    public OxSelectionBloomView(@NonNull Context context) {
        super(context);
        petal.setColor(0x99C8EF6A);
        setLayerType(LAYER_TYPE_SOFTWARE, null);
        // 装饰层不拦截触摸：选区拖拽必须能穿透到下面的文本。
        setClickable(false);
        setFocusable(false);
        setImportantForAccessibility(IMPORTANT_FOR_ACCESSIBILITY_NO);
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
     * 选区变化。
     *
     * @param left   选区左边界
     * @param top    选区上边界
     * @param right  选区右边界
     * @param bottom 选区下边界
     */
    public void setSelection(float left, float top, float right, float bottom) {
        boolean had = hasSelection;
        sel.set(left, top, right, bottom);
        hasSelection = right > left && bottom > top;
        // 从无到有时才重新开花；拖动选区不反复重开。
        if (hasSelection && !had) {
            start = SystemClock.uptimeMillis();
            lastFrame = 0;
        }
        postInvalidateOnAnimation();
    }

    /** 选区清空。 */
    public void clearSelection() {
        hasSelection = false;
        start = 0;
        invalidate();
    }

    @Override
    protected void onDraw(@NonNull Canvas canvas) {
        super.onDraw(canvas);
        if (!hasSelection) return;
        if (!OxEffect.shouldDraw("selection_bloom", isShown() && running)) return;

        long now = SystemClock.uptimeMillis();
        if (lastFrame != 0 && now - lastFrame < FRAME_MS) {
            postInvalidateOnAnimation();
            return;
        }
        lastFrame = now;

        float t = start == 0 ? 1f : Math.min(1f, (now - start) / (float) BLOOM_MS);
        // 花开：0→1 的缓出。
        float grow = 1f - (1f - t) * (1f - t);
        float r = 7f * grow;

        // 两端各一朵。
        drawBloom(canvas, sel.left, sel.top, r);
        drawBloom(canvas, sel.right, sel.bottom, r);
        if (t < 1f) postInvalidateOnAnimation();
    }

    /** 一朵五瓣花。 */
    private void drawBloom(@NonNull Canvas canvas, float cx, float cy, float r) {
        if (r <= 0.5f) return;
        for (int i = 0; i < PETALS; i++) {
            double a = i * 2 * Math.PI / PETALS - Math.PI / 2;
            float px = cx + (float) Math.cos(a) * r * 0.6f;
            float py = cy + (float) Math.sin(a) * r * 0.6f;
            canvas.drawCircle(px, py, r * 0.45f, petal);
        }
        canvas.drawCircle(cx, cy, r * 0.3f, petal);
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
