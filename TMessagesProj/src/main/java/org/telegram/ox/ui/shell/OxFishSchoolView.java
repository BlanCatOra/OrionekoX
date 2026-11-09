package org.telegram.ox.ui.shell;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.os.SystemClock;
import android.view.View;

import androidx.annotation.NonNull;

/**
 * 字符鱼群壁纸（LB07）。
 *
 * <p>一群字符沿噪声方向游动，触点会惊散附近的鱼。只画在壁纸层，正文
 * 压在上面时不受影响。
 *
 * <p>预算：鱼数按面积算并封顶 64；30fps；不可见或关闭立即停。
 * {@link #setPaused} 可手动暂停，暂停时保持最后一帧（静帧）。
 */
public final class OxFishSchoolView extends View {

    private static final long FRAME_MS = 33;
    /** 鱼数上限。 */
    private static final int MAX_FISH = 64;
    /** 每 12000 平方像素一条鱼。 */
    private static final int AREA_PER_FISH = 12000;
    /** 触点惊散半径。 */
    private static final float SCARE_RADIUS = 140f;

    private static final char[] GLYPHS = "‹›«»<>~-".toCharArray();

    private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private float[] px, py, vx, vy;
    private int count;
    private long lastFrame;
    private boolean running;
    private boolean paused;
    private float touchX = -1, touchY = -1;

    public OxFishSchoolView(@NonNull Context context) {
        super(context);
        paint.setColor(0x88C8EF6A);
        paint.setTextSize(13f * getResources().getDisplayMetrics().scaledDensity);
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

    /** 暂停/继续。暂停时保持静帧，不重绘。 */
    public void setPaused(boolean on) {
        if (paused == on) return;
        paused = on;
        if (!on) {
            lastFrame = 0;
            postInvalidateOnAnimation();
        }
    }

    /** 触点位置，负值表示没有触点。 */
    public void setTouch(float x, float y) {
        touchX = x;
        touchY = y;
    }

    @Override
    protected void onSizeChanged(int w, int h, int o, int oh) {
        super.onSizeChanged(w, h, o, oh);
        int want = Math.max(8, Math.min(MAX_FISH, (w * h) / AREA_PER_FISH));
        if (px == null || px.length != want) {
            px = new float[want];
            py = new float[want];
            vx = new float[want];
            vy = new float[want];
            java.util.Random rng = new java.util.Random(0x5EAF00D);
            for (int i = 0; i < want; i++) {
                px[i] = rng.nextFloat() * w;
                py[i] = rng.nextFloat() * h;
                double a = rng.nextDouble() * Math.PI * 2;
                float speed = 0.5f + rng.nextFloat() * 0.7f;
                vx[i] = (float) Math.cos(a) * speed;
                vy[i] = (float) Math.sin(a) * speed;
            }
        }
        count = want;
    }

    @Override
    protected void onDraw(@NonNull Canvas canvas) {
        super.onDraw(canvas);
        if (!OxEffect.shouldDraw("fish_school", isShown() && running)) return;
        if (px == null || count == 0) return;
        // 暂停时只画静帧，不推进。
        if (paused) {
            drawFish(canvas);
            return;
        }

        long now = SystemClock.uptimeMillis();
        if (lastFrame != 0 && now - lastFrame < FRAME_MS) {
            postInvalidateOnAnimation();
            return;
        }
        lastFrame = now;

        int w = getWidth(), h = getHeight();
        for (int i = 0; i < count; i++) {
            // 触点惊散：半径内加速远离。
            if (touchX >= 0) {
                float dx = px[i] - touchX, dy = py[i] - touchY;
                float d2 = dx * dx + dy * dy;
                if (d2 < SCARE_RADIUS * SCARE_RADIUS && d2 > 1f) {
                    float d = (float) Math.sqrt(d2);
                    vx[i] += (dx / d) * 0.35f;
                    vy[i] += (dy / d) * 0.35f;
                }
            }
            // 限速，避免惊散后越跑越快。
            float speed = (float) Math.sqrt(vx[i] * vx[i] + vy[i] * vy[i]);
            float max = 2.2f;
            if (speed > max) {
                vx[i] = vx[i] / speed * max;
                vy[i] = vy[i] / speed * max;
            }
            px[i] += vx[i];
            py[i] += vy[i];
            // 出界回绕
            if (px[i] < -8) px[i] = w + 8;
            if (px[i] > w + 8) px[i] = -8;
            if (py[i] < -8) py[i] = h + 8;
            if (py[i] > h + 8) py[i] = -8;
        }
        drawFish(canvas);
        postInvalidateOnAnimation();
    }

    /** 画当前帧。朝向由速度方向决定。 */
    private void drawFish(@NonNull Canvas canvas) {
        for (int i = 0; i < count; i++) {
            char glyph = GLYPHS[Math.abs((int) (px[i] + py[i])) % GLYPHS.length];
            canvas.drawText(String.valueOf(glyph), px[i], py[i], paint);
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
        try { setPaused(false); } catch (Throwable ignored) { }
        invalidate();
    }
}
