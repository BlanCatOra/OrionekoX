package org.telegram.ox.ui.component;

import android.text.InputFilter;
import android.text.InputType;
import android.view.Gravity;
import android.view.ViewGroup;
import android.widget.EditText;
import android.widget.LinearLayout;
import android.widget.TextView;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.telegram.ox.ui.font.OxFonts;

/**
 * 带边界校验的数值输入器。
 *
 * <p>数值设置不能只给几个固定选项：用户要填 0.35 就得能填 0.35。但也不
 * 能放任乱填——超出范围、非数字、空值都要有明确结果，不能静默变成 0。
 *
 * <p>校验分两层：
 * <ul>
 *   <li>输入层：{@link InputFilter} 只允许数字和一个小数点，位数有上限。</li>
 *   <li>取值层：{@link #value()} 在越界时夹到边界，{@link #error()} 说明
 *       为什么，调用方据此决定是否保存。</li>
 * </ul>
 *
 * <p>不自动纠正用户输入：越界时保留原文，只标记错误，让用户看见自己填了
 * 什么、为什么不行。
 */
public final class OxNumberField extends LinearLayout {

    private final float min;
    private final float max;
    private final boolean integer;
    @NonNull private final EditText input;
    @NonNull private final TextView error;
    @Nullable private OnChange onChange;

    /** 值变化回调。 */
    public interface OnChange {
        void onChange(float value, boolean valid);
    }

    public OxNumberField(@NonNull android.content.Context context,
                         float min, float max, boolean integer, float initial) {
        super(context);
        if (max < min) throw new IllegalArgumentException("max < min");
        this.min = min;
        this.max = max;
        this.integer = integer;

        setOrientation(VERTICAL);

        input = new EditText(context);
        input.setInputType(integer
                ? InputType.TYPE_CLASS_NUMBER | InputType.TYPE_NUMBER_FLAG_SIGNED
                : InputType.TYPE_CLASS_NUMBER | InputType.TYPE_NUMBER_FLAG_DECIMAL
                        | InputType.TYPE_NUMBER_FLAG_SIGNED);
        input.setFilters(new InputFilter[]{new InputFilter.LengthFilter(12)});
        input.setTextSize(android.util.TypedValue.COMPLEX_UNIT_SP, 15);
        input.setTypeface(OxFonts.mono());
        input.setSingleLine(true);
        input.setText(format(initial));
        input.setSelectAllOnFocus(true);
        input.setGravity(Gravity.END | Gravity.CENTER_VERTICAL);
        addView(input, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        error = new TextView(context);
        error.setTextSize(android.util.TypedValue.COMPLEX_UNIT_SP, 11.5f);
        error.setTypeface(OxFonts.regular(context));
        error.setIncludeFontPadding(false);
        error.setVisibility(GONE);
        LinearLayout.LayoutParams errorLp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        errorLp.topMargin = Math.round(4 * getResources().getDisplayMetrics().density);
        addView(error, errorLp);

        input.addTextChangedListener(new android.text.TextWatcher() {
            public void beforeTextChanged(CharSequence s, int st, int c, int a) { }
            public void onTextChanged(CharSequence s, int st, int before, int count) { }
            public void afterTextChanged(android.text.Editable s) {
                validate();
            }
        });
        validate();
    }

    /** 设置值变化回调。 */
    public void setOnChange(@Nullable OnChange listener) {
        onChange = listener;
    }

    /** 当前值；越界时夹到边界。 */
    public float value() {
        float parsed = parse();
        if (Float.isNaN(parsed)) return min;
        return Math.max(min, Math.min(max, parsed));
    }

    /** 当前输入是否合法。 */
    public boolean valid() {
        float parsed = parse();
        if (Float.isNaN(parsed)) return false;
        if (parsed < min || parsed > max) return false;
        if (integer && parsed != Math.floor(parsed)) return false;
        return true;
    }

    /** 错误说明；合法时为空串。 */
    @NonNull
    public String error() {
        String raw = input.getText() == null ? "" : input.getText().toString().trim();
        if (raw.isEmpty()) return "不能为空";
        float parsed = parse();
        if (Float.isNaN(parsed)) return "不是有效数字";
        if (integer && parsed != Math.floor(parsed)) return "必须是整数";
        if (parsed < min) return "不能小于 " + format(min);
        if (parsed > max) return "不能大于 " + format(max);
        return "";
    }

    private void validate() {
        String message = error();
        boolean ok = message.isEmpty();
        error.setText(message);
        error.setVisibility(ok ? GONE : VISIBLE);
        if (onChange != null) onChange.onChange(value(), ok);
    }

    private float parse() {
        String raw = input.getText() == null ? "" : input.getText().toString().trim();
        if (raw.isEmpty() || raw.equals("-") || raw.equals(".") || raw.equals("-.")) {
            return Float.NaN;
        }
        try {
            return Float.parseFloat(raw);
        } catch (NumberFormatException t) {
            return Float.NaN;
        }
    }

    @NonNull
    private String format(float v) {
        if (integer) return String.valueOf(Math.round(v));
        // 去掉多余的尾零：0.70 显示成 0.7，1.00 显示成 1。
        String text = String.format(java.util.Locale.US, "%.3f", v);
        while (text.contains(".") && (text.endsWith("0") || text.endsWith("."))) {
            text = text.substring(0, text.length() - 1);
        }
        return text;
    }
}
