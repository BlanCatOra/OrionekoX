package org.telegram.ox.ui.onboarding;

import android.animation.ValueAnimator;
import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.graphics.Path;
import android.graphics.PathMeasure;
import android.graphics.RectF;
import android.view.View;
import android.view.animation.DecelerateInterpolator;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

public class OxCheckView extends View {

    /** 弹跳时长。 */
    private static final long BOUNCE_MS = 120L;
    /** 画勾时长。 */
    private static final long DRAW_MS = 280L;

    @NonNull private final Paint ringPaint = new Paint(Paint.ANTI_ALIAS_FLAG);
    @NonNull private final Paint fillPaint = new Paint(Paint.ANTI_ALIAS_FLAG);
    @NonNull private final Paint tickPaint = new Paint(Paint.ANTI_ALIAS_FLAG);
    @NonNull private final Path tickPath = new Path();
    @NonNull private final Path drawPath = new Path();
    @NonNull private final PathMeasure measure = new PathMeasure();
    @NonNull private final RectF ringRect = new RectF();

    private int accent = 0xFFC8EF6A;
    private int surface = 0xFFFFFFFF;
    private int accentOn = 0xFF1A1A12;

    private boolean checked;
    /** 勾的绘制进度 0..1。 */
    private float drawProgress;
    /** 弹跳缩放 0.92..1.0。 */
    private float bounceScale = 1f;

    @Nullable private ValueAnimator anim;

    public OxCheckView(@NonNull Context context) {
        super(context);
        // A-01 回归修复：勾选框不能消费触摸。
        //
        // 实测：点勾选框本身时，OxCheckView 把事件吞了，父容器（整行）的
        // onClick 收不到——结果是勾选框视觉上变了（因为 onDraw 读的是
        // checked 字段），但 legalAccepted 没翻转，「下一步」按钮仍是灰的。
        //
        // 这个 View 是纯展示的，交互交给整行。setClickable(false) 让事件
        // 穿透到父容器。
        setClickable(false);
        setFocusable(false);
        ringPaint.setStyle(Paint.Style.STROKE);
        ringPaint.setStrokeWidth(dp(2f));
        fillPaint.setStyle(Paint.Style.FILL);
        tickPaint.setStyle(Paint.Style.STROKE);
        tickPaint.setStrokeCap(Paint.Cap.ROUND);
        tickPaint.setStrokeJoin(Paint.Join.ROUND);
        setLayerType(LAYER_TYPE_SOFTWARE, null);
    }

    /** 设置配色。 */
    public void setColors(int accent, int surface, int accentOn) {
        this.accent = accent;
        this.surface = surface;
        this.accentOn = accentOn;
        invalidate();
    }

    /** 当前是否勾选。 */
    public boolean isChecked() {
        return checked;
    }

    /**
     * 设置勾选状态，带动画。
     *
     * @param value  目标状态
     * @param animate false 时直接跳到终态（首帧初始化用）
     */
    public void setChecked(boolean value, boolean animate) {
        if (checked == value && animate) return;
        checked = value;
        if (anim != null) {
            anim.cancel();
            anim = null;
        }
        if (!animate) {
            drawProgress = value ? 1f : 0f;
            bounceScale = 1f;
            invalidate();
            return;
        }
        if (value) {
            playCheck();
        } else {
            playUncheck();
        }
    }

    /** 选中：先弹一下，再画勾。 */
    private void playCheck() {
        drawProgress = 0f;
        bounceScale = 0.92f;
        final ValueAnimator bounce = ValueAnimator.ofFloat(0.92f, 1f);
        bounce.setDuration(BOUNCE_MS);
        bounce.setInterpolator(new DecelerateInterpolator());
        bounce.addUpdateListener(a -> {
            bounceScale = (float) a.getAnimatedValue();
            invalidate();
        });
        bounce.addListener(new android.animation.AnimatorListenerAdapter() {
            @Override public void onAnimationEnd(android.animation.Animator a) {
                if (!checked) return;
                final ValueAnimator draw = ValueAnimator.ofFloat(0f, 1f);
                draw.setDuration(DRAW_MS);
                draw.setInterpolator(new DecelerateInterpolator());
                draw.addUpdateListener(x -> {
                    drawProgress = (float) x.getAnimatedValue();
                    invalidate();
                });
                anim = draw;
                draw.start();
            }
        });
        anim = bounce;
        bounce.start();
    }

