package org.telegram.ox.ui.shell;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.os.SystemClock;
import android.view.View;

import androidx.annotation.NonNull;

/**
 * 聊天胶囊内的输入/附件/模型/权限展开（LB29）。
 *
 * <p>三个胶囊各自可展开成一排子项。展开时只改变视觉，真实发送、停止、
 * 草稿与键盘状态由宿主处理——本类不碰会话。
 *
 * <p>展开与收起用同一套插值，中断时从当前位置继续，不跳回起点。
 */
public final class OxChatPillExpandView extends View {

    private static final long FRAME_MS = 33;
    private static final float EASE = 0.2f;
    /** 子项高度（dp）。 */
    private static final float ITEM_H_DP = 34f;
    private static final float GAP_DP = 6f;

    private final Paint bg = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Paint text = new Paint(Paint.ANTI_ALIAS_FLAG);
    private String[] labels = new String[0];
    private float open;       // 0 收起，1 展开
    private float target;
    private long lastFrame;
    private boolean running;
    private float itemH, gap;

    public OxChatPillExpandView(@NonNull Context context) {
        super(context);
        float d = getResources().getDisplayMetrics().density;
        itemH = ITEM_H_DP * d;
        gap = GAP_DP * d;
        bg.setColor(0xE62A2E2B);
        text.setColor(0xFFF2F0E8);
        text.setTextSize(12f * getResources().getDisplayMetrics().scaledDensity);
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

    /** 子项标签。真实项由宿主按胶囊类型传入。 */
    public void setLabels(@NonNull String[] next) {
        labels = next.clone();
        requestLayout();
        invalidate();
    }

    /** 展开/收起。中断时从当前 open 值继续。 */
    public void setExpanded(boolean on) {
        target = on ? 1f : 0f;
        postInvalidateOnAnimation();
    }

    /** 当前是否完全展开。 */
    public boolean isExpanded() {
        return target > 0.5f;
    }

    @Override
    protected void onMeasure(int wSpec, int hSpec) {
        int w = MeasureSpec.getSize(wSpec);
        int h = Math.round(itemH + (labels.length * (itemH + gap)) * open);
        setMeasuredDimension(w, Math.max(Math.round(itemH), h));
    }

    @Override
    protected void onDraw(@NonNull Canvas canvas) {
        super.onDraw(canvas);
        if (!OxEffect.shouldDraw("chat_pill_expand", isShown() && running)) return;

        long now = SystemClock.uptimeMillis();
        if (lastFrame != 0 && now - lastFrame < FRAME_MS) {
            postInvalidateOnAnimation();
            return;
        }
        lastFrame = now;

        // 从当前位置插值，中断不跳回。
        open += (target - open) * EASE;
        if (Math.abs(target - open) < 0.005f) open = target;

        int w = getWidth();
        float y = 0;
        for (int i = 0; i < labels.length; i++) {
            // 每项按 open 值从 0 高度长出来。
            float h = itemH * open;
            if (h > 1f) {
                canvas.drawRoundRect(0, y, w, y + h, h / 2f, h / 2f, bg);
                text.setAlpha((int) (255 * open));
                canvas.drawText(labels[i], 14f, y + h / 2f + text.getTextSize() * 0.35f, text);
            }
            y += h + gap * open;
        }
        if (open != target) {
            requestLayout();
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
