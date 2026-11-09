package org.telegram.ox.ui.shell;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.os.SystemClock;
import android.view.View;

import androidx.annotation.NonNull;

/**
 * 工作区/附件文件夹的扇形预览（LB35）。
 *
 * <p>文件以扇形展开在锚点周围，每个扇叶对应一个真实文件。点击扇叶由
 * 宿主按索引打开；本类只画位置与命中。
 *
 * <p>路径校验由宿主负责：这里只接收已校验的文件数量，不碰文件系统。
 */
public final class OxFanPreviewView extends View {

    private static final long FRAME_MS = 33;
    /** 扇形总张角（度）。 */
    private static final float SPREAD_DEG = 96f;
    /** 扇叶半径占短边比例。 */
    private static final float RADIUS_RATIO = 0.34f;

    /** 扇叶点击回调。 */
    public interface OnPick {
        void onPick(int index);
    }

    private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private int count;
    private float open;       // 0 收起，1 完全展开
    private float target;
    private long lastFrame;
    private boolean running;
    private OnPick onPick;

    public OxFanPreviewView(@NonNull Context context) {
        super(context);
        paint.setColor(0xCCC8EF6A);
        paint.setStyle(Paint.Style.FILL);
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

    /** 真实文件数量。 */
    public void setCount(int n) {
        count = Math.max(0, n);
        invalidate();
    }

    /** 展开/收起。 */
    public void setOpen(boolean on) {
        target = on ? 1f : 0f;
        postInvalidateOnAnimation();
    }

    @Override
    public boolean onTouchEvent(@NonNull android.view.MotionEvent e) {
        if (e.getActionMasked() != android.view.MotionEvent.ACTION_UP) return true;
        if (!OxEffect.shouldDraw("fan_preview", isShown())) return false;
        int idx = hitTest(e.getX(), e.getY());
        if (idx >= 0 && onPick != null) onPick.onPick(idx);
        return true;
    }

    /** 命中哪个扇叶；没命中返回 -1。 */
    private int hitTest(float x, float y) {
        if (count <= 0 || open < 0.5f) return -1;
        float cx = getWidth() / 2f, cy = getHeight() * 0.86f;
        float r = Math.min(getWidth(), getHeight()) * RADIUS_RATIO;
        float dist = (float) Math.hypot(x - cx, y - cy);
        if (dist > r * 1.25f || dist < r * 0.35f) return -1;
        double angle = Math.toDegrees(Math.atan2(y - cy, x - cx));
        // 扇形朝上：-90 度是正上方。
        double rel = angle + 90;
        if (rel < -SPREAD_DEG / 2f || rel > SPREAD_DEG / 2f) return -1;
        double step = count == 1 ? 0 : SPREAD_DEG / (count - 1);
        int idx = count == 1 ? 0 : (int) Math.round((rel + SPREAD_DEG / 2f) / step);
        return Math.max(0, Math.min(count - 1, idx));
    }

    @Override
    protected void onDraw(@NonNull Canvas canvas) {
        super.onDraw(canvas);
        if (!OxEffect.shouldDraw("fan_preview", isShown() && running)) return;
        if (count <= 0) return;

        long now = SystemClock.uptimeMillis();
        if (lastFrame != 0 && now - lastFrame < FRAME_MS) {
            postInvalidateOnAnimation();
            return;
        }
        lastFrame = now;

        open += (target - open) * 0.22f;
        if (Math.abs(target - open) < 0.01f) open = target;
        if (open <= 0.01f) return;

        float cx = getWidth() / 2f, cy = getHeight() * 0.86f;
        float r = Math.min(getWidth(), getHeight()) * RADIUS_RATIO * open;
        float step = count == 1 ? 0 : SPREAD_DEG / (count - 1);
        for (int i = 0; i < count; i++) {
            double a = Math.toRadians(-90 - SPREAD_DEG / 2f + i * step);
            float x = cx + (float) Math.cos(a) * r;
            float y = cy + (float) Math.sin(a) * r;
            paint.setAlpha(120 + (i % 3) * 45);
            canvas.drawCircle(x, y, r * 0.16f, paint);
        }
        if (open != target) postInvalidateOnAnimation();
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
