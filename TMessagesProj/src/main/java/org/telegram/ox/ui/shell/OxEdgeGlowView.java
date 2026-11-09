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
 * 玻璃边缘的触点跟随柔光（LB37）。
 *
 * <p>光源跟着触点走，只在边缘一圈发光，中间不染色——正文压在下面时必须
 * 保持原色。这是硬约束：{@link #setLight} 只影响边缘渐变的透明度，不改
 * 任何内容像素。
 */
public final class OxEdgeGlowView extends View {

    private static final long FRAME_MS = 33;
    /** 光斑半径占短边的比例。 */
    private static final float RADIUS_RATIO = 0.55f;
    /** 边缘衰减：中心透明，越靠边越亮。 */
    private static final int CENTER_ALPHA = 0;
    private static final int EDGE_ALPHA = 56;

    private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private float lx = -1, ly = -1;
    private float tx = -1, ty = -1;
    private long lastFrame;
    private boolean running;

    public OxEdgeGlowView(@NonNull Context context) {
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

    /**
     * 触点位置。
     *
     * <p>负值表示手指抬起——这时保留最后位置，不把 tx 设成 -1。
     * 原来抬手直接设 -1，onDraw 首行 {@code if (tx < 0) return} 就返回，
     * 光斑根本来不及画（实测 0 像素变化）。抬手后光斑停在原处慢慢淡出
     * 才是「跟随」的正确行为。
     */
    public void setLight(float x, float y) {
        if (x >= 0 && y >= 0) {
            tx = x;
            ty = y;
            if (lx < 0) {
                lx = x;
                ly = y;
            }
        }
        // 抬手（负值）不动 tx/ty，让光斑停在最后位置。
        postInvalidateOnAnimation();
    }

    @Override
    protected void onDraw(@NonNull Canvas canvas) {
        super.onDraw(canvas);
        if (!OxEffect.shouldDraw("edge_glow", isShown() && running)) return;
        if (tx < 0) return;

        long now = SystemClock.uptimeMillis();
        if (lastFrame != 0 && now - lastFrame < FRAME_MS) {
            postInvalidateOnAnimation();
            return;
        }
        lastFrame = now;

        // 光斑平滑跟随，不瞬移。
        lx += (tx - lx) * 0.18f;
        ly += (ty - ly) * 0.18f;

        int w = getWidth(), h = getHeight();
        float radius = Math.min(w, h) * RADIUS_RATIO;
        // 只在边缘环带画，中间正文区一点不碰。
        //
        // 原来 drawRect(0,0,w,h) 铺满全屏，RadialGradient 用 TileMode.CLAMP
        // 会把超出半径的区域全填成 0x38 绿——实测终端整屏被染绿，违反
        // 「正文不受染色」的硬约束。改成裁剪到边框环带：光斑仍然跟随触点，
        // 但只在四周晕开，文字区域保持原色。
        float band = Math.min(w, h) * 0.16f;
        canvas.save();
        android.graphics.Path ring = new android.graphics.Path();
        ring.setFillType(android.graphics.Path.FillType.EVEN_ODD);
        ring.addRect(0, 0, w, h, android.graphics.Path.Direction.CW);
        ring.addRect(band, band, w - band, h - band, android.graphics.Path.Direction.CW);
        canvas.clipPath(ring);
        paint.setShader(new RadialGradient(lx, ly, radius,
                new int[]{0x00C8EF6A, 0x00C8EF6A, 0x38C8EF6A},
                new float[]{0f, 0.55f, 1f}, Shader.TileMode.CLAMP));
        canvas.drawRect(0, 0, w, h, paint);
        paint.setShader(null);
        canvas.restore();

        if (Math.abs(tx - lx) > 0.5f || Math.abs(ty - ly) > 0.5f) {
            postInvalidateOnAnimation();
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
