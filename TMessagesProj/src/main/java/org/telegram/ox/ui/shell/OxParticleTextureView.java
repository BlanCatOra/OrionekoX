package org.telegram.ox.ui.shell;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.view.View;

import androidx.annotation.NonNull;

/**
 * 外观画廊的粒子纹理样本（LB09）。
 *
 * <p>静态纹理：固定种子的散点，不逐帧重绘。按可见性绘制——不可见时
 * onDraw 直接 return，不消耗 CPU。
 *
 * <p>种子固定，所以每次进页面纹理一样，不会闪。
 */
public final class OxParticleTextureView extends View {

    /** 纹理点数量。 */
    private static final int DOTS = 96;
    /** 固定种子：同一套纹理每次一致。 */
    private static final long SEED = 0x10C0FFEEL;

    private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private float[] xs, ys, rs;

    public OxParticleTextureView(@NonNull Context context) {
        super(context);
        paint.setColor(0x55C8EF6A);
        setLayerType(LAYER_TYPE_SOFTWARE, null);
    }

    @Override
    protected void onSizeChanged(int w, int h, int o, int oh) {
        super.onSizeChanged(w, h, o, oh);
        java.util.Random rng = new java.util.Random(SEED);
        xs = new float[DOTS];
        ys = new float[DOTS];
        rs = new float[DOTS];
        for (int i = 0; i < DOTS; i++) {
            xs[i] = rng.nextFloat() * w;
            ys[i] = rng.nextFloat() * h;
            rs[i] = 0.8f + rng.nextFloat() * 1.8f;
        }
    }

    @Override
    protected void onDraw(@NonNull Canvas canvas) {
        super.onDraw(canvas);
        if (!OxEffect.shouldDraw("particle_texture", isShown())) return;
        if (xs == null) return;
        for (int i = 0; i < DOTS; i++) {
            canvas.drawCircle(xs[i], ys[i], rs[i], paint);
        }
    }
}
