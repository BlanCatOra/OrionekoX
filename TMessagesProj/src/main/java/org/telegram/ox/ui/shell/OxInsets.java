package org.telegram.ox.ui.shell;

import android.app.Activity;
import android.view.View;
import android.view.ViewGroup;

import androidx.annotation.NonNull;

/**
 * 状态栏和手势条的留白。
 *
 * <p>为什么需要：页面顶栏原来直接贴到屏幕顶，被状态栏盖住。
 * 各 View 里都定义了 {@code STATUS_BAR_H = 48f} 但一个都没用上，
 * 注释写着「由 Activity 的 fitsSystemWindows 处理」，实际没有任何地方设过。
 *
 * <p>不写死 48dp：状态栏高度随机型、刘海、系统版本变。
 * 用 {@link View#setOnApplyWindowInsetsListener} 拿系统给的真实值。
 */
public final class OxInsets {

    private OxInsets() {
    }

    /**
     * 给页面根 View 加状态栏顶部留白。
     *
     * <p>保留根 View 原有的 padding，只在顶部叠加状态栏高度。
     * 页面自己已经留了顶部的（比如主页有 PAD_TOP），传 {@code extraTop = 0}。
     *
     * @param root 页面根 View
     */
    public static void applyTop(@NonNull View root) {
        applyTop(root, 0);
    }

    /**
     * 给页面根 View 加状态栏顶部留白，可额外叠加。
     *
     * @param root     页面根 View
     * @param extraTop 额外顶部留白（dp），叠在状态栏高度之上
     */
    public static void applyTop(@NonNull View root, int extraTop) {
        final int padL = root.getPaddingLeft();
        final int padR = root.getPaddingRight();
        final int padB = root.getPaddingBottom();
        final int extra = extraTop;

        root.setOnApplyWindowInsetsListener((v, insets) -> {
            int top = 0;
            if (android.os.Build.VERSION.SDK_INT >= 30) {
                android.graphics.Insets bars = insets.getInsets(
                        android.view.WindowInsets.Type.statusBars());
                top = bars.top;
            } else {
                top = insets.getSystemWindowInsetTop();
            }
            v.setPadding(padL, top + extra, padR, padB);
            return insets;
        });

        // 已经 attach 的 View 要主动请求一次，否则监听器要等下次 insets 变化才触发
        if (root.isAttachedToWindow()) {
            root.requestApplyInsets();
        }
    }

    /**
     * 给页面根 View 加底部手势条留白。
     *
     * <p>底部悬浮控件（聊天页的输入区、主页的编辑按钮）要避开手势条。
     */
    public static void applyBottom(@NonNull View root) {
        final int padL = root.getPaddingLeft();
        final int padT = root.getPaddingTop();
        final int padR = root.getPaddingRight();

        root.setOnApplyWindowInsetsListener((v, insets) -> {
            int bottom = 0;
            if (android.os.Build.VERSION.SDK_INT >= 30) {
                android.graphics.Insets bars = insets.getInsets(
                        android.view.WindowInsets.Type.navigationBars());
                bottom = bars.bottom;
            } else {
                bottom = insets.getSystemWindowInsetBottom();
            }
            v.setPadding(padL, padT, padR, bottom);
            return insets;
        });

        if (root.isAttachedToWindow()) {
            root.requestApplyInsets();
        }
    }

    /**
     * 上下都留白。
     *
     * <p>用于全屏页面（聊天页、终端页），顶栏避开状态栏，底栏避动手势条。
     */
    public static void applyBoth(@NonNull View root) {
        final int padL = root.getPaddingLeft();
        final int padR = root.getPaddingRight();

        root.setOnApplyWindowInsetsListener((v, insets) -> {
            int top = 0, bottom = 0;
            if (android.os.Build.VERSION.SDK_INT >= 30) {
                android.graphics.Insets bars = insets.getInsets(
                        android.view.WindowInsets.Type.systemBars());
                top = bars.top;
                bottom = bars.bottom;
            } else {
                top = insets.getSystemWindowInsetTop();
                bottom = insets.getSystemWindowInsetBottom();
            }
            v.setPadding(padL, top, padR, bottom);
            return insets;
        });

        if (root.isAttachedToWindow()) {
            root.requestApplyInsets();
        }
    }

