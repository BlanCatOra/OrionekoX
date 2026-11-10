package org.telegram.ox.ui.shell;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.os.SystemClock;
import android.view.View;

import androidx.annotation.NonNull;

/**
 * 点阵加载（LB43）。
 *
 * <p>三个点依次亮起。只在真实加载中绘制：{@link #setLoading} 关掉就停，
 * 不伪造进度、不空转。
 */
public final class OxDotLoadingView extends View {

    private static final long FRAME_MS = 60;
    private static final long CYCLE_MS = 1050;
    private static final float DOT_R = 3.2f;
    private static final float GAP = 12f;

    private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private long lastFrame;
    private boolean loading;

    public OxDotLoadingView(@NonNull Context context) {
        super(context);
        paint.setColor(0xFF7BD86A);
        setLayerType(LAYER_TYPE_SOFTWARE, null);
    }

    /** 真实加载状态。false 立即停绘。 */
    public void setLoading(boolean on) {
        if (loading == on) return;
        loading = on;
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
        // 加载结束就不画，避免「转圈转完了还在转」。
        if (!loading) return;
        // F-02 同类：加载指示器是功能，不是装饰。用 shouldDraw 门控会让
        // 请求进行中什么都不显示——用户以为卡住了。
        if (!isShown()) return;

        long now = SystemClock.uptimeMillis();
        if (lastFrame != 0 && now - lastFrame < FRAME_MS) {
            postInvalidateOnAnimation();
            return;
        }
        lastFrame = now;

        float phase = (now % CYCLE_MS) / (float) CYCLE_MS;
        float totalW = DOT_R * 2 * 3 + GAP * 2;
        float x = (getWidth() - totalW) / 2f + DOT_R;
        float y = getHeight() / 2f;
        for (int i = 0; i < 3; i++) {
            float local = (phase - i * 0.16f + 1f) % 1f;
            int alpha = local < 0.5f ? (int) (255 * (local / 0.5f)) : (int) (255 * (1f - (local - 0.5f) / 0.5f));
            paint.setAlpha(Math.max(40, alpha));
            canvas.drawCircle(x + i * (DOT_R * 2 + GAP), y, DOT_R, paint);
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
        try { setLoading(false); } catch (Throwable ignored) { }
        invalidate();
    }
}
