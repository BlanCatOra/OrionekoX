package org.telegram.ox.ui.component;

import android.content.Context;
import android.graphics.Typeface;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.widget.LinearLayout;
import android.widget.TextView;

import androidx.annotation.ColorInt;
import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

/**
 * P8-3：字段错误提示——10.5sp / #A32B22 / 距字段 4dp。
 *
 * <p><b>为什么单独一个类</b>：错误提示原来散在 {@code OxPresentation.fieldError} 里，
 * 每处自己设字号颜色，结果大小不一。收口成一个组件，改一处全生效。
 *
 * <p><b>三个硬指标</b>（P8-3 明确）：
 * <ul>
 *   <li>字号 <b>10.5sp</b></li>
 *   <li>颜色 <b>#A32B22</b></li>
 *   <li>距字段 <b>4dp</b></li>
 * </ul>
 */
public final class OxFieldError {

    /** 字号（sp）。 */
    public static final float TEXT_SP = 10.5f;

    /** 颜色（深红）。 */
    @ColorInt
    public static final int COLOR = 0xFFA32B22;

    /** 距字段的间距（dp）。 */
    public static final float MARGIN_TOP_DP = 4f;

    private OxFieldError() {}

    /**
     * 建一个错误提示 TextView。
     *
     * @param context 上下文
     * @param message 错误信息；null 或空表示不显示
     * @return TextView（已设好字号 / 颜色 / 间距）
     */
    @NonNull
    public static TextView create(@NonNull Context context, @Nullable String message) {
        TextView tv = new TextView(context);
        tv.setTextSize(TypedValue.COMPLEX_UNIT_SP, TEXT_SP);
        tv.setTextColor(COLOR);
        tv.setTypeface(Typeface.DEFAULT, Typeface.NORMAL);
        tv.setGravity(Gravity.START);
        tv.setIncludeFontPadding(false);
        tv.setText(message == null ? "" : message);

        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT);
        lp.topMargin = Math.round(MARGIN_TOP_DP
                * context.getResources().getDisplayMetrics().density);
        tv.setLayoutParams(lp);

        tv.setVisibility(message == null || message.isEmpty()
                ? View.GONE : View.VISIBLE);
        return tv;
    }

    /**
     * 更新错误提示。
     *
     * @param tv      create 出来的 TextView
     * @param message 错误信息；null 或空表示隐藏
     */
    public static void update(@Nullable TextView tv, @Nullable String message) {
        if (tv == null) return;
        boolean show = message != null && !message.isEmpty();
        tv.setText(show ? message : "");
        tv.setVisibility(show ? View.VISIBLE : View.GONE);
    }

    /** 显示着吗。 */
    public static boolean isShowing(@Nullable TextView tv) {
        return tv != null && tv.getVisibility() == View.VISIBLE;
    }

    /** 说明文案。 */
    @NonNull
    public static String noticeText() {
        return "字段错误提示：" + TEXT_SP + "sp / #A32B22 / 距字段 " + MARGIN_TOP_DP + "dp。";
    }
}
