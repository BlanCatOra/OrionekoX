package org.telegram.ox.ui.home;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.view.View;

import androidx.annotation.NonNull;

public class OxMenuIconView extends View {

    @NonNull private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);

    /** 线宽，dp。 */
    private static final float LINE_W = 2f;
    /** 三条线之间的间距，dp。 */
    private static final float GAP = 5f;
    /** 线的长度，dp。 */
    private static final float LINE_LEN = 18f;

    private int tint = 0xFFF2F4F7;

    public OxMenuIconView(@NonNull Context context) {
        super(context);
        paint.setStyle(Paint.Style.STROKE);
        paint.setStrokeCap(Paint.Cap.ROUND);
        setClickable(false);
        setFocusable(false);
    }

    /** 设置颜色。跟顶栏其他图标用同一个 tint。 */
    public void setTint(int color) {
        if (tint == color) return;
        tint = color;
        invalidate();
    }

    @Override
    protected void onDraw(@NonNull Canvas canvas) {
        super.onDraw(canvas);
        final float w = getWidth();
        final float h = getHeight();
        if (w <= 0 || h <= 0) return;

        final float cx = w / 2f;
        final float cy = h / 2f;
        final float half = dp(LINE_LEN) / 2f;
        final float gap = dp(GAP);

        paint.setColor(tint);
        paint.setStrokeWidth(dp(LINE_W));

        // 三条横线，垂直居中。
        canvas.drawLine(cx - half, cy - gap, cx + half, cy - gap, paint);
        canvas.drawLine(cx - half, cy, cx + half, cy, paint);
        canvas.drawLine(cx - half, cy + gap, cx + half, cy + gap, paint);
    }

    private float dp(float value) {
        return value * getResources().getDisplayMetrics().density;
    }
}
