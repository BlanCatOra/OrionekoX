package org.telegram.ox.ui.shell;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.view.View;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

/**
 * 应用内无线调试配对码的展开输入与结果反馈（LB38）。
 *
 * <p>六个格子，逐位输入。粘贴支持：一次传入整串会自动分配。校验结果由
 * 调用方回读真实配对结果传入——本类不判断对错。
 *
 * <p>失败保留：校验失败时已输入的码不清空，用户可以直接改一位重试。
 */
public final class OxPairCodeView extends View {

    /** 校验结果。 */
    public enum Result { NONE, CHECKING, OK, FAILED, CANCELLED }

    /** 输入完成回调。 */
    public interface OnComplete {
        void onComplete(@NonNull String code);
    }

    /** 配对码位数。 */
    private static final int DIGITS = 6;
    private static final float CELL_W_DP = 34f;
    private static final float CELL_H_DP = 44f;
    private static final float GAP_DP = 8f;

    private final Paint box = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Paint border = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Paint digit = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Paint hint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final StringBuilder code = new StringBuilder();
    private Result result = Result.NONE;
    private OnComplete onComplete;
    private float cw, ch, gap;

    public OxPairCodeView(@NonNull Context context) {
        super(context);
        float d = getResources().getDisplayMetrics().density;
        cw = CELL_W_DP * d;
        ch = CELL_H_DP * d;
        gap = GAP_DP * d;
        box.setColor(0x1AFFFFFF);
        border.setColor(0x55C8EF6A);
        border.setStyle(Paint.Style.STROKE);
        border.setStrokeWidth(1.5f * d);
        digit.setColor(0xFFF2F0E8);
        digit.setTextSize(20f * getResources().getDisplayMetrics().scaledDensity);
        digit.setTextAlign(Paint.Align.CENTER);
        hint.setColor(0xB3F2F0E8);
        hint.setTextSize(11f * getResources().getDisplayMetrics().scaledDensity);
        hint.setTextAlign(Paint.Align.CENTER);
        setLayerType(LAYER_TYPE_SOFTWARE, null);
    }

    public void setOnComplete(OnComplete l) {
        onComplete = l;
    }

    /** 当前已输入的码。 */
    @NonNull
    public String code() {
        return code.toString();
    }

    /**
     * 粘贴整串。
     *
     * <p>只取数字，超过六位截断。粘贴后如果够六位就触发完成回调。
     */
    public void paste(@Nullable String raw) {
        if (raw == null) return;
        code.setLength(0);
        for (int i = 0; i < raw.length() && code.length() < DIGITS; i++) {
            char c = raw.charAt(i);
            if (c >= '0' && c <= '9') code.append(c);
        }
        result = Result.NONE;
        invalidate();
        if (code.length() == DIGITS && onComplete != null) onComplete.onComplete(code.toString());
    }

    /** 输入一位。 */
    public void append(char c) {
        if (c < '0' || c > '9') return;
        if (code.length() >= DIGITS) return;
        code.append(c);
        result = Result.NONE;
        invalidate();
        if (code.length() == DIGITS && onComplete != null) onComplete.onComplete(code.toString());
    }

    /** 退一位。 */
    public void backspace() {
        if (code.length() == 0) return;
        code.setLength(code.length() - 1);
        result = Result.NONE;
        invalidate();
    }

    /** 取消：清空并标记取消。 */
    public void cancel() {
        code.setLength(0);
        result = Result.CANCELLED;
        invalidate();
    }

    /**
     * 设置真实校验结果。
     *
     * <p>失败时不清空已输入的码——用户改一位就能重试，不用从头输。
     */
    public void setResult(@NonNull Result r) {
        result = r;
        if (r == Result.OK) code.setLength(0);
        invalidate();
    }

    @Override
    protected void onMeasure(int wSpec, int hSpec) {
        float w = DIGITS * cw + (DIGITS - 1) * gap;
        setMeasuredDimension(Math.round(w), Math.round(ch + hint.getTextSize() * 2.2f));
    }

    @Override
    protected void onDraw(@NonNull Canvas canvas) {
        super.onDraw(canvas);
        if (!OxEffect.shouldDraw("wireless_pair", isShown())) return;

        for (int i = 0; i < DIGITS; i++) {
            float left = i * (cw + gap);
            canvas.drawRoundRect(left, 0, left + cw, ch, 8f, 8f, box);
            // 当前待输入的格子描边更亮。
            if (i == code.length() && result == Result.NONE) {
                canvas.drawRoundRect(left, 0, left + cw, ch, 8f, 8f, border);
            }
            if (i < code.length()) {
                canvas.drawText(String.valueOf(code.charAt(i)),
                        left + cw / 2f, ch / 2f + digit.getTextSize() * 0.35f, digit);
            }
        }
        // 结果提示。
        String text = hintText();
        if (!text.isEmpty()) {
            canvas.drawText(text, getWidth() / 2f, ch + hint.getTextSize() * 1.6f, hint);
        }
    }

    /** 结果文案。空串表示不显示。 */
    @NonNull
    private String hintText() {
        switch (result) {
            case CHECKING: return "配对中…";
            case OK: return "配对成功";
            case FAILED: return "配对失败，改一位再试";
            case CANCELLED: return "已取消";
            default: return "";
        }
    }
}
