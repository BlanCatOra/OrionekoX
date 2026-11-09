package org.telegram.ox.ui.shell;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.os.SystemClock;
import android.view.View;

import androidx.annotation.NonNull;

/**
 * 模型/模式内联胶囊换形（LB20）。
 *
 * <p>胶囊在「模型名」和「模式名」之间切换时，宽度平滑过渡而不是跳变。
 * 中文按完整字形布局：宽度用 {@code measureText} 实测，不按字符数估算，
 * 否则中英文混排会算错。
 *
 * <p>换形不影响语义：切换只是视觉过渡，实际值由调用方在动画结束时提交。
 */
public final class OxInlinePillView extends View {

    private static final long FRAME_MS = 33;
    /** 宽度过渡速度。 */
    private static final float EASE = 0.22f;
    private static final float PAD_H_DP = 12f;
    private static final float H_DP = 26f;

    private final Paint bg = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Paint text = new Paint(Paint.ANTI_ALIAS_FLAG);
    private String current = "";
    private String next = "";
    private float width;       // 当前绘制宽度
    private float targetW;     // 目标宽度
    private float alpha = 1f;
    private long lastFrame;
    private boolean running;
    private float padH, h;

    public OxInlinePillView(@NonNull Context context) {
        super(context);
        float d = getResources().getDisplayMetrics().density;
        padH = PAD_H_DP * d;
        h = H_DP * d;
        bg.setColor(0x33C8EF6A);
        text.setColor(0xFFC8EF6A);
        text.setTextSize(12.5f * getResources().getDisplayMetrics().scaledDensity);
        text.setTypeface(org.telegram.ox.ui.font.OxFonts.medium(context));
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

    /** 直接设置文字（首次或外部同步）。 */
    public void setText(@NonNull String s) {
        current = s;
        next = "";
        width = measure(s);
        targetW = width;
        alpha = 1f;
        requestLayout();
        invalidate();
    }

    /**
     * 换形到新文字。
     *
     * <p>宽度按实测字宽过渡，中文不会因为字宽估算错而被截断。
     */
    public void morphTo(@NonNull String s) {
        if (s.equals(current)) return;
        next = s;
        targetW = measure(s);
        postInvalidateOnAnimation();
    }

    /** 实测宽度：中文按完整字形算，不按字符数估。 */
    private float measure(@NonNull String s) {
        return text.measureText(s) + padH * 2;
    }

    @Override
    protected void onMeasure(int wSpec, int hSpec) {
        setMeasuredDimension(Math.round(Math.max(width, targetW)), Math.round(h));
    }

    @Override
    protected void onDraw(@NonNull Canvas canvas) {
        super.onDraw(canvas);
        if (!OxEffect.shouldDraw("inline_pill", isShown() && running)) return;

        long now = SystemClock.uptimeMillis();
        if (lastFrame != 0 && now - lastFrame < FRAME_MS) {
            postInvalidateOnAnimation();
            return;
        }
        lastFrame = now;

        boolean animating = false;
        // 宽度过渡。
        if (Math.abs(targetW - width) > 0.5f) {
            width += (targetW - width) * EASE;
            animating = true;
            requestLayout();
        } else {
            width = targetW;
        }
        // 文字交叉淡入淡出：前半程淡出旧字，后半程淡入新字。
        if (!next.isEmpty()) {
            alpha -= 0.12f;
            if (alpha <= 0f) {
                alpha = 0f;
                current = next;
                next = "";
            }
            animating = true;
        } else if (alpha < 1f) {
            alpha = Math.min(1f, alpha + 0.12f);
            animating = true;
        }

        float r = h / 2f;
        canvas.drawRoundRect(0, 0, width, h, r, r, bg);
        text.setAlpha((int) (255 * alpha));
        canvas.drawText(current, padH, h / 2f + text.getTextSize() * 0.35f, text);
        if (animating) postInvalidateOnAnimation();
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
