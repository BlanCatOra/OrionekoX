package org.telegram.ox.ui.shell;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.view.View;

import androidx.annotation.NonNull;

/**
 * 外观画廊的 ASCII 镜片滤镜（LB45）。
 *
 * <p>在预览样本上盖一层字符网格，模拟「透过字符看」的效果。只作用于
 * 预览，不改正文、不改终端字形——这是硬约束。
 *
 * <p>网格密度固定，不随内容变化，避免看起来像乱码。
 */
public final class OxAsciiLensView extends View {

    /** 网格间距（dp）。 */
    private static final float STEP_DP = 11f;
    /** 字符集：由疏到密。 */
    private static final char[] RAMP = " ·:+*#".toCharArray();

    private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private float step;

    public OxAsciiLensView(@NonNull Context context) {
        super(context);
        paint.setColor(0x66C8EF6A);
        paint.setTypeface(org.telegram.ox.ui.font.OxFonts.mono());
        step = STEP_DP * getResources().getDisplayMetrics().density;
        paint.setTextSize(step * 0.85f);
        setLayerType(LAYER_TYPE_SOFTWARE, null);
    }

    @Override
    protected void onDraw(@NonNull Canvas canvas) {
        super.onDraw(canvas);
        if (!OxEffect.shouldDraw("ascii_lens", isShown())) return;

        int w = getWidth(), h = getHeight();
        int cols = Math.max(1, (int) (w / step));
        int rows = Math.max(1, (int) (h / step));
        for (int r = 0; r < rows; r++) {
            for (int c = 0; c < cols; c++) {
                // 用坐标做伪随机，保证同一位置字符稳定不闪。
                int hash = (c * 73856093) ^ (r * 19349663);
                char glyph = RAMP[Math.abs(hash) % RAMP.length];
                if (glyph == ' ') continue;
                canvas.drawText(String.valueOf(glyph),
                        c * step + step * 0.15f,
                        r * step + step * 0.8f, paint);
            }
        }
    }
}
