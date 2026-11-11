package org.telegram.ox.ui.motion;

import android.animation.Animator;
import android.graphics.drawable.RippleDrawable;
import android.os.Build;
import android.view.View;
import android.view.ViewAnimationUtils;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

/**
 * P8-7：圆形扩散转场 + 波纹跟随。
 *
 * <p><b>圆形扩散</b>：页签切换用 {@code ViewAnimationUtils.createCircularReveal}，
 * 从点击点扩散。半径 = 到最远角的距离，保证盖满。
 *
 * <p><b>波纹跟随</b>：{@code RippleDrawable} 默认从中心起。调
 * {@code setHotspot(x, y)} 让波纹从按下点起——手指在哪，波纹就从哪冒。
 *
 * <p><b>版本兼容</b>：{@code createCircularReveal} 要 API 21+，
 * {@code setHotspot} 要 API 21+。minSdk 23 都满足。
 */
public final class OxReveal {

    private OxReveal() {}

    /** 圆形扩散时长。 */
    public static final long REVEAL_MS = 320L;

    /**
     * 算盖满视图的半径。
     *
     * <p>从 (cx, cy) 到四个角的最远距离。
     */
    public static float maxRadius(float cx, float cy, int width, int height) {
        float d1 = dist(cx, cy, 0, 0);
        float d2 = dist(cx, cy, width, 0);
        float d3 = dist(cx, cy, 0, height);
        float d4 = dist(cx, cy, width, height);
        return Math.max(Math.max(d1, d2), Math.max(d3, d4));
    }

    /** 两点距离。 */
    private static float dist(float x1, float y1, float x2, float y2) {
        float dx = x2 - x1;
        float dy = y2 - y1;
        return (float) Math.sqrt(dx * dx + dy * dy);
    }

    /**
     * 从点击点做圆形扩散。
     *
     * @param view  要扩散的 View
     * @param cx    点击点 x（相对 view）
     * @param cy    点击点 y
     * @param show  true = 展开，false = 收起
     * @return 动画器；View 未 attach 或尺寸为 0 返回 null
     */
    @Nullable
    public static Animator circularReveal(@Nullable View view, float cx, float cy,
                                          boolean show) {
        if (view == null) return null;
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.LOLLIPOP) return null;
        int w = view.getWidth();
        int h = view.getHeight();
        if (w <= 0 || h <= 0) return null;

        float maxR = maxRadius(cx, cy, w, h);
        Animator a = ViewAnimationUtils.createCircularReveal(
                view, Math.round(cx), Math.round(cy),
                show ? 0f : maxR, show ? maxR : 0f);
        a.setDuration(REVEAL_MS);
        a.setInterpolator(OxMotion.easing("standard"));
        return a;
    }

    /**
     * 从点击点做圆形扩散并启动。
     *
     * @param view 要扩散的 View
     * @param cx   点击点 x
     * @param cy   点击点 y
     * @param show true = 展开
     */
    public static void revealAt(@Nullable View view, float cx, float cy, boolean show) {
        Animator a = circularReveal(view, cx, cy, show);
        if (a == null) {
            // 降级：直接设可见性
            if (view != null) view.setVisibility(show ? View.VISIBLE : View.INVISIBLE);
            return;
        }
        if (show) view.setVisibility(View.VISIBLE);
        a.start();
    }

    // ---------- 波纹跟随 ----------

    /**
     * 让波纹从按下点起。
     *
     * <p>P8-7：{@code OxButton} 加自定义 RippleDrawable + {@code setHotspot()}。
     *
     * @param view 有 RippleDrawable 背景的 View
     * @param x    按下点 x
     * @param y    按下点 y
     * @return 设上了吗
     */
    public static boolean setRippleHotspot(@Nullable View view, float x, float y) {
        if (view == null) return false;
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.LOLLIPOP) return false;
        android.graphics.drawable.Drawable bg = view.getBackground();
        if (!(bg instanceof RippleDrawable)) return false;
        ((RippleDrawable) bg).setHotspot(x, y);
        return true;
    }

    /**
     * 给 View 装一个按下点跟随的波纹。
     *
     * <p>在 {@code OnTouchListener} 的 ACTION_DOWN 里调一次即可。
     *
     * @param view 目标 View
     */
    public static void installHotspotFollower(@Nullable View view) {
        if (view == null) return;
        view.setOnTouchListener((v, event) -> {
            if (event.getActionMasked() == android.view.MotionEvent.ACTION_DOWN) {
                setRippleHotspot(v, event.getX(), event.getY());
            }
            return false;  // 不消费，让默认点击继续
        });
    }

    /** 说明文案。 */
    @NonNull
    public static String noticeText() {
        return "圆形扩散：" + REVEAL_MS + "ms，半径取到最远角的距离，保证盖满。"
                + "波纹跟随：setHotspot(x, y) 让波纹从按下点起，不再固定从中心。";
    }
}
