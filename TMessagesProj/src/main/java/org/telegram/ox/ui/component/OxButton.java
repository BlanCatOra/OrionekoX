package org.telegram.ox.ui.component;

import android.content.Context;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.ViewGroup;
import android.widget.LinearLayout;
import android.widget.TextView;

import androidx.annotation.ColorInt;
import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.telegram.ox.ui.skin.ResolvedStyle;

/**
 * 按钮。四种变体共用一个类，靠 {@code componentId} 区分：
 * <ul>
 *   <li>{@code button.primary} — 主按钮，实色填充</li>
 *   <li>{@code button.secondary} — 次按钮，描边</li>
 *   <li>{@code button.text} — 文字按钮，无底无框</li>
 *   <li>{@code button.icon} — 图标按钮，正方形</li>
 * </ul>
 *
 * <p>尺寸取自 {@code D1-组件规范.md} §1：主按钮高 48dp、内边距水平 20dp 垂直 12dp、
 * 圆角 {@code radius.sm}（8dp）、最小宽度 88dp。
 */
public class OxButton extends OxComponent {

    public static final String ID_PRIMARY = "button.primary";
    public static final String ID_SECONDARY = "button.secondary";
    public static final String ID_TEXT = "button.text";
    public static final String ID_ICON = "button.icon";
    /** 破坏性操作（加入黑名单、删除等），红色填充。 */
    public static final String ID_DANGER = "button.danger";

    @NonNull private final String id;
    @NonNull private final TextView label;

    public OxButton(@NonNull Context context, @NonNull String componentId) {
        super(context, buildRoot(context, componentId));
        this.id = componentId;
        this.label = (TextView) ((LinearLayout) view).getChildAt(0);
        applyCurrentStyle();
    }

    @NonNull
    private static LinearLayout buildRoot(@NonNull Context context, @NonNull String componentId) {
        LinearLayout root = new LinearLayout(context);
        root.setOrientation(LinearLayout.HORIZONTAL);
        root.setGravity(Gravity.CENTER);
        root.setClickable(true);
        root.setContentDescription("按钮");
        root.setFocusable(true);

        TextView tv = new TextView(context);
        tv.setGravity(Gravity.CENTER);
        tv.setSingleLine(true);
        root.addView(tv, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        return root;
    }

    @NonNull
    @Override
    public String componentId() {
        return id;
    }

    public void setText(@Nullable CharSequence text) {
        label.setText(text);
    }

    @NonNull
    public TextView label() {
        return label;
    }

    @Override
    protected void applyStyle(@NonNull ResolvedStyle s) {
        // 尺寸
        float heightDp = dimen(s, "height", defaultHeightDp());
        float padH = dimen(s, "paddingH", defaultPaddingH());
        float padV = dimen(s, "paddingV", defaultPaddingV());
        float radiusDp = dimen(s, "radius", defaultRadiusDp());

        ViewGroup.LayoutParams lp = view.getLayoutParams();
        if (lp != null) {
            lp.height = dp(heightDp);
            view.setLayoutParams(lp);
        } else {
            view.setMinimumHeight(dp(heightDp));
        }
        view.setPadding(dp(padH), dp(padV), dp(padH), dp(padV));

        // 背景
        int bg = color(s, "background", defaultBackground());
        int border = color(s, "borderColor", 0);
        float borderW = dimen(s, "borderWidth", defaultBorderWidthDp());
        if (ID_TEXT.equals(id)) {
            view.setBackground(null);
        } else if (ID_SECONDARY.equals(id) || borderW > 0) {
            view.setBackground(roundedBackground(bg, radiusDp, border, borderW));
        } else {
            view.setBackground(roundedBackground(bg, radiusDp, 0, 0));
        }

        // 文字
        applyText(label, s, defaultForeground(), defaultFontSizeSp());
        label.setPadding(0, 0, 0, 0);
    }

    // ---------- 各变体的默认值（皮肤没给时用）----------

    private float defaultHeightDp() {
        return OxDefaults.BUTTON_HEIGHT;
    }

    private float defaultPaddingH() {
        if (ID_ICON.equals(id)) return OxDefaults.BUTTON_PAD_V;
        if (ID_TEXT.equals(id)) return OxDefaults.LIST_ITEM_PAD_V;
        return OxDefaults.BUTTON_PAD_H;
    }

    private float defaultPaddingV() {
        if (ID_ICON.equals(id)) return OxDefaults.BUTTON_PAD_V;
        if (ID_TEXT.equals(id)) return OxDefaults.LIST_ITEM_PAD_V;
        return 12f;
    }

    private float defaultRadiusDp() {
        return OxDefaults.BUTTON_RADIUS;
    }

    private float defaultBorderWidthDp() {
        return ID_SECONDARY.equals(id) ? OxDefaults.BORDER_WIDTH : 0f;
    }

    @ColorInt
    private int defaultBackground() {
        // 这些是「皮肤没定义时」的兜底，不是设计值。真实值一律来自 SkinEngine。
        if (ID_TEXT.equals(id)) return OxDefaults.TRANSPARENT;
        if (ID_SECONDARY.equals(id)) return OxDefaults.TRANSPARENT;
        return OxDefaults.TEXT_SECONDARY;
    }

    @ColorInt
    private int defaultForeground() {
        return OxDefaults.TEXT;
    }

    private float defaultFontSizeSp() {
        return OxDefaults.FONT_LABEL;
    }
}
