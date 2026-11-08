package org.telegram.ox.ui.component;

import android.content.Context;
import android.text.InputType;
import android.view.Gravity;
import android.view.ViewGroup;
import android.widget.EditText;

import androidx.annotation.ColorInt;
import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.telegram.ox.ui.skin.ResolvedStyle;

/**
 * 输入框。{@code D1-组件规范.md} §2.1：高 48dp、圆角 {@code radius.xl}（24dp）、
 * 内边距水平 16dp。
 */
public class OxInput extends OxComponent {

    public static final String ID = "input";

    @NonNull private final EditText field;

    public OxInput(@NonNull Context context) {
        super(context, buildRoot(context));
        this.field = (EditText) view;
        applyCurrentStyle();
    }

    @NonNull
    private static EditText buildRoot(@NonNull Context context) {
        EditText et = new EditText(context);
        et.setBackground(null);
        et.setGravity(Gravity.CENTER_VERTICAL);
        et.setInputType(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_FLAG_CAP_SENTENCES);
        et.setPadding(0, 0, 0, 0);
        return et;
    }

    @NonNull
    @Override
    public String componentId() {
        return ID;
    }

    @NonNull
    public EditText field() {
        return field;
    }

    public void setHint(@Nullable CharSequence hint) {
        field.setHint(hint);
    }

    @Override
    protected void applyStyle(@NonNull ResolvedStyle s) {
        float heightDp = dimen(s, "height", OxDefaults.INPUT_HEIGHT);
        float radiusDp = dimen(s, "radius", OxDefaults.INPUT_RADIUS);
        float padH = dimen(s, "paddingH", OxDefaults.INPUT_PAD_H);
        float padV = dimen(s, "paddingV", OxDefaults.INPUT_PAD_V);

        ViewGroup.LayoutParams lp = view.getLayoutParams();
        if (lp != null) {
            lp.height = dp(heightDp);
            view.setLayoutParams(lp);
        } else {
            view.setMinimumHeight(dp(heightDp));
        }
        view.setPadding(dp(padH), dp(padV), dp(padH), dp(padV));

        int bg = color(s, "background", OxDefaults.INPUT_BG);
        int border = color(s, "borderColor", 0);
        float borderW = dimen(s, "borderWidth", 0);
        view.setBackground(roundedBackground(bg, radiusDp, border, borderW));

        applyText(field, s, OxDefaults.TEXT, OxDefaults.FONT_BODY);
        int hintColor = color(s, "hintColor", OxDefaults.TEXT_SECONDARY);
        field.setHintTextColor(hintColor);
    }
}
