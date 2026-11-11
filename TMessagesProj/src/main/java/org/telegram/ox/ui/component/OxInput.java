package org.telegram.ox.ui.component;

import android.content.Context;
import android.graphics.Typeface;
import android.text.Editable;
import android.text.InputType;
import android.text.TextWatcher;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.widget.EditText;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.TextView;

import androidx.annotation.ColorInt;
import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.telegram.ox.ui.skin.ResolvedStyle;

/**
 * P8-3：输入框——label 上浮 + helper 常驻 + required 标记 + 错误提示。
 *
 * <p><b>结构</b>：
 * <pre>
 *   LinearLayout（纵向）
 *   ├── FrameLayout（输入区，48dp 高）
 *   │   ├── EditText
 *   │   └── TextView（label，浮在上面）
 *   ├── TextView（helper，常驻不消失）
 *   └── TextView（error，10.5sp / #A32B22）
 * </pre>
 *
 * <p><b>label 上浮</b>：空且未聚焦时 label 在输入区垂直居中、字号 16sp；
 * 有值或聚焦时上浮到顶部、字号 12sp。用 scale + translateY 实现，
 * 不用两套布局切换（切换会闪）。
 *
 * <p><b>helper 常驻</b>：P8-3 明确「常驻不消失」——不像 Material 那样
 * 聚焦就藏，用户随时能看到说明。
 */
public class OxInput extends OxComponent {

    public static final String ID = "input";

    /** label 浮起后的字号（sp）。 */
    public static final float LABEL_FLOAT_SP = 12f;
    /** label 未浮起的字号（sp）。 */
    public static final float LABEL_REST_SP = 16f;
    /** 浮起的位移（dp）。 */
    public static final float LABEL_FLOAT_DY_DP = -10f;
    /** 浮起动画时长。 */
    public static final long LABEL_ANIM_MS = 160L;

    @NonNull private final LinearLayout column;
    @NonNull private final FrameLayout box;
    @NonNull private final EditText field;
    @NonNull private final TextView label;
    @NonNull private final TextView helper;
    @NonNull private final TextView error;

    private boolean required;
    /** label 当前浮着吗。 */
    private boolean labelFloating;

    public OxInput(@NonNull Context context) {
        this(context, buildColumn(context));
    }

    private OxInput(@NonNull Context context, @NonNull Holder h) {
        super(context, h.column);
        this.column = h.column;
        this.box = h.box;
        this.field = h.field;
        this.label = h.label;
        this.helper = h.helper;
        this.error = h.error;
        wireLabelAnimation();
        applyCurrentStyle();
    }

    /** 构造中间产物（Java 要求 super() 先于字段赋值）。 */
    private static final class Holder {
        final LinearLayout column;
        final FrameLayout box;
        final EditText field;
        final TextView label;
        final TextView helper;
        final TextView error;

        Holder(LinearLayout column, FrameLayout box, EditText field,
               TextView label, TextView helper, TextView error) {
            this.column = column;
            this.box = box;
            this.field = field;
            this.label = label;
            this.helper = helper;
            this.error = error;
        }
    }

    @NonNull
    private static Holder buildColumn(@NonNull Context context) {
        LinearLayout col = new LinearLayout(context);
        col.setOrientation(LinearLayout.VERTICAL);

        FrameLayout box = new FrameLayout(context);

        EditText et = raw(context);
        box.addView(et, new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.MATCH_PARENT));

