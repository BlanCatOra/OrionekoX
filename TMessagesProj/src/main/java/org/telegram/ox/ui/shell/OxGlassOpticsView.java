package org.telegram.ox.ui.shell;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.LinearGradient;
import android.graphics.Paint;
import android.graphics.RadialGradient;
import android.graphics.Shader;
import android.view.View;

import androidx.annotation.NonNull;

/**
 * 玻璃光学分层样本（LB47 / LB48 / LB52）。
 *
 * <p>把玻璃拆成四层分别可调：法线（边缘明暗）、深度（厚度色）、菲涅耳
 * （掠射角高光）、色散（边缘彩边）。每层独立开关，关掉就不画那一层。
 *
 * <p>静态绘制：样本不需要逐帧，只在参数变化时重绘。前景文字永远压在
 * 这层之上，不被染色。
 */
public final class OxGlassOpticsView extends View {

    /** 各层开关。 */
    public boolean normal = true;
    public boolean depth = true;
    public boolean fresnel = true;
    public boolean dispersion = true;

    private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private float radius = 18f;

    public OxGlassOpticsView(@NonNull Context context) {
        super(context);
        setLayerType(LAYER_TYPE_SOFTWARE, null);
    }

    /** 圆角半径，跟宿主卡片一致。 */
    public void setRadius(float dp) {
        radius = dp;
        invalidate();
    }

    @Override
    protected void onDraw(@NonNull Canvas canvas) {
        super.onDraw(canvas);
        if (!OxEffect.shouldDraw("glass_optics", isShown())) return;

        int w = getWidth(), h = getHeight();
        float r = radius * getResources().getDisplayMetrics().density;

        // 法线：左上亮、右下暗，模拟斜射光。
        if (normal) {
            paint.setShader(new LinearGradient(0, 0, w, h,
                    new int[]{0x22FFFFFF, 0x00FFFFFF, 0x18000000},
                    new float[]{0f, 0.5f, 1f}, Shader.TileMode.CLAMP));
            canvas.drawRoundRect(0, 0, w, h, r, r, paint);
            paint.setShader(null);
        }
        // 深度：底部略厚，颜色更深。
        if (depth) {
            paint.setShader(new LinearGradient(0, 0, 0, h,
                    new int[]{0x00000000, 0x14000000},
                    new float[]{0.55f, 1f}, Shader.TileMode.CLAMP));
            canvas.drawRoundRect(0, 0, w, h, r, r, paint);
            paint.setShader(null);
        }
        // 菲涅耳：边缘一圈亮，掠射角高光。
        if (fresnel) {
            paint.setStyle(Paint.Style.STROKE);
            paint.setStrokeWidth(1.2f * getResources().getDisplayMetrics().density);
            paint.setShader(new LinearGradient(0, 0, w, h,
                    new int[]{0x55FFFFFF, 0x11FFFFFF, 0x44FFFFFF},
                    new float[]{0f, 0.5f, 1f}, Shader.TileMode.CLAMP));
            canvas.drawRoundRect(0, 0, w, h, r, r, paint);
            paint.setShader(null);
            paint.setStyle(Paint.Style.FILL);
        }
        // 色散：边缘极淡的彩边，只在一角。
        if (dispersion) {
            paint.setShader(new RadialGradient(w * 0.85f, h * 0.15f,
                    Math.max(w, h) * 0.45f,
                    new int[]{0x18FF7BD8, 0x0000D0FF},
                    new float[]{0f, 1f}, Shader.TileMode.CLAMP));
            canvas.drawRoundRect(0, 0, w, h, r, r, paint);
            paint.setShader(null);
        }
    }
}
