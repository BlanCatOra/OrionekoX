package org.telegram.ox.ui.shell;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.os.SystemClock;
import android.view.View;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

/**
 * Agent/照片海报的固定文字与图片缓缩放（LB17）。
 *
 * <p>图片随缩放变化，文字大小固定不变——这是海报的基本要求：字不能跟着
 * 图片一起放大缩小，否则小图看不清、大图挤爆。
 *
 * <p>缓缩放：缩放值用插值逼近目标，不瞬变。文字始终按原始尺寸绘制。
 */
public final class OxPosterZoomView extends View {

    private static final long FRAME_MS = 33;
    /** 缩放逼近速度。 */
    private static final float EASE = 0.18f;
    /** 缩放范围。 */
    private static final float MIN_SCALE = 0.6f;
    private static final float MAX_SCALE = 2.4f;

    private final Paint text = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Paint frame = new Paint(Paint.ANTI_ALIAS_FLAG);
    @Nullable private android.graphics.Bitmap image;
    private String caption = "";
    private float scale = 1f;
    private float target = 1f;
    private long lastFrame;
    private boolean running;

    public OxPosterZoomView(@NonNull Context context) {
        super(context);
        float d = getResources().getDisplayMetrics().density;
        text.setColor(0xFFFFFFFF);
        text.setTextSize(15f * getResources().getDisplayMetrics().scaledDensity);
        text.setTypeface(org.telegram.ox.ui.font.OxFonts.medium(context));
        frame.setColor(0x22FFFFFF);
        frame.setStyle(Paint.Style.STROKE);
        frame.setStrokeWidth(1f * d);
        setLayerType(LAYER_TYPE_SOFTWARE, null);
    }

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

    /** 自有素材。 */
    public void setImage(@Nullable android.graphics.Bitmap bmp) {
        image = bmp;
        invalidate();
    }

    /** 固定文字。不随缩放变化。 */
    public void setCaption(@NonNull String s) {
        caption = s;
        invalidate();
    }

    /** 设置缩放目标。夹在 0.6–2.4 之间。 */
    public void setScale(float s) {
        target = Math.max(MIN_SCALE, Math.min(MAX_SCALE, s));
        postInvalidateOnAnimation();
    }

    @Override
    protected void onDraw(@NonNull Canvas canvas) {
        super.onDraw(canvas);
        if (!OxEffect.shouldDraw("poster_zoom", isShown() && running)) return;

        long now = SystemClock.uptimeMillis();
        if (lastFrame != 0 && now - lastFrame < FRAME_MS) {
            postInvalidateOnAnimation();
            return;
        }
        lastFrame = now;

        scale += (target - scale) * EASE;
        if (Math.abs(target - scale) < 0.002f) scale = target;

        int w = getWidth(), h = getHeight();
        float d = getResources().getDisplayMetrics().density;
        // 图片区：底部留出文字带。
        float textBand = 44f * d;
        float imgH = h - textBand;

        canvas.save();
        // 以中心为锚点缩放。
        canvas.translate(w / 2f, imgH / 2f);
        canvas.scale(scale, scale);
        canvas.translate(-w / 2f, -imgH / 2f);
        if (image != null) {
            android.graphics.RectF dst = new android.graphics.RectF(0, 0, w, imgH);
            canvas.drawBitmap(image, null, dst, null);
        } else {
            canvas.drawRect(0, 0, w, imgH, frame);
        }
        canvas.restore();

        // 文字：固定尺寸，不参与缩放。
        if (!caption.isEmpty()) {
            canvas.drawText(caption, 16f * d, h - 16f * d, text);
        }
        if (scale != target) postInvalidateOnAnimation();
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
