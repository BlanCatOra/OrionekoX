package org.telegram.ox.ui.shell;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.graphics.RadialGradient;
import android.graphics.Shader;
import android.os.SystemClock;
import android.view.View;

import androidx.annotation.NonNull;

/**
 * 柔雾转场（LB05）。
 *
 * <p>导入/安装的确认、处理中、结果三个阶段各走一次雾。雾从中心扩散，
 * 半程最浓、结尾散尽。阶段由调用方按真实提交/失败/取消推进，本类不
 * 自己编造进度。
 */
public final class OxMistTransitionView extends View {

    private static final long FRAME_MS = 33;
    /** 一次雾的时长。 */
    private static final long MIST_MS = 780;

    private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private long start;
    private long lastFrame;
    private boolean running;

    public OxMistTransitionView(@NonNull Context context) {
        super(context);
        setLayerType(LAYER_TYPE_SOFTWARE, null);
    }

    public void setRunning(boolean on) {
        if (running == on) return;
        running = on;
        if (!on) invalidate();
    }

    /** 触发一次雾。连续调用接续，不叠加。 */
    public void play() {
        start = SystemClock.uptimeMillis();
        lastFrame = 0;
        postInvalidateOnAnimation();
    }

    @Override
    protected void onDraw(@NonNull Canvas canvas) {
        super.onDraw(canvas);
        if (!OxEffect.shouldDraw("mist_transition", isShown() && running)) return;
        if (start == 0) return;

        long now = SystemClock.uptimeMillis();
        if (lastFrame != 0 && now - lastFrame < FRAME_MS) {
            postInvalidateOnAnimation();
            return;
        }
        lastFrame = now;

        float t = (now - start) / (float) MIST_MS;
        if (t > 1f) {
            start = 0;
            return;
        }
        // 半程最浓：0→1→0 的三角波。
        float density = t < 0.5f ? t * 2f : (1f - t) * 2f;
        int alpha = (int) (90 * density);
        float radius = Math.max(getWidth(), getHeight()) * (0.35f + t * 0.55f);
        paint.setShader(new RadialGradient(getWidth() / 2f, getHeight() / 2f, radius,
                new int[]{(alpha << 24) | 0xE8F0E0, 0x00E8F0E0},
                new float[]{0f, 1f}, Shader.TileMode.CLAMP));
        canvas.drawRect(0, 0, getWidth(), getHeight(), paint);
        paint.setShader(null);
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