    /**
     * 上下留白，底部把输入法高度算进去。
     *
     * <p>{@link #applyBoth} 只取 systemBars()，键盘弹起时底部 padding 不变，
     * 悬浮输入区会被键盘盖住。这个方法在 IME 可见时用 IME 高度替代导航栏高度。
     *
     * <p>用于聊天页这类底部有悬浮输入区的页面。
     */
    public static void applyWithIme(@NonNull View root) {
        final int padL = root.getPaddingLeft();
        final int padR = root.getPaddingRight();

        root.setOnApplyWindowInsetsListener((v, insets) -> {
            int top = 0, bottom = 0;
            if (android.os.Build.VERSION.SDK_INT >= 30) {
                android.graphics.Insets bars = insets.getInsets(
                        android.view.WindowInsets.Type.systemBars());
                top = bars.top;
                bottom = bars.bottom;
                // 键盘可见时用键盘高度，它比导航栏高得多
                android.graphics.Insets ime = insets.getInsets(
                        android.view.WindowInsets.Type.ime());
                if (ime.bottom > bottom) bottom = ime.bottom;
            } else {
                top = insets.getSystemWindowInsetTop();
                bottom = insets.getSystemWindowInsetBottom();
            }
            v.setPadding(padL, top, padR, bottom);
            return insets;
        });

        if (root.isAttachedToWindow()) {
            root.requestApplyInsets();
        }
    }

    /**
     * 让窗口内容延伸到状态栏和手势条下面。
     *
     * <p>不调这个的话，系统会自动给内容加一层 padding，
     * 我们自己再算 insets 就重复了。
     *
     * <p>Android 15（SDK 35）起默认就是 edge-to-edge，
     * 但低版本要显式设。
     */
    /**
     * 给悬浮在底部的控件加手势条留白。
     *
     * <p>用于主页的「编辑」按钮、聊天页的输入区这类贴底的悬浮控件。
     * 它们不在根 View 的 padding 范围内，要单独把 bottomMargin 加上手势条高度。
     *
     * @param target  悬浮控件
     * @param baseMarginDp 原本的底部外边距（dp）
     */
    public static void liftAboveGestureBar(@NonNull View target, float baseMarginDp) {
        final float base = baseMarginDp;
        final View v = target;

        v.setOnApplyWindowInsetsListener((view, insets) -> {
            int bottom = 0;
            if (android.os.Build.VERSION.SDK_INT >= 30) {
                android.graphics.Insets bars = insets.getInsets(
                        android.view.WindowInsets.Type.navigationBars());
                bottom = bars.bottom;
            } else {
                bottom = insets.getSystemWindowInsetBottom();
            }

            android.view.ViewGroup.LayoutParams lp = view.getLayoutParams();
            if (lp instanceof android.view.ViewGroup.MarginLayoutParams) {
                android.view.ViewGroup.MarginLayoutParams m =
                        (android.view.ViewGroup.MarginLayoutParams) lp;
                float density = view.getResources().getDisplayMetrics().density;
                m.bottomMargin = Math.round(base * density) + bottom;
                view.setLayoutParams(m);
            }
            return insets;
        });

        if (v.isAttachedToWindow()) {
            v.requestApplyInsets();
        }
    }

    public static void edgeToEdge(@NonNull Activity activity) {
        if (android.os.Build.VERSION.SDK_INT >= 30) {
            activity.getWindow().setDecorFitsSystemWindows(false);
        } else {
            activity.getWindow().getDecorView().setSystemUiVisibility(
                    View.SYSTEM_UI_FLAG_LAYOUT_STABLE
                            | View.SYSTEM_UI_FLAG_LAYOUT_FULLSCREEN
                            | View.SYSTEM_UI_FLAG_LAYOUT_HIDE_NAVIGATION);
        }
    }
}
