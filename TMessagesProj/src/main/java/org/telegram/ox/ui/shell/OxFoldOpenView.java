package org.telegram.ox.ui.shell;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.os.SystemClock;
import android.view.View;

import androidx.annotation.NonNull;

/**
 * 折纸展开（LB10 / LB32）。
 *
 * <p>信件/拍立得的可选开场：一条折痕从上往下展开，折到一半时纸面
 * 翻过来。{@link #play()} 触发一次，{@link #skip()} 立即结束——用户
 * 不想看动画时不该被卡住。
 */
public final class OxFoldOpenView extends View {

    private static final long FRAME_MS = 33;
    private static final long FOLD_MS = 900;

    private final Paint crease = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Paint paper = new Paint(Paint.ANTI_ALIAS_FLAG);
    private long start;
    private long lastFrame;
    private boolean running;

    public OxFoldOpenView(@NonNull Context context) {
        super(context);
        crease.setColor(0x66FFFFFF);
        crease.setStrokeWidth(1.5f * getResources().getDisplayMetrics().density);
        paper.setColor(0x1AFFFFFF);
        setLayerType(LAYER_TYPE_SOFTWARE, null);
    }

    public void setRunning(boolean on) {
        if (running == on) return;
        running = on;
        if (!on) invalidate();
    }

    /** 开始一次折纸展开。 */
    public void play() {
        start = SystemClock.uptimeMillis();
        lastFrame = 0;
        postInvalidateOnAnimation();
    }

    /** 立即结束。用户点「跳过」或普通打开时调。 */
    public void skip() {
        start = 0;
        invalidate();
    }

    @Override
    protected void onDraw(@NonNull Canvas canvas) {
        super.onDraw(canvas);
        if (!OxEffect.shouldDraw("fold_open", isShown() && running)) return;
        if (start == 0) return;

        long now = SystemClock.uptimeMillis();
        if (lastFrame != 0 && now - lastFrame < FRAME_MS) {
            postInvalidateOnAnimation();
            return;
        }
        lastFrame = now;

        float t = (now - start) / (float) FOLD_MS;
        if (t > 1f) {
            start = 0;
            return;
        }
        int w = getWidth(), h = getHeight();
        // 折痕从上往下走。
        float y = t * h;
        canvas.drawLine(0, y, w, y, crease);
        // 折过的部分留一层淡纸色，越往下越淡。
        paper.setAlpha((int) (26 * (1f - t)));
        canvas.drawRect(0, 0, w, y, paper);
        postInvalidateOnAnimation();
    }
}
