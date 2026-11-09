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

        // 两个效果共用这个绘制层，但语义不同（LB47 / LB48）：
        // - glass_optics：法线、深度、菲涅耳、色散（光学分层）
        // - ox_glass：厚度、粗糙度、背景采样（玻璃物体样本）
        // 原来只认 glass_optics，ox_glass 注册了却没有任何引用方——
        // 用户开了「Ox 玻璃样本」什么都不发生。
        boolean optics = OxEffect.shouldDraw("glass_optics", isShown());
        boolean sample = OxEffect.shouldDraw("ox_glass", isShown());
        if (!optics && !sample) return;

        if (sample) {
            drawGlassSample(canvas);
            if (!optics) return;
        }
        if (!optics) return;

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

    /**
     * Ox 玻璃样本的绘制（LB48）。
     *
     * <p>跟光学分层不是一回事：这里画的是「一块玻璃物体」的三件事——
     * 厚度（上下渐变越靠边越厚）、粗糙度（细密噪点）、背景采样（把
     * 背后的颜色按比例透上来）。
     *
     * <p>静态绘制，不跑动画：LB48 要求「静态回退」，减动效时也应该能看。
     */
    private void drawGlassSample(@NonNull Canvas canvas) {
        int w = getWidth(), h = getHeight();
        float r = radius * getResources().getDisplayMetrics().density;
        float d = getResources().getDisplayMetrics().density;

        // 背景采样：极淡的冷色透上来，模拟玻璃把背后环境色带上来。
        paint.setShader(new LinearGradient(0, 0, 0, h,
                new int[]{0x0A9FD8E8, 0x06C8EF6A, 0x0A9FD8E8},
                new float[]{0f, 0.5f, 1f}, Shader.TileMode.CLAMP));
        canvas.drawRoundRect(0, 0, w, h, r, r, paint);
        paint.setShader(null);

        // 厚度：四边内收一圈，越靠边越暗，像玻璃边缘的厚度。
        paint.setStyle(Paint.Style.STROKE);
        paint.setStrokeWidth(2.4f * d);
        paint.setShader(new LinearGradient(0, 0, w, h,
                new int[]{0x1CFFFFFF, 0x08000000, 0x1CFFFFFF},
                new float[]{0f, 0.5f, 1f}, Shader.TileMode.CLAMP));
        canvas.drawRoundRect(1.2f * d, 1.2f * d,
                w - 1.2f * d, h - 1.2f * d, r, r, paint);
        paint.setShader(null);
        paint.setStyle(Paint.Style.FILL);

        // 粗糙度：细密噪点，固定种子保证每次画一样（静态回退）。
        java.util.Random rng = new java.util.Random(0x1A5L);
        paint.setColor(0x0CFFFFFF);
        int dots = Math.max(24, (w * h) / 5200);
        for (int i = 0; i < dots; i++) {
            float x = rng.nextFloat() * w;
            float y = rng.nextFloat() * h;
            canvas.drawCircle(x, y, 0.7f * d, paint);
        }
    }
}
