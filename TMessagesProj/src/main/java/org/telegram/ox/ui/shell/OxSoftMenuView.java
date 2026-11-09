package org.telegram.ox.ui.shell;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.os.SystemClock;
import android.view.View;

import androidx.annotation.NonNull;

/**
 * 柔光快捷菜单（LB24 / LB25）。
 *
 * <p>菜单项从锚点交错展开，每项延迟 40ms，收回时倒序。屏幕边缘自动
 * 避让：靠近右边就往左展开，靠近底部就往上展开。
 *
 * <p>可立即取消：{@link #cancel()} 停止展开并立即收起，不等动画走完。
 * 文字标签始终显示，不靠图标猜。
 */
public final class OxSoftMenuView extends View {

    private static final long FRAME_MS = 33;
    /** 每项延迟。 */
    private static final long STAGGER_MS = 40;
    /** 单项展开时长。 */
    private static final long ITEM_MS = 220;
    /** 项半径（dp）。 */
    private static final float ITEM_R_DP = 22f;
    /** 项间距（dp）。 */
    private static final float GAP_DP = 12f;

    /** 点击回调。 */
    public interface OnPick {
        void onPick(int index);
    }

    private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Paint text = new Paint(Paint.ANTI_ALIAS_FLAG);
    private String[] labels = new String[0];
    private long start;
    private long lastFrame;
    private boolean running;
    private boolean open;
    private float anchorX, anchorY;
    private OnPick onPick;
    private float itemR, gap;

    public OxSoftMenuView(@NonNull Context context) {
        super(context);
        float d = getResources().getDisplayMetrics().density;
        itemR = ITEM_R_DP * d;
        gap = GAP_DP * d;
        paint.setColor(0xE62A2E2B);
        text.setColor(0xFFF2F0E8);
        text.setTextSize(11f * getResources().getDisplayMetrics().scaledDensity);
        text.setTextAlign(Paint.Align.CENTER);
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

    /** 设置菜单项。 */
    public void setLabels(@NonNull String[] next) {
        labels = next.clone();
        invalidate();
    }

    /** 从锚点展开。 */
    public void show(float x, float y) {
        anchorX = x;
        anchorY = y;
        open = true;
        start = SystemClock.uptimeMillis();
        lastFrame = 0;
        postInvalidateOnAnimation();
    }

    /** 立即收起，不等动画。 */
    public void cancel() {
        open = false;
        start = 0;
        invalidate();
    }

    /**
     * 菜单效果是否开启（LB24 / LB25）。
     *
     * <p>两个效果共用这个绘制层：
     * - soft_menu：柔光快捷菜单（LB24）
     * - stagger_menu：交错展开菜单（LB25）
     *
     * <p>原来只认 soft_menu，stagger_menu 注册了却没有任何引用方——
     * 用户开了「交错展开菜单」什么都不发生。交错逻辑本来就在这个类里
     * （STAGGER_MS 每项晚 40ms），只是没接上 id。
     */
    /** 菜单效果是否开启（公开，宿主判断要不要回退到普通网格）。 */
    public boolean menuEnabled() {
        return menuEffectOn();
    }

    private boolean menuEffectOn() {
        // 用 enabled() 不用 shouldDraw()：后者还看 isShown()，而层在构造期
        // 是 GONE，isShown() 为 false——菜单永远判成「没开」，宿主回退到
        // 普通网格（实测点更多弹出的是网格菜单，不是柔光菜单）。
        // 开关状态是用户意图，和当前是否可见无关。
        return OxEffect.enabled("soft_menu") || OxEffect.enabled("stagger_menu");
    }

    /** 展开方向：靠右往左，靠底往上。 */
    private float dirX() {
        return anchorX > getWidth() * 0.6f ? -1f : 1f;
    }

    private float dirY() {
        return anchorY > getHeight() * 0.6f ? -1f : 1f;
    }

    @Override
    public boolean onTouchEvent(@NonNull android.view.MotionEvent e) {
        if (e.getActionMasked() != android.view.MotionEvent.ACTION_UP) return true;
        if (!open || !menuEffectOn()) return false;
        for (int i = 0; i < labels.length; i++) {
            float[] p = itemPos(i);
            if (Math.hypot(e.getX() - p[0], e.getY() - p[1]) <= itemR * 1.3f) {
                if (onPick != null) onPick.onPick(i);
                return true;
            }
        }
        return true;
    }

    /** 第 i 项的位置。 */
    private float[] itemPos(int i) {
        float step = itemR * 2 + gap;
        return new float[]{anchorX + dirX() * step * (i + 1), anchorY + dirY() * step * 0.35f * (i + 1)};
    }

    @Override
    protected void onDraw(@NonNull Canvas canvas) {
        super.onDraw(canvas);
        if (!menuEffectOn() || !running) return;
        if (!open || labels.length == 0) return;

        long now = SystemClock.uptimeMillis();
        if (lastFrame != 0 && now - lastFrame < FRAME_MS) {
            postInvalidateOnAnimation();
            return;
        }
        lastFrame = now;

        boolean animating = false;
        for (int i = 0; i < labels.length; i++) {
            // 交错：每项晚 40ms 开始。
            long elapsed = now - start - i * STAGGER_MS;
            float t = elapsed <= 0 ? 0f : Math.min(1f, elapsed / (float) ITEM_MS);
            if (t < 1f) animating = true;
            if (t <= 0f) continue;
            float[] p = itemPos(i);
            // 从锚点滑到目标位置。
            float x = anchorX + (p[0] - anchorX) * t;
            float y = anchorY + (p[1] - anchorY) * t;
            paint.setAlpha((int) (230 * t));
            canvas.drawCircle(x, y, itemR * (0.6f + 0.4f * t), paint);
            text.setAlpha((int) (255 * t));
            canvas.drawText(labels[i], x, y + text.getTextSize() * 0.35f, text);
        }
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
