package org.telegram.ox.ui.shell;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.os.SystemClock;
import android.view.View;

import androidx.annotation.NonNull;

import org.telegram.ox.ui.font.OxFonts;

/**
 * 字符雨壁纸（LB49 / LB07 的共用绘制层）。
 *
 * <p>只画在壁纸层，永远不覆盖正文：{@code shouldDraw} 不满足时直接
 * 返回，画布上什么都不留。
 *
 * <p>预算控制：列数按宽度算、每列一个下落速度、帧率上限 30fps。后台
 * 或不可见时停绘，不烧电。
 */
public final class OxCharRainView extends View {

    /** 帧间隔：30fps 足够，省电。 */
    private static final long FRAME_MS = 33;

    /** 字符集：半角可见字符，避免中文宽度不一致。 */
    private static final char[] GLYPHS =
            "01ｱｲｳｴｵｶｷｸｹｺｻｼｽｾｿﾀﾁﾂﾃﾄﾅﾆﾇﾈﾉ".toCharArray();

    private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private float[] drops;
    private float[] speeds;
    private int columns;
    private float cellW;
    private float cellH;
    private long lastFrame;
    private boolean running;

    public OxCharRainView(@NonNull Context context) {
        super(context);
        paint.setTypeface(OxFonts.mono());
        paint.setTextSize(14f * getResources().getDisplayMetrics().scaledDensity);
        paint.setColor(0xFF7BD86A);
        setLayerType(LAYER_TYPE_SOFTWARE, null);
    }

    @Override
    protected void onSizeChanged(int w, int h, int oldw, int oldh) {
        super.onSizeChanged(w, h, oldw, oldh);
        cellW = paint.measureText("0");
        if (cellW <= 0) cellW = 8f;
        cellH = paint.getTextSize() * 1.15f;
        columns = Math.max(1, (int) (w / cellW));
        drops = new float[columns];
        speeds = new float[columns];
        for (int i = 0; i < columns; i++) {
            drops[i] = -(float) (Math.random() * h);
            speeds[i] = cellH * (0.6f + (float) Math.random() * 0.9f);
        }
    }

    /** 开始/停止绘制。宿主在 onResume/onPause 里调。 */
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

    @Override
    protected void onDraw(@NonNull Canvas canvas) {
        super.onDraw(canvas);
        // 开关、减少动态、可见性任一不满足就不画。
        if (!OxEffect.shouldDraw("char_rain", isShown() && running)) return;
        if (drops == null || columns == 0) return;

        long now = SystemClock.uptimeMillis();
        if (lastFrame != 0 && now - lastFrame < FRAME_MS) {
            postInvalidateOnAnimation();
            return;
        }
        lastFrame = now;

        int h = getHeight();
        for (int i = 0; i < columns; i++) {
            float y = drops[i];
            if (y > 0 && y < h) {
                char glyph = GLYPHS[(int) ((y / cellH + i) % GLYPHS.length)];
                canvas.drawText(String.valueOf(glyph), i * cellW, y, paint);
            }
            drops[i] = y + speeds[i];
            if (drops[i] > h + cellH * 4) {
                drops[i] = -(float) (Math.random() * cellH * 20);
                speeds[i] = cellH * (0.6f + (float) Math.random() * 0.9f);
            }
        }
        postInvalidateOnAnimation();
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
