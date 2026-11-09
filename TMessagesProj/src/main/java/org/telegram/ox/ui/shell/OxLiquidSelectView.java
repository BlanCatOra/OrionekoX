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
    private long start;
    private long lastFrame;
    private boolean running;
    private boolean selected;

    public OxLiquidSelectView(@NonNull Context context) {
        super(context);
        liquid.setColor(0x66C8EF6A);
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
        if (!OxEffect.shouldDraw("liquid_select", isShown() && running)) return;
        if (start == 0) return;

        long now = SystemClock.uptimeMillis();
        if (lastFrame != 0 && now - lastFrame < FRAME_MS) {
            postInvalidateOnAnimation();
            return;
        }
        lastFrame = now;

        float t = (now - start) / (float) FILL_MS;
        if (t > 1f) {
            t = 1f;
            start = 0;
        }
        int w = getWidth(), h = getHeight();
        float level = selected ? h * t : h * (1f - t);
        if (level > 0) {
            canvas.drawRect(0, h - level, w, h, liquid);
        }
        if (start != 0) postInvalidateOnAnimation();
    }
}
