package org.telegram.ox.ui.shell;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.os.SystemClock;
import android.view.View;

import androidx.annotation.NonNull;

/**
 * 折纸展开（LB10 / LB32）。
 *
 * <p>信件/拍立得的可选开场：一条折痕从上往下展开，折到一半时纸面
 * 翻过来。{@link #play()} 触发一次，{@link #skip()} 立即结束——用户
 * 不想看动画时不该被卡住。
 */
public final class OxFoldOpenView extends View {

    private static final long FRAME_MS = 33;
    private static final long FOLD_MS = 900;

    private final Paint crease = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Paint paper = new Paint(Paint.ANTI_ALIAS_FLAG);
    private long start;
    private long lastFrame;
    private boolean running;
    /** 撕封形态：从中间向两侧撕开，不是从上往下折。 */
    private boolean tear = false;

    public OxFoldOpenView(@NonNull Context context) {
        super(context);
        crease.setColor(0x66FFFFFF);
        crease.setStrokeWidth(1.5f * getResources().getDisplayMetrics().density);
        paper.setColor(0x1AFFFFFF);
        setLayerType(LAYER_TYPE_SOFTWARE, null);
    }

    public void setRunning(boolean on) {
        if (running == on) return;
        running = on;
        if (!on) invalidate();
    }

    /** 开始一次折纸展开。 */
    public void play() {
        start = SystemClock.uptimeMillis();
        lastFrame = 0;
        postInvalidateOnAnimation();
    }

    /**
     * 切到撕封形态（LB10）。
     *
     * <p>信件用撕封：封口从中间裂开向两侧退。折纸形态留给拍立得（LB32）。
     * 两种形态共用同一套时长和 skip 语义，只是画法不同。
     */
    public void setTear(boolean on) {
        tear = on;
        invalidate();
    }

    /** 立即结束。用户点「跳过」或普通打开时调。 */
    public void skip() {
        start = 0;
        invalidate();
    }

    @Override
    protected void onDraw(@NonNull Canvas canvas) {
        super.onDraw(canvas);
        if (!OxEffect.shouldDraw("fold_open", isShown() && running)) return;
        if (start == 0) return;

        long now = SystemClock.uptimeMillis();
        if (lastFrame != 0 && now - lastFrame < FRAME_MS) {
            postInvalidateOnAnimation();
            return;
        }
        lastFrame = now;

        float t = (now - start) / (float) FOLD_MS;
        if (t > 1f) {
            start = 0;
            return;
        }
        int w = getWidth(), h = getHeight();
        if (tear) {
            // 撕封：封口从中间裂开，向两侧退。
            //
            // 裂口是一条锯齿线，不是直线——直线看起来像折痕，不像撕开。
            float mid = h / 2f;
            float gap = t * w * 0.5f;
            float left = w / 2f - gap, right = w / 2f + gap;
            // 锯齿：每 12dp 一个折点，幅度 3dp。
            float step = 12f * getResources().getDisplayMetrics().density;
            float amp = 3f * getResources().getDisplayMetrics().density;
            android.graphics.Path zigzag = new android.graphics.Path();
            zigzag.moveTo(left, mid);
            boolean up = true;
            for (float x = left; x <= right; x += step) {
                zigzag.lineTo(x, mid + (up ? -amp : amp));
                up = !up;
            }
            crease.setStyle(android.graphics.Paint.Style.STROKE);
            canvas.drawPath(zigzag, crease);
            // 撕开的两侧留淡纸色，越往外越淡。
            paper.setAlpha((int) (26 * (1f - t)));
            canvas.drawRect(0, mid - h * 0.12f, left, mid + h * 0.12f, paper);
            canvas.drawRect(right, mid - h * 0.12f, w, mid + h * 0.12f, paper);
        } else {
            // 折痕从上往下走。
            float y = t * h;
            crease.setStyle(android.graphics.Paint.Style.STROKE);
            canvas.drawLine(0, y, w, y, crease);
            // 折过的部分留一层淡纸色，越往下越淡。
            paper.setAlpha((int) (26 * (1f - t)));
            canvas.drawRect(0, 0, w, y, paper);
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
