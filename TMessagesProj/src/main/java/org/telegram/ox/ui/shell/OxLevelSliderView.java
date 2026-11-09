package org.telegram.ox.ui.shell;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.os.SystemClock;
import android.view.MotionEvent;
import android.view.View;

import androidx.annotation.NonNull;

/**
 * 模型思考强度滑块（LB28）。
 *
 * <p>档位由真实后端能力决定：{@link #setLevels} 传入可用档数与标签。
 * 拖动时吸附到最近的档位，不出现半档。
 *
 * <p>一次提交：拖动过程中只更新视觉，松手才回调 {@link #setOnCommit}，
 * 避免每帧都发请求。外部同步用 {@link #setIndex}，不会触发回调。
 */
public final class OxLevelSliderView extends View {

    private static final long FRAME_MS = 33;
    private static final float TRACK_H_DP = 4f;
    private static final float KNOB_R_DP = 9f;
    private static final float PAD_H_DP = 20f;

    /** 松手提交。 */
    public interface OnCommit {
        void onCommit(int index);
    }

    private final Paint track = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Paint fill = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Paint knob = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Paint label = new Paint(Paint.ANTI_ALIAS_FLAG);
    private String[] labels = new String[0];
    private int index;
    private float knobX;       // 视觉位置
    private boolean dragging;
    private long lastFrame;
    private boolean running;
    private OnCommit onCommit;
    private float padH, trackH, knobR;

    public OxLevelSliderView(@NonNull Context context) {
        super(context);
        float d = getResources().getDisplayMetrics().density;
        padH = PAD_H_DP * d;
        trackH = TRACK_H_DP * d;
        knobR = KNOB_R_DP * d;
        track.setColor(0x33C8EF6A);
        fill.setColor(0xFFC8EF6A);
        knob.setColor(0xFFC8EF6A);
        label.setColor(0xB3F2F0E8);
        label.setTextSize(11f * getResources().getDisplayMetrics().scaledDensity);
        label.setTextAlign(Paint.Align.CENTER);
        setLayerType(LAYER_TYPE_SOFTWARE, null);
    }

    public void setOnCommit(OnCommit l) {
        onCommit = l;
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

    /** 真实档位标签，来自后端能力。 */
    /**
     * 自身尺寸：高度够放旋钮和内边距，宽度撑满可用空间。
     *
     * <p>原来没有 onMeasure——View 默认 0×0，父容器量出来是零，层在但
     * 什么都看不到（实测 vis=VISIBLE size=0x0）。滑块必须自己报尺寸。
     */
    @Override
    protected void onMeasure(int widthSpec, int heightSpec) {
        float d = getResources().getDisplayMetrics().density;
        int wantH = Math.round((KNOB_R_DP * 2f + PAD_H_DP * 2f) * d);
        int w = MeasureSpec.getSize(widthSpec);
        int h = resolveSize(wantH, heightSpec);
        setMeasuredDimension(w, h);
    }

    public void setLevels(@NonNull String[] next) {
        labels = next.clone();
        index = Math.max(0, Math.min(Math.max(0, labels.length - 1), index));
        knobX = xFor(index);
        requestLayout();
        invalidate();
    }

    /** 外部同步：设置档位但不触发提交。 */
    public void setIndex(int i) {
        if (labels.length == 0) return;
        index = Math.max(0, Math.min(labels.length - 1, i));
        knobX = xFor(index);
        invalidate();
    }

    /** 当前档位。 */
    public int index() {
        return index;
    }

    private float xFor(int i) {
        if (labels.length <= 1) return padH;
        float usable = getWidth() - padH * 2;
        return padH + usable * i / (float) (labels.length - 1);
    }

    private int indexFor(float x) {
        if (labels.length <= 1) return 0;
        float usable = Math.max(1f, getWidth() - padH * 2);
        float t = (x - padH) / usable;
        return Math.max(0, Math.min(labels.length - 1,
                Math.round(t * (labels.length - 1))));
    }

    @Override
    public boolean onTouchEvent(@NonNull MotionEvent e) {
        if (!OxEffect.shouldDraw("model_slider", isShown())) return false;
        if (labels.length == 0) return false;
        switch (e.getActionMasked()) {
            case MotionEvent.ACTION_DOWN:
            case MotionEvent.ACTION_MOVE:
                dragging = true;
                // 吸附到最近档位，不出现半档。
                index = indexFor(e.getX());
                postInvalidateOnAnimation();
                return true;
            case MotionEvent.ACTION_UP:
            case MotionEvent.ACTION_CANCEL:
                if (dragging) {
                    dragging = false;
                    // 一次提交：松手才回调。
                    if (onCommit != null) onCommit.onCommit(index);
                }
                return true;
            default:
                return false;
        }
    }

    @Override
    protected void onDraw(@NonNull Canvas canvas) {
        super.onDraw(canvas);
        if (!OxEffect.shouldDraw("model_slider", isShown() && running)) return;
        if (labels.length == 0) return;

        long now = SystemClock.uptimeMillis();
        if (lastFrame != 0 && now - lastFrame < FRAME_MS) {
            postInvalidateOnAnimation();
            return;
        }
        lastFrame = now;

        float cy = getHeight() * 0.42f;
        float targetX = xFor(index);
        // 视觉位置平滑跟随，档位本身已经吸附。
        knobX += (targetX - knobX) * 0.3f;
        if (Math.abs(targetX - knobX) < 0.5f) knobX = targetX;

        // 轨道
        canvas.drawRoundRect(padH, cy - trackH / 2f, getWidth() - padH, cy + trackH / 2f,
                trackH / 2f, trackH / 2f, track);
        // 已选段
        canvas.drawRoundRect(padH, cy - trackH / 2f, knobX, cy + trackH / 2f,
                trackH / 2f, trackH / 2f, fill);
        // 档位点
        for (int i = 0; i < labels.length; i++) {
            float x = xFor(i);
            canvas.drawCircle(x, cy, i == index ? knobR : 2.5f, knob);
        }
        // 当前档位标签
        canvas.drawText(labels[index], knobX, cy + knobR * 2.4f, label);
        if (knobX != targetX) postInvalidateOnAnimation();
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
