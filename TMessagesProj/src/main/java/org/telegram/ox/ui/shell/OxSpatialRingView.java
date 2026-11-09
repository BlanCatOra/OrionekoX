package org.telegram.ox.ui.shell;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.os.SystemClock;
import android.view.View;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

/**
 * 皮肤预览的空间环形切换（LB13）。
 *
 * <p>样本排在一个椭圆环上，当前项转到正前方（最大最亮），其余按角度
 * 缩小变暗。{@link #setIndex} 切换，{@link #setRunning} 控制是否逐帧。
 *
 * <p>不做自动旋转：用户手动切换才动，避免「自己转个不停」。
 */
public final class OxSpatialRingView extends View {

    private static final long FRAME_MS = 33;
    /** 转到目标位置的速度。 */
    private static final float EASE = 0.16f;

    private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private int count;
    private int index;
    private float angle;      // 当前旋转角
    private float target;     // 目标旋转角
    private long lastFrame;
    private boolean running;

    public OxSpatialRingView(@NonNull Context context) {
        super(context);
        paint.setColor(0xFFC8EF6A);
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

    /** 样本数量。 */
    public void setCount(int n) {
        count = Math.max(0, n);
        invalidate();
    }

    /** 切到第几个。角度按最短路径转过去。 */
    public void setIndex(int i) {
        if (count == 0) return;
        index = Math.max(0, Math.min(count - 1, i));
        float step = 360f / count;
        float want = -index * step;
        // 走最短路径，不绕远。
        while (want - angle > 180f) want -= 360f;
        while (want - angle < -180f) want += 360f;
        target = want;
        postInvalidateOnAnimation();
    }

    /** 点选回调：用户点了环上某个点。 */
    public interface OnPick {
        void onPick(int index);
    }

    @Nullable private OnPick onPick;

    /** 设置点选回调。传 null 取消。 */
    public void setOnPick(@Nullable OnPick next) {
        onPick = next;
    }

    /**
     * 点环上的点切过去（LB13 手动操作）。
     *
     * <p>原来只有 setIndex 一条被动路径——皮肤选择器改完才转，用户不能
     * 直接点环。这里加命中测试：找离触点最近的那个点，距离在阈值内就切。
     *
     * <p>坐标和 onDraw 用同一套（cx/cy/rx/ry/angle），不会「看得见点不到」。
     */
    /**
     * 处理一次触摸（公开，供宿主 OnTouchListener 调用）。
     *
     * <p>onTouchEvent 是 protected，宿主从外部调不到；抽成公开方法，
     * 宿主在 OnTouchListener 里显式调，不依赖 View 自己的分发。
     */
    public boolean handleTouch(@NonNull android.view.MotionEvent e) {
        if (count <= 0) return false;
        if (e.getActionMasked() != android.view.MotionEvent.ACTION_UP) {
            return e.getActionMasked() == android.view.MotionEvent.ACTION_DOWN;
        }
        float cx = getWidth() / 2f, cy = getHeight() / 2f;
        float rx = getWidth() * 0.34f, ry = getHeight() * 0.22f;
        float step = 360f / count;
        float d = getResources().getDisplayMetrics().density;
        float hit = 16f * d;
        int best = -1;
        float bestDist = Float.MAX_VALUE;
        for (int i = 0; i < count; i++) {
            double a = Math.toRadians(angle + i * step);
            float x = cx + (float) Math.cos(a) * rx;
            float y = cy + (float) Math.sin(a) * ry;
            float dist = (float) Math.hypot(e.getX() - x, e.getY() - y);
            if (dist < bestDist) { bestDist = dist; best = i; }
        }
        if (best >= 0 && bestDist <= hit) {
            setIndex(best);
            if (onPick != null) onPick.onPick(best);
            return true;
        }
        return false;
    }

    @Override
    public boolean onTouchEvent(@NonNull android.view.MotionEvent e) {
        return handleTouch(e);
    }

    @Override
    protected void onDraw(@NonNull Canvas canvas) {
        super.onDraw(canvas);
        if (!OxEffect.shouldDraw("spatial_ring", isShown() && running)) return;
        if (count <= 0) return;

        long now = SystemClock.uptimeMillis();
        if (lastFrame != 0 && now - lastFrame < FRAME_MS) {
            postInvalidateOnAnimation();
            return;
        }
        lastFrame = now;

        angle += (target - angle) * EASE;
        if (Math.abs(target - angle) < 0.2f) angle = target;

        float cx = getWidth() / 2f, cy = getHeight() / 2f;
        float rx = getWidth() * 0.34f, ry = getHeight() * 0.22f;
        float step = 360f / count;
        for (int i = 0; i < count; i++) {
            double a = Math.toRadians(angle + i * step);
            float x = cx + (float) Math.cos(a) * rx;
            float y = cy + (float) Math.sin(a) * ry;
            // 正前方（sin 最大）最大最亮。
            float front = (float) ((Math.sin(a) + 1f) / 2f);
            float r = 4f + front * 6f;
            paint.setAlpha((int) (90 + front * 165));
            canvas.drawCircle(x, y, r, paint);
        }
        if (angle != target) postInvalidateOnAnimation();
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
