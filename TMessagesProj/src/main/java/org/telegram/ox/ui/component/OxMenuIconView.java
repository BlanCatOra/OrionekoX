package org.telegram.ox.ui.component;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.util.AttributeSet;
import android.view.View;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

/**
 * P8-1：汉堡图标变叉——progress 0→1 驱动三条线。
 *
 * <p><b>动画</b>：
 * <ul>
 *   <li>progress 0：三条水平线（汉堡）</li>
 *   <li>progress 1：上线下移并旋转 +45°，下线上移并旋转 -45°，中线 alpha → 0</li>
 * </ul>
 *
 * <p><b>为什么自己画</b>：用三条 View 做旋转 + 位移要三个动画器，还要同步；
 * 一个 onDraw 里按 progress 算坐标更简单，也不会错帧。
 */
public class OxMenuIconView extends View {

    /** 线宽（dp）。 */
    private static final float STROKE_DP = 1.8f;
    /** 线长占视图宽度的比例。 */
    private static final float LINE_WIDTH_RATIO = 0.62f;
    /** 三条线的垂直间距（占视图高度的比例）。 */
    private static final float GAP_RATIO = 0.22f;

    @NonNull private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
    /** 0 = 汉堡，1 = 叉。 */
    private float progress;
    private int color = 0xFF1A1A1A;

    public OxMenuIconView(@NonNull Context context) {
        super(context);
        init();
    }

    public OxMenuIconView(@NonNull Context context, @Nullable AttributeSet attrs) {
        super(context, attrs);
        init();
    }

    public OxMenuIconView(@NonNull Context context, @Nullable AttributeSet attrs,
                          int defStyleAttr) {
        super(context, attrs, defStyleAttr);
        init();
    }

    private void init() {
        paint.setStyle(Paint.Style.STROKE);
        paint.setStrokeCap(Paint.Cap.ROUND);
        paint.setStrokeWidth(dp(STROKE_DP));
        paint.setColor(color);
        setClickable(true);
    }

    /** 设进度（0-1）。 */
    public void setProgress(float p) {
        float next = Math.max(0f, Math.min(1f, p));
        if (Math.abs(next - progress) < 0.001f) return;
        progress = next;
        invalidate();
    }

    /** 当前进度。 */
    public float progress() {
        return progress;
    }

    /** 设颜色。 */
    public void setIconColor(int c) {
        color = c;
        paint.setColor(c);
        invalidate();
    }

    /** 当前颜色。 */
    public int iconColor() {
        return color;
    }

    @Override
    protected void onDraw(@NonNull Canvas canvas) {
        super.onDraw(canvas);
        int w = getWidth();
        int h = getHeight();
        if (w <= 0 || h <= 0) return;

        float cx = w / 2f;
        float cy = h / 2f;
        float half = w * LINE_WIDTH_RATIO / 2f;
        float gap = h * GAP_RATIO;

        // 三条线在 progress=0 时的 y
        float yTop = cy - gap;
        float yMid = cy;
        float yBot = cy + gap;

        // progress=1 时上下线都收到中心
        float yTopEnd = cy;
        float yBotEnd = cy;

        float yT = lerp(yTop, yTopEnd, progress);
        float yB = lerp(yBot, yBotEnd, progress);

        // 旋转角：上线 +45°，下线 -45°
        float angle = 45f * progress;

        // 上线
        drawRotatedLine(canvas, cx, yT, half, angle);
        // 下线
        drawRotatedLine(canvas, cx, yB, half, -angle);
        // 中线：alpha 1 → 0
        int midAlpha = (int) (255 * (1f - progress));
        if (midAlpha > 0) {
            int saved = paint.getAlpha();
            paint.setAlpha(midAlpha);
            canvas.drawLine(cx - half, yMid, cx + half, yMid, paint);
            paint.setAlpha(saved);
        }
    }

    /** 画一条以 (cx, cy) 为中心、旋转 angle 度的线。 */
    private void drawRotatedLine(@NonNull Canvas canvas, float cx, float cy,
                                 float half, float angleDeg) {
        double rad = Math.toRadians(angleDeg);
        float dx = (float) (Math.cos(rad) * half);
        float dy = (float) (Math.sin(rad) * half);
        canvas.drawLine(cx - dx, cy - dy, cx + dx, cy + dy, paint);
    }

    /** 线性插值。 */
    private static float lerp(float a, float b, float t) {
        return a + (b - a) * t;
    }

    /** dp 转 px。 */
    private float dp(float v) {
        return v * getResources().getDisplayMetrics().density;
    }
}