    /** 取消选中：勾反向缩回去，再淡出圆环填充。 */
    private void playUncheck() {
        final float from = drawProgress;
        final ValueAnimator back = ValueAnimator.ofFloat(from, 0f);
        back.setDuration(DRAW_MS / 2);
        back.setInterpolator(new DecelerateInterpolator());
        back.addUpdateListener(a -> {
            drawProgress = (float) a.getAnimatedValue();
            invalidate();
        });
        anim = back;
        back.start();
    }

    @Override
    protected void onDraw(@NonNull Canvas canvas) {
        super.onDraw(canvas);
        final float w = getWidth();
        final float h = getHeight();
        final float cx = w / 2f;
        final float cy = h / 2f;

        canvas.save();
        canvas.scale(bounceScale, bounceScale, cx, cy);

        final float stroke = dp(2f);
        final float r = Math.min(w, h) / 2f - stroke / 2f;
        ringRect.set(cx - r, cy - r, cx + r, cy + r);

        if (checked || drawProgress > 0f) {
            // 选中：填充强调色 + 内圈描边（双环，照 Chatbox 的层次感）
            fillPaint.setColor(accent);
            canvas.drawCircle(cx, cy, r, fillPaint);
            ringPaint.setColor(accent);
            canvas.drawCircle(cx, cy, r, ringPaint);
            // 内圈：比外圈细一点、暗一点，做出「双环」层次
            ringPaint.setColor(blend(accentOn, accent, 0.35f));
            ringPaint.setStrokeWidth(dp(1f));
            canvas.drawCircle(cx, cy, r - dp(3f), ringPaint);
            ringPaint.setStrokeWidth(stroke);
        } else {
            // LIVE06：未选中态使用次要灰描边空心环（不用亮强调色描边），与已选中实心勾明确区分
            if ((surface >>> 24) != 0) {
                fillPaint.setColor(surface);
                canvas.drawCircle(cx, cy, r, fillPaint);
            }
            ringPaint.setColor(0x998A928A);
            canvas.drawCircle(cx, cy, r, ringPaint);
        }

        // 勾：按 drawProgress 从路径上取段绘制
        if (drawProgress > 0f) {
            buildTickPath(cx, cy, r);
            measure.setPath(tickPath, false);
            final float len = measure.getLength();
            drawPath.reset();
            measure.getSegment(0f, len * Math.min(1f, drawProgress), drawPath, true);
            tickPaint.setColor(accentOn);
            tickPaint.setStrokeWidth(dp(2.2f));
            canvas.drawPath(drawPath, tickPaint);
        }

        canvas.restore();
    }

    /** 勾的折线：左下 → 底 → 右上。 */
    private void buildTickPath(float cx, float cy, float r) {
        tickPath.reset();
        final float s = r * 0.52f;
        tickPath.moveTo(cx - s * 0.85f, cy + s * 0.05f);
        tickPath.lineTo(cx - s * 0.18f, cy + s * 0.62f);
        tickPath.lineTo(cx + s * 0.92f, cy - s * 0.58f);
    }

    private float dp(float value) {
        return value * getResources().getDisplayMetrics().density;
    }

    private static int blend(int fg, int bg, float ratio) {
        float t = Math.max(0f, Math.min(1f, ratio));
        int a = Math.round(android.graphics.Color.alpha(fg) * t
                + android.graphics.Color.alpha(bg) * (1 - t));
        int r = Math.round(android.graphics.Color.red(fg) * t
                + android.graphics.Color.red(bg) * (1 - t));
        int g = Math.round(android.graphics.Color.green(fg) * t
                + android.graphics.Color.green(bg) * (1 - t));
        int b = Math.round(android.graphics.Color.blue(fg) * t
                + android.graphics.Color.blue(bg) * (1 - t));
        return android.graphics.Color.argb(a, r, g, b);
    }

    @Override
    protected void onDetachedFromWindow() {
        if (anim != null) {
            anim.cancel();
            anim = null;
        }
        super.onDetachedFromWindow();
    }
}
