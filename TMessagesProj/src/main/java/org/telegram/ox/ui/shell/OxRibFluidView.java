package org.telegram.ox.ui.shell;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.graphics.Path;
import android.os.SystemClock;
import android.view.View;

import androidx.annotation.NonNull;

/**
 * 棱纹流体壁纸（LB27）。
 *
 * <p>一组竖向棱纹，随时间做低频起伏，像水面被压出的波纹。与用户图片
 * 并列可选；后台或不可见时停绘。
 *
 * <p>分层采样：棱纹只画在壁纸层，不采样正文颜色，所以不会把文字染色。
 */
public final class OxRibFluidView extends View {

    private static final long FRAME_MS = 40;
    /** 棱纹条数。 */
    private static final int RIBS = 26;

    private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Path path = new Path();
    private long lastFrame;
    private boolean running;

    public OxRibFluidView(@NonNull Context context) {
        super(context);
        paint.setStyle(Paint.Style.STROKE);
        paint.setStrokeWidth(1.6f * getResources().getDisplayMetrics().density);
        paint.setColor(0x33C8EF6A);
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
        if (!OxEffect.shouldDraw("rib_fluid", isShown() && running)) return;

        long now = SystemClock.uptimeMillis();
        if (lastFrame != 0 && now - lastFrame < FRAME_MS) {
            postInvalidateOnAnimation();
            return;
        }
        lastFrame = now;

        int w = getWidth(), h = getHeight();
        float t = now / 1000f;
        float step = w / (float) RIBS;
        for (int i = 0; i < RIBS; i++) {
            float x = i * step + step / 2f;
            // 每条棱纹的相位不同，形成横向的波。
            float phase = i * 0.42f;
            path.reset();
            path.moveTo(x, 0);
            for (float y = 0; y <= h; y += 12f) {
                float offset = (float) Math.sin(y * 0.012f + t * 0.9f + phase) * step * 0.22f;
                path.lineTo(x + offset, y);
            }
            paint.setAlpha(30 + (i % 4) * 8);
            canvas.drawPath(path, paint);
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
