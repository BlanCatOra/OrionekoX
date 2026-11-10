package org.telegram.ox.ui.component;

import android.content.Context;
import android.view.Gravity;
import android.view.ViewGroup;
import android.widget.LinearLayout;
import android.widget.TextView;

import androidx.annotation.ColorInt;
import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.telegram.ox.ui.skin.ResolvedStyle;

/**
 * 列表项。{@code D1-组件规范.md} §7.1：高 56dp、内边距水平 16dp、
 * 标题 {@code label} 级、副标题 {@code caption} 级。
 */
public class OxListItem extends OxComponent {

    public static final String ID = "listItem";

    @NonNull private final LinearLayout textCol;
    @NonNull private final TextView title;
    @NonNull private final TextView subtitle;

    public OxListItem(@NonNull Context context) {
        super(context, buildRoot(context));
        LinearLayout root = (LinearLayout) view;
        this.textCol = (LinearLayout) root.getChildAt(0);
        this.title = (TextView) textCol.getChildAt(0);
        this.subtitle = (TextView) textCol.getChildAt(1);
        applyCurrentStyle();
    }

    @NonNull
    private static LinearLayout buildRoot(@NonNull Context context) {
        LinearLayout root = new LinearLayout(context);
        root.setOrientation(LinearLayout.HORIZONTAL);
        root.setGravity(Gravity.CENTER_VERTICAL);
        root.setClickable(true);
        // F-09：「列表项」是无意义占位，TalkBack 读出来没信息。
        // 由调用方通过 setContentDescription 设置真实语义。
        root.setFocusable(true);

        LinearLayout col = new LinearLayout(context);
        col.setOrientation(LinearLayout.VERTICAL);

        TextView t = new TextView(context);
        t.setSingleLine(true);
        col.addView(t, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        TextView s = new TextView(context);
        s.setSingleLine(true);
        s.setVisibility(android.view.View.GONE);
        col.addView(s, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        root.addView(col, new LinearLayout.LayoutParams(
                0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));
        return root;
    }

    @NonNull
    @Override
    public String componentId() {
        return ID;
    }

    public void setTitle(@Nullable CharSequence text) {
        title.setText(text);
    }

    public void setSubtitle(@Nullable CharSequence text) {
        subtitle.setText(text);
        subtitle.setVisibility(text == null || text.length() == 0
                ? android.view.View.GONE : android.view.View.VISIBLE);
    }

    @NonNull
    public TextView titleView() {
        return title;
    }

    @Override
    protected void applyStyle(@NonNull ResolvedStyle s) {
        float heightDp = dimen(s, "height", OxDefaults.LIST_ITEM_HEIGHT);
        float padH = dimen(s, "paddingH", OxDefaults.LIST_ITEM_PAD_H);
        float padV = dimen(s, "paddingV", OxDefaults.LIST_ITEM_PAD_V);

        ViewGroup.LayoutParams lp = view.getLayoutParams();
        if (lp != null) {
            lp.height = dp(heightDp);
            view.setLayoutParams(lp);
        } else {
            view.setMinimumHeight(dp(heightDp));
        }
        view.setPadding(dp(padH), dp(padV), dp(padH), dp(padV));

        int bg = color(s, "background", OxDefaults.TRANSPARENT);
        if (bg != 0) {
            view.setBackground(roundedBackground(bg, dimen(s, "radius", 0), 0, 0));
        } else {
            view.setBackground(null);
        }

        title.setTextColor(color(s, "foreground", OxDefaults.TEXT));
        title.setTextSize(android.util.TypedValue.COMPLEX_UNIT_SP, dimen(s, "fontSize", OxDefaults.FONT_LABEL));
        subtitle.setTextColor(color(s, "subtitleColor", OxDefaults.TEXT_SECONDARY));
        subtitle.setTextSize(android.util.TypedValue.COMPLEX_UNIT_SP, dimen(s, "subtitleSize", OxDefaults.FONT_CAPTION));
    }
}
