package org.telegram.ox.ui.shell;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.os.SystemClock;
import android.view.View;

import androidx.annotation.NonNull;

/**
 * 皮肤样本的液体注入选中反馈（LB06）。
 *
 * <p>选中时液体从下往上灌满样本框。这是独立开关，不替代背景折射——
 * 两者是不同层的效果，可以同时开。
 */
public final class OxLiquidSelectView extends View {

    private static final long FRAME_MS = 33;
    private static final long FILL_MS = 520;

    private final Paint liquid = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Paint edge = new Paint(Paint.ANTI_ALIAS_FLAG);
    private long start;
    private long lastFrame;
    private boolean running;
    private boolean selected;

    public OxLiquidSelectView(@NonNull Context context) {
        super(context);
        // 液体颜色：品牌绿，透明度 0x99。
        //
        // 原来用 0x66（40%）——叠在同样偏绿的样本卡上几乎看不出来，
        // 用户以为效果没生效。0x99 在深色和浅色样本上都分得清。
        liquid.setColor(0x99C8EF6A);
        setLayerType(LAYER_TYPE_SOFTWARE, null);
    }

    public void setRunning(boolean on) {
        if (running == on) return;
        running = on;
        if (!on) invalidate();
    }

    /** 选中状态变化。选中时从下往上灌，取消时从上往下退。 */
    public void setSelected(boolean on) {
        if (selected == on) return;
        selected = on;
        start = SystemClock.uptimeMillis();
        lastFrame = 0;
        postInvalidateOnAnimation();
    }

    @Override
    protected void onDraw(@NonNull Canvas canvas) {
        super.onDraw(canvas);
        boolean draw = OxEffect.shouldDraw("liquid_select", isShown() && running);
        org.telegram.ox.OxLog.i("OxLiquid", "onDraw shown=" + isShown()
                + " running=" + running + " draw=" + draw + " start=" + start
                + " size=" + getWidth() + "x" + getHeight());
        if (!draw) return;
        if (start == 0) return;

        long now = SystemClock.uptimeMillis();
        if (lastFrame != 0 && now - lastFrame < FRAME_MS) {
            postInvalidateOnAnimation();
            return;
        }
        lastFrame = now;

        float t = (now - start) / (float) FILL_MS;
        if (t > 1f) {
            // 灌满后停在最终状态，不要把 start 清 0。
            //
            // 清 0 之后下一次 onDraw 会直接 return——画布被重绘时液体就
            // 没了，用户看到的是「闪一下然后什么都没有」。停在 1f 才能
            // 保持选中态，直到 setSelected(false) 才开始退。
            t = 1f;
        }
        int w = getWidth(), h = getHeight();
        float level = selected ? h * t : h * (1f - t);
        if (level > 0) {
            canvas.drawRect(0, h - level, w, h, liquid);
            // 液面高光线：让「灌到哪了」看得清，不只是一块色。
            edge.setColor(0xFFC8EF6A);
            canvas.drawRect(0, h - level, w, h - level + 2f * getResources()
                    .getDisplayMetrics().density, edge);
        }
        // 只在还没灌满/退完时继续重绘；到位了就停，不空转。
        if (t < 1f) postInvalidateOnAnimation();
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
