package org.telegram.ox.ui.component;

import android.content.Context;
import android.graphics.drawable.GradientDrawable;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.widget.FrameLayout;
import android.widget.LinearLayout;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

/**
 * M1.3：底部面板的统一外观（圆角、拖动手柄、上边距）。
 *
 * <p>数值取自已确认的 D1-B `C-38 bottomSheet` 规范：
 * <ul>
 *   <li>顶部圆角 16dp（`radius.xl`），底部方角；</li>
 *   <li>拖动手柄 32×4dp、`radius.full`、居中；</li>
 *   <li>手柄上边距 8dp，手柄区总高 24dp（8 + 4 + 12）。</li>
 * </ul>
 *
 * <p>为什么单独抽出来：`OxDialog.sheet` 与 `OxAgentCreateSheet` 各写一套，
 * 手柄一个是 32dp、一个是 36dp，上边距一个是 22dp、一个是 10dp，圆角半径也不同。
 * 同一类面板在两处看起来就是两个控件族。v5 里的 22/28dp 只是候选值，
 * 以确认稿的 8dp/16dp 为准。
 */
public final class OxSheetChrome {

    /** 顶部圆角。 */
    public static final float RADIUS_DP = 16f;
    /** 手柄宽。 */
    public static final float HANDLE_W_DP = 32f;
    /** 手柄高。 */
    public static final float HANDLE_H_DP = 4f;
    /** 手柄上边距。 */
    public static final float HANDLE_TOP_DP = 8f;
    /** 手柄下方留白。 */
    public static final float HANDLE_BOTTOM_DP = 12f;
    /** 手柄区总高。 */
    public static final float HANDLE_AREA_DP = HANDLE_TOP_DP + HANDLE_H_DP + HANDLE_BOTTOM_DP;

    private OxSheetChrome() {}

    /** 面板背景：顶部圆角、底部方角。 */
    @NonNull
    public static GradientDrawable panelBackground(@NonNull Context c, int color) {
        GradientDrawable bg = new GradientDrawable();
        bg.setShape(GradientDrawable.RECTANGLE);
        float r = dp(c, RADIUS_DP);
        bg.setCornerRadii(new float[]{r, r, r, r, 0, 0, 0, 0});
        bg.setColor(color);
        return bg;
    }

    /**
     * 构建手柄区。
     *
     * @param handleColor 手柄颜色
     * @param touchable    是否把整块手柄区做成触摸目标（需要拖拽时传 true；
     *                     仅展示时传 false，避免可点区域吃掉下面的点击）
     */
    @NonNull
    public static FrameLayout handleArea(@NonNull Context c, int handleColor, boolean touchable) {
        FrameLayout area = new FrameLayout(c);
        if (touchable) {
            area.setContentDescription("拖动展开或收起");
            // 必须可点击，否则 View 不会把触摸交给 OnTouchListener。
            area.setClickable(true);
            area.setFocusable(false);
        }
        View grab = new View(c);
        GradientDrawable gd = new GradientDrawable();
        gd.setShape(GradientDrawable.RECTANGLE);
        gd.setCornerRadius(dp(c, HANDLE_H_DP / 2f));
        gd.setColor(handleColor);
        grab.setBackground(gd);
        FrameLayout.LayoutParams gLp = new FrameLayout.LayoutParams(
                dp(c, HANDLE_W_DP), dp(c, HANDLE_H_DP));
        gLp.gravity = Gravity.CENTER_HORIZONTAL;
        gLp.topMargin = dp(c, HANDLE_TOP_DP);
        area.addView(grab, gLp);
        area.setLayoutParams(new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, dp(c, HANDLE_AREA_DP)));
        return area;
    }

    /** 手柄区高度（px），供调用方自行布局时复用。 */
    public static int handleAreaHeight(@NonNull Context c) {
        return dp(c, HANDLE_AREA_DP);
    }

    /** 面板顶部圆角（px）。 */
    public static int radiusPx(@NonNull Context c) {
        return dp(c, RADIUS_DP);
    }

    private static int dp(@NonNull Context c, float v) {
        return Math.round(android.util.TypedValue.applyDimension(
                android.util.TypedValue.COMPLEX_UNIT_DIP, v,
                c.getResources().getDisplayMetrics()));
    }
}
