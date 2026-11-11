package org.telegram.ox.ui.component;

import android.animation.ValueAnimator;
import android.content.Context;
import android.graphics.Canvas;
import android.graphics.LinearGradient;
import android.graphics.Paint;
import android.graphics.RectF;
import android.graphics.Shader;
import android.view.View;
import android.view.animation.LinearInterpolator;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import java.util.ArrayList;
import java.util.List;

/**
 * P8-2：骨架屏——占位条 + 微光扫过。
 *
 * <p><b>关键约束</b>：占位条的宽高必须与真实内容一致，否则数据到达时会跳动。
 * 所以 {@link Bar} 的宽高用 dp 明确给出，不用 wrap_content。
 *
 * <p><b>微光</b>：一条高光从左扫到右，1.2 秒一轮。不是闪烁——
 * 闪烁会让人焦虑，扫光表示「正在加载」。
 */
public class OxSkeleton extends View {

    /** 一轮微光时长。 */
    public static final long SHIMMER_MS = 1200L;

    /** 占位条圆角（dp）。 */
    private static final float RADIUS_DP = 4f;

    /** 微光宽度占视图宽度的比例。 */
    private static final float SHIMMER_WIDTH_RATIO = 0.35f;

    /** 一条占位条。 */
    public static final class Bar {
        /** 距左边距（dp）。 */
        public final float leftDp;
        /** 距顶边距（dp）。 */
        public final float topDp;
        /** 宽（dp）。 */
        public final float widthDp;
        /** 高（dp）。 */
        public final float heightDp;

        public Bar(float leftDp, float topDp, float widthDp, float heightDp) {
            this.leftDp = leftDp;
            this.topDp = topDp;
            this.widthDp = Math.max(1f, widthDp);
            this.heightDp = Math.max(1f, heightDp);
        }
    }

    @NonNull private final List<Bar> bars = new ArrayList<>();
    @NonNull private final Paint barPaint = new Paint(Paint.ANTI_ALIAS_FLAG);
    @NonNull private final Paint shimmerPaint = new Paint(Paint.ANTI_ALIAS_FLAG);
    @NonNull private final RectF rect = new RectF();

    private int barColor = 0xFFE8E8EA;
    private int shimmerColor = 0x40FFFFFF;
    /** 微光进度 0-1。 */
    private float shimmer;
    @Nullable private ValueAnimator animator;

    public OxSkeleton(@NonNull Context context) {
        super(context);
        init();
    }

    private void init() {
        barPaint.setColor(barColor);
        setWillNotDraw(false);
    }

    /** 设占位条。 */
    public void setBars(@NonNull List<Bar> list) {
        bars.clear();
        bars.addAll(list);
        invalidate();
    }

    /** 加一条。 */
    public void addBar(@NonNull Bar b) {
        bars.add(b);
        invalidate();
    }

    /** 清空。 */
    public void clearBars() {
        bars.clear();
        invalidate();
    }

    /** 条数。 */
    public int barCount() {
        return bars.size();
    }

    /** 设颜色。 */
    public void setBarColor(int c) {
        barColor = c;
        barPaint.setColor(c);
        invalidate();
    }

    /** 设微光颜色。 */
    public void setShimmerColor(int c) {
        shimmerColor = c;
        invalidate();
    }

    /** 开始微光动画。 */
    public void startShimmer() {
        if (animator != null && animator.isRunning()) return;
        animator = ValueAnimator.ofFloat(0f, 1f);
        animator.setDuration(SHIMMER_MS);
        animator.setRepeatCount(ValueAnimator.INFINITE);
        animator.setInterpolator(new LinearInterpolator());
        animator.addUpdateListener(a -> {
            shimmer = (float) a.getAnimatedValue();
            invalidate();
        });
        animator.start();
    }

    /** 停止微光。 */
    public void stopShimmer() {
        if (animator != null) {
            animator.cancel();
            animator = null;
        }
        shimmer = 0f;
        invalidate();
    }

    /** 在跑吗。 */
    public boolean isShimmering() {
        return animator != null && animator.isRunning();
    }

    /** 当前微光进度。 */
    public float shimmerProgress() {
        return shimmer;
    }

    @Override
    protected void onDraw(@NonNull Canvas canvas) {
        super.onDraw(canvas);
        int w = getWidth();
        if (w <= 0) return;

        float density = getResources().getDisplayMetrics().density;
        float radius = RADIUS_DP * density;

        // 画占位条
        for (Bar b : bars) {
            rect.set(b.leftDp * density, b.topDp * density,
                    (b.leftDp + b.widthDp) * density,
                    (b.topDp + b.heightDp) * density);
            canvas.drawRoundRect(rect, radius, radius, barPaint);
        }

        // 画微光（扫过整个视图）
        if (shimmer > 0f && !bars.isEmpty()) {
            float shimmerW = w * SHIMMER_WIDTH_RATIO;
            float x = -shimmerW + (w + shimmerW) * shimmer;
            shimmerPaint.setShader(new LinearGradient(
                    x, 0, x + shimmerW, 0,
                    new int[]{0x00FFFFFF, shimmerColor, 0x00FFFFFF},
                    new float[]{0f, 0.5f, 1f},
                    Shader.TileMode.CLAMP));
            canvas.drawRect(0, 0, w, getHeight(), shimmerPaint);
        }
    }

    @Override
    protected void onDetachedFromWindow() {
        super.onDetachedFromWindow();
        stopShimmer();
    }

    // ---------- 预设布局 ----------

    /**
     * 聊天历史的骨架布局。
     *
     * <p>P8-2：占位条宽高与真实消息一致——左侧头像圆 36dp，
     * 右侧两行文字（宽 60% / 40%，高 14dp / 12dp）。
     */
    @NonNull
    public static List<Bar> chatHistoryBars() {
        List<Bar> out = new ArrayList<>();
        float top = 0f;
        for (int i = 0; i < 6; i++) {
            // 头像
            out.add(new Bar(16f, top + 4f, 36f, 36f));
            // 第一行
            out.add(new Bar(64f, top + 6f, 180f, 14f));
            // 第二行
            out.add(new Bar(64f, top + 26f, 120f, 12f));
            top += 56f;
        }
        return out;
    }

    /**
     * Agent 列表的骨架布局。
     *
     * <p>P8-2：每行一个头像 + 两行文字。
     */
    @NonNull
    public static List<Bar> agentListBars() {
        List<Bar> out = new ArrayList<>();
        float top = 0f;
        for (int i = 0; i < 8; i++) {
            out.add(new Bar(16f, top + 8f, 44f, 44f));
            out.add(new Bar(72f, top + 12f, 140f, 15f));
            out.add(new Bar(72f, top + 33f, 90f, 12f));
            top += 64f;
        }
        return out;
    }

    /** 说明文案。 */
    @NonNull
    public static String noticeText() {
        return "骨架屏的占位条宽高与真实内容一致，数据到达时原位替换不跳动。"
                + "微光 " + SHIMMER_MS + "ms 一轮，从左扫到右。";
    }
}
