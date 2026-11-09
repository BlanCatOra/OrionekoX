package org.telegram.ox.ui.shell;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.os.SystemClock;
import android.view.View;

import androidx.annotation.NonNull;

/**
 * 本地导出/系统分享面板的连续收拢（LB40）。
 *
 * <p>面板从底部升起、收起时连续收拢回底部，不硬切。列表项由调用方传入
 * 真实目标（本地文件、复制到剪贴板、系统分享）；本类不虚构成员或邀请
 * 后端——没有的能力就不出现。
 */
public final class OxShareSheetView extends View {

    private static final long FRAME_MS = 33;
    private static final float EASE = 0.2f;
    private static final float ITEM_H_DP = 48f;
    private static final float GAP_DP = 2f;

    /** 点击回调。 */
    public interface OnPick {
        void onPick(int index);
    }

    private final Paint bg = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Paint text = new Paint(Paint.ANTI_ALIAS_FLAG);
    private String[] labels = new String[0];
    private float open;      // 0 收起，1 展开
    private float target;
    private long lastFrame;
    private boolean running;
    private OnPick onPick;
    private float itemH, gap;

    public OxShareSheetView(@NonNull Context context) {
        super(context);
        float d = getResources().getDisplayMetrics().density;
        itemH = ITEM_H_DP * d;
        gap = GAP_DP * d;
        bg.setColor(0xE61A1D1B);
        text.setColor(0xFFF2F0E8);
        text.setTextSize(13f * getResources().getDisplayMetrics().scaledDensity);
        setLayerType(LAYER_TYPE_SOFTWARE, null);
    }

    public void setOnPick(OnPick l) {
        onPick = l;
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

    /** 真实目标列表。 */
    public void setLabels(@NonNull String[] next) {
        labels = next.clone();
        requestLayout();
        invalidate();
    }

    /** 升起/收拢。 */
    public void setOpen(boolean on) {
        target = on ? 1f : 0f;
        postInvalidateOnAnimation();
    }

    @Override
    protected void onMeasure(int wSpec, int hSpec) {
        int w = MeasureSpec.getSize(wSpec);
        int h = Math.round((labels.length * (itemH + gap) + gap * 2) * open);
        setMeasuredDimension(w, Math.max(0, h));
    }

    @Override
    public boolean onTouchEvent(@NonNull android.view.MotionEvent e) {
        if (!OxEffect.shouldDraw("share_sheet", isShown())) return false;
        if (e.getActionMasked() != android.view.MotionEvent.ACTION_UP) return true;
        if (open < 0.5f) return false;
        int idx = (int) ((e.getY() - gap) / (itemH + gap));
        if (idx >= 0 && idx < labels.length && onPick != null) onPick.onPick(idx);
        return true;
    }

    @Override
    protected void onDraw(@NonNull Canvas canvas) {
        super.onDraw(canvas);
        if (!OxEffect.shouldDraw("share_sheet", isShown() && running)) return;

        long now = SystemClock.uptimeMillis();
        if (lastFrame != 0 && now - lastFrame < FRAME_MS) {
            postInvalidateOnAnimation();
            return;
        }
        lastFrame = now;

        // 连续收拢：从当前位置插值，不硬切。
        open += (target - open) * EASE;
        if (Math.abs(target - open) < 0.005f) open = target;
        if (open <= 0.001f) return;

        int w = getWidth();
        canvas.drawRect(0, 0, w, getHeight(), bg);
        float y = gap;
        for (int i = 0; i < labels.length; i++) {
            float h = itemH * open;
            if (h > 1f) {
                text.setAlpha((int) (255 * open));
                canvas.drawText(labels[i], 18f, y + h / 2f + text.getTextSize() * 0.35f, text);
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