        TextView label = new TextView(context);
        label.setTextSize(TypedValue.COMPLEX_UNIT_SP, LABEL_REST_SP);
        label.setIncludeFontPadding(false);
        label.setGravity(Gravity.CENTER_VERTICAL);
        label.setAlpha(0f);  // 没设 label 时不可见
        FrameLayout.LayoutParams labelLp = new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT,
                ViewGroup.LayoutParams.WRAP_CONTENT);
        labelLp.gravity = Gravity.CENTER_VERTICAL | Gravity.START;
        box.addView(label, labelLp);

        col.addView(box, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        TextView helper = new TextView(context);
        helper.setTextSize(TypedValue.COMPLEX_UNIT_SP, 11f);
        helper.setIncludeFontPadding(false);
        helper.setVisibility(View.GONE);
        LinearLayout.LayoutParams helperLp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        helperLp.topMargin = Math.round(2f * context.getResources()
                .getDisplayMetrics().density);
        col.addView(helper, helperLp);

        TextView error = OxFieldError.create(context, null);
        col.addView(error);

        return new Holder(col, box, et, label, helper, error);
    }

    /** label 上浮 / 回落动画。 */
    private void wireLabelAnimation() {
        field.setOnFocusChangeListener((v, hasFocus) -> updateLabelState(hasFocus));
        field.addTextChangedListener(new TextWatcher() {
            @Override public void beforeTextChanged(CharSequence s, int a, int b, int c) {}
            @Override public void onTextChanged(CharSequence s, int a, int b, int c) {}
            @Override public void afterTextChanged(Editable s) {
                updateLabelState(field.hasFocus());
            }
        });
    }

    /** 按「有值 or 聚焦」决定 label 浮不浮。 */
    private void updateLabelState(boolean focused) {
        boolean shouldFloat = focused || (field.getText() != null
                && field.getText().length() > 0);
        if (shouldFloat == labelFloating) return;
        labelFloating = shouldFloat;

        float targetSp = shouldFloat ? LABEL_FLOAT_SP : LABEL_REST_SP;
        float targetDy = shouldFloat
                ? LABEL_FLOAT_DY_DP * context.getResources().getDisplayMetrics().density
                : 0f;
        float scale = targetSp / LABEL_REST_SP;

        label.animate()
                .scaleX(scale)
                .scaleY(scale)
                .translationY(targetDy)
                .setDuration(LABEL_ANIM_MS)
                .start();
    }

    @NonNull
    @Override
    public String componentId() {
        return ID;
    }

    /** 内部 EditText（兼容旧调用）。 */
    @NonNull
    public EditText field() {
        return field;
    }

    /** 外层容器（加 label / helper / error 用）。 */
    @NonNull
    public ViewGroup container() {
        return column;
    }

    /** 设 hint。 */
    public void setHint(@Nullable CharSequence hint) {
        field.setHint(hint);
    }

    /**
     * 设 label（上浮标签）。
     *
     * @param text label 文本；null 或空表示不显示
     */
    public void setLabel(@Nullable CharSequence text) {
        boolean has = text != null && text.length() > 0;
        label.setText(has ? text : "");
        label.setAlpha(has ? 1f : 0f);
        if (has) {
            // 初始状态：没值没聚焦 → 居中
            label.setScaleX(1f);
            label.setScaleY(1f);
            label.setTranslationY(0f);
            labelFloating = false;
            updateLabelState(field.hasFocus());
        }
    }

    /** label 文本。 */
    @NonNull
    public CharSequence labelText() {
        return label.getText();
    }

    /**
     * 设 helper（常驻说明）。
     *
     * <p>P8-3：常驻不消失——聚焦也不藏。
     */
    public void setHelper(@Nullable CharSequence text) {
        boolean has = text != null && text.length() > 0;
        helper.setText(has ? text : "");
        helper.setVisibility(has ? View.VISIBLE : View.GONE);
    }

    /** helper 文本。 */
    @NonNull
    public CharSequence helperText() {
        return helper.getText();
    }

    /** helper 显示着吗。 */
    public boolean isHelperVisible() {
        return helper.getVisibility() == View.VISIBLE;
    }

    /**
     * 设 required 标记。
     *
     * <p>P8-3：required 在 label 后加红色星号。
     */
    public void setRequired(boolean req) {
        required = req;
        String base = label.getText().toString();
        // 去掉已有的星号
        if (base.endsWith(" *")) base = base.substring(0, base.length() - 2);
        label.setText(req ? base + " *" : base);
    }

    /** 是必填吗。 */
    public boolean isRequired() {
        return required;
    }

    /**
     * 设错误提示。
     *
     * @param message 错误信息；null 或空表示清除
     */
    public void setError(@Nullable String message) {
        OxFieldError.update(error, message);
    }

    /** 错误提示显示着吗。 */
    public boolean hasError() {
        return OxFieldError.isShowing(error);
    }

    /** 错误提示的 TextView（诊断用）。 */
    @NonNull
    public TextView errorView() {
        return error;
    }

    /** label 浮着吗。 */
    public boolean isLabelFloating() {
        return labelFloating;
    }

    @Override
    protected void applyStyle(@NonNull ResolvedStyle s) {
        float heightDp = dimen(s, "height", OxDefaults.INPUT_HEIGHT);
        float radiusDp = dimen(s, "radius", OxDefaults.INPUT_RADIUS);
        float padH = dimen(s, "paddingH", OxDefaults.INPUT_PAD_H);
        float padV = dimen(s, "paddingV", OxDefaults.INPUT_PAD_V);

        ViewGroup.LayoutParams lp = box.getLayoutParams();
        if (lp != null) {
            lp.height = dp(heightDp);
            box.setLayoutParams(lp);
        } else {
            box.setMinimumHeight(dp(heightDp));
        }
        box.setPadding(dp(padH), dp(padV), dp(padH), dp(padV));

        int bg = color(s, "background", OxDefaults.INPUT_BG);
        int border = color(s, "borderColor", 0);
        float borderW = dimen(s, "borderWidth", 0);
        box.setBackground(roundedBackground(bg, radiusDp, border, borderW));

        applyText(field, s, OxDefaults.TEXT, OxDefaults.FONT_BODY);
        int hintColor = color(s, "hintColor", OxDefaults.TEXT_SECONDARY);
        field.setHintTextColor(hintColor);

        // label 用次要色
        label.setTextColor(color(s, "labelColor", OxDefaults.TEXT_SECONDARY));
        label.setTypeface(Typeface.DEFAULT, Typeface.NORMAL);
        // helper 用三级色
        helper.setTextColor(color(s, "helperColor", OxDefaults.TEXT_TERTIARY));
    }

    /**
     * P8-3：拿一个已套 OxUI 基础样式的裸 EditText。
     *
     * <p><b>为什么需要这个</b>：P8-3 要求业务代码里没有裸的 EditText 构造。
     * 但有些调用点只需要一个样式化的输入框（搜索框、多行编辑），
     * 不需要 label / helper / required 那一套。
     *
     * <p>这个方法返回的 EditText 已经：
     * <ul>
     *   <li>去掉了系统背景</li>
     *   <li>垂直居中</li>
     *   <li>内边距归零（由调用方按需设）</li>
     * </ul>
     *
     * <p>需要 label / helper / required 时用 {@code new OxInput(context)}。
     *
     * @param context 上下文
     * @return 样式化的 EditText
     */
    @NonNull
    public static EditText raw(@NonNull Context context) {
        // 全项目唯一的 EditText 创建点（P8-3 收口）。
        EditText et = new EditText(context);
        et.setBackground(null);
        et.setGravity(Gravity.CENTER_VERTICAL);
        et.setInputType(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_FLAG_CAP_SENTENCES);
        et.setPadding(0, 0, 0, 0);
        return et;
    }

    /** 说明文案。 */
    @NonNull
    public static String noticeText() {
        return "输入框：label 聚焦/有值时上浮（" + LABEL_REST_SP + "sp → "
                + LABEL_FLOAT_SP + "sp，位移 " + LABEL_FLOAT_DY_DP + "dp）；"
                + "helper 常驻不消失；required 在 label 后加红色星号；"
                + "错误提示 " + OxFieldError.TEXT_SP + "sp / #A32B22 / 距字段 "
                + OxFieldError.MARGIN_TOP_DP + "dp。";
    }
}
