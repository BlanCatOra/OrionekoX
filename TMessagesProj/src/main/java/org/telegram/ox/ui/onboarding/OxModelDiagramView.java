package org.telegram.ox.ui.onboarding;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.graphics.Path;
import android.graphics.RectF;
import android.view.View;

import androidx.annotation.NonNull;

/**
 * A-03：Ox Model 介绍页的示意图。
 *
 * <p>一个手机轮廓，里面三个同心圆环 + 中心齿轮，表达「模型跑在设备内部」。
 * 自绘，不用图片资源——省 APK 体积，也能跟着皮肤换色。
 *
 * <p>为什么不放真实截图：A-03 要求「纯介绍页」，放截图会让用户以为要点。
 * 抽象示意图明确表达「这是说明，不是操作」。
 */
public class OxModelDiagramView extends View {

    @NonNull private final Paint stroke = new Paint(Paint.ANTI_ALIAS_FLAG);
    @NonNull private final Paint fill = new Paint(Paint.ANTI_ALIAS_FLAG);
    @NonNull private final Path gear = new Path();
    @NonNull private final RectF phone = new RectF();

    private int accent = 0xFFC8EF6A;
    private int surface = 0xFFF5F2EA;
    private int muted = 0xFF666D60;

    public OxModelDiagramView(@NonNull Context context) {
        super(context);
        stroke.setStyle(Paint.Style.STROKE);
        fill.setStyle(Paint.Style.FILL);
        setLayerType(LAYER_TYPE_SOFTWARE, null);
    }

    /** 设置配色。 */
    public void setColors(int accent, int surface, int muted) {
        this.accent = accent;
        this.surface = surface;
        this.muted = muted;
        invalidate();
    }

    @Override
    protected void onDraw(@NonNull Canvas canvas) {
        super.onDraw(canvas);
        final float w = getWidth();
        final float h = getHeight();
        if (w <= 0 || h <= 0) return;

        // 手机轮廓：居中，宽高比 0.5（像真机），圆角 18dp。
        final float phoneH = Math.min(h * 0.92f, w * 1.6f);
        final float phoneW = phoneH * 0.5f;
        final float cx = w / 2f;
        final float cy = h / 2f;
        phone.set(cx - phoneW / 2f, cy - phoneH / 2f,
                cx + phoneW / 2f, cy + phoneH / 2f);

        // 机身：描边，不填充——留白更像示意图。
        stroke.setColor(muted);
        stroke.setStrokeWidth(dp(1.6f));
        canvas.drawRoundRect(phone, dp(18f), dp(18f), stroke);

        // 屏幕内区：轻微填充，让「内部」有层次。
        RectF screen = new RectF(phone);
        screen.inset(dp(5f), dp(5f));
        fill.setColor((surface & 0xFFFFFF) | 0x14000000);
        canvas.drawRoundRect(screen, dp(14f), dp(14f), fill);

        // 三个同心圆环：从外到内，alpha 递减，表达「层层收敛到模型」。
        final float maxR = Math.min(screen.width(), screen.height()) * 0.38f;
        for (int i = 0; i < 3; i++) {
            float r = maxR * (1f - i * 0.26f);
            stroke.setColor((accent & 0xFFFFFF) | ((0x40 - i * 0x10) << 24));
            stroke.setStrokeWidth(dp(1.4f));
            canvas.drawCircle(cx, cy, r, stroke);
        }

        // 中心齿轮：8 齿，用 Path 画。
        final float gearR = maxR * 0.30f;
        buildGear(cx, cy, gearR, gearR * 0.28f, 8);
        fill.setColor(accent);
        canvas.drawPath(gear, fill);

        // 齿轮中心孔：挖一个背景色的圆，让齿轮看起来是环。
        fill.setColor((surface & 0xFFFFFF) | 0xFF000000);
        canvas.drawCircle(cx, cy, gearR * 0.34f, fill);

        // 底部小圆点：三个，暗示「多个 Agent」。
        final float dotR = dp(2.4f);
        final float dotY = phone.bottom - dp(12f);
        for (int i = -1; i <= 1; i++) {
            fill.setColor(i == 0 ? accent : ((muted & 0xFFFFFF) | 0x80000000));
            canvas.drawCircle(cx + i * dp(9f), dotY, dotR, fill);
        }
    }

    /** 画一个 n 齿齿轮。 */
    private void buildGear(float cx, float cy, float outerR, float toothH, int teeth) {
        gear.reset();
        final int steps = teeth * 4;
        for (int i = 0; i < steps; i++) {
            double angle = 2 * Math.PI * i / steps - Math.PI / 2;
            // 每 4 步一个周期：外-外-内-内，形成方齿。
            float r = (i % 4 < 2) ? outerR : outerR - toothH;
            float x = cx + (float) (Math.cos(angle) * r);
            float y = cy + (float) (Math.sin(angle) * r);
            if (i == 0) gear.moveTo(x, y);
            else gear.lineTo(x, y);
        }
        gear.close();
    }

    private float dp(float value) {
        return value * getResources().getDisplayMetrics().density;
    }
}
