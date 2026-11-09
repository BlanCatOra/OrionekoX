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
 * 材质样本的霜层/雾层分离（LB46）。
 *
 * <p>霜层是细密白点（模拟结霜），雾层是低频半透明块（模拟水汽）。两层
 * 独立开关，可选的融化效果只减弱霜层，不动雾层。
 *
 * <p>融化不削弱阅读保护：两层都画在装饰层，正文压在上面时颜色不变。
 */
public final class OxFrostLayerView extends View {

    private static final long FRAME_MS = 40;
    /** 融化时长。 */
    private static final long MELT_MS = 2200;

    /** 霜层开关。 */
    public boolean frost = true;
    /** 雾层开关。 */
    public boolean mist = true;

    private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private long meltStart;
    private long lastFrame;
    private boolean running;

    public OxFrostLayerView(@NonNull Context context) {
        super(context);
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

    /** 开始融化：霜层逐渐变淡，雾层不变。 */
    public void melt() {
        meltStart = SystemClock.uptimeMillis();
        postInvalidateOnAnimation();
    }

    @Override
    protected void onDraw(@NonNull Canvas canvas) {
        super.onDraw(canvas);
        if (!OxEffect.shouldDraw("frost_layers", isShown() && running)) return;

        long now = SystemClock.uptimeMillis();
        if (lastFrame != 0 && now - lastFrame < FRAME_MS) {
            postInvalidateOnAnimation();
            return;
        }
        lastFrame = now;

        // 融化进度只作用于霜层。
        float meltT = 0f;
        if (meltStart > 0) {
            meltT = Math.min(1f, (now - meltStart) / (float) MELT_MS);
            if (meltT >= 1f) meltStart = 0;
        }

        int w = getWidth(), h = getHeight();
        if (mist) {
            paint.setShader(new RadialGradient(w * 0.3f, h * 0.7f,
                    Math.max(w, h) * 0.6f,
                    new int[]{0x14FFFFFF, 0x00FFFFFF},
                    new float[]{0f, 1f}, Shader.TileMode.CLAMP));
            canvas.drawRect(0, 0, w, h, paint);
            paint.setShader(null);
        }
        if (frost) {
            int alpha = (int) (46 * (1f - meltT));
            if (alpha > 0) {
                paint.setColor((alpha << 24) | 0xFFFFFF);
                // 细密白点：按 7px 网格交错排列，模拟结霜颗粒。
                for (int y = 0; y < h; y += 7) {
                    for (int x = (y / 7 % 2 == 0) ? 0 : 3; x < w; x += 7) {
                        canvas.drawCircle(x, y, 0.9f, paint);
                    }
                }
            }
        }
        if (meltStart > 0) postInvalidateOnAnimation();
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
