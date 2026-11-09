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
        // 深色底 + 深色字：对话框卡片是浅色（FFFCF3），原来用
        // 0x1AFFFFFF 白格 + 0xFFF2F0E8 白字，在浅底上完全看不见
        // （实测对话框打开后中间一片空白，onDraw 却在跑）。
        box.setColor(0x14000000);
        border.setColor(0xFF7BA83A);
        border.setStyle(Paint.Style.STROKE);
        border.setStrokeWidth(1.5f * d);
        digit.setColor(0xFF141210);
        digit.setTextSize(20f * getResources().getDisplayMetrics().scaledDensity);
        digit.setTextAlign(Paint.Align.CENTER);
        hint.setColor(0xB3141210);
        hint.setTextSize(11f * getResources().getDisplayMetrics().scaledDensity);
        hint.setTextAlign(Paint.Align.CENTER);
        setLayerType(LAYER_TYPE_SOFTWARE, null);
        // 自绘 View 默认不可点击，onTouchEvent 收不到事件——实测点格子
        // 没有任何日志。必须显式设 clickable。
        setClickable(true);
        setFocusable(true);
        // 进无障碍树：读屏要能念出六位码和结果。
        setImportantForAccessibility(IMPORTANT_FOR_ACCESSIBILITY_YES);
        setContentDescription("配对码，六位数字");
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
        // 用 enabled() 不用 shouldDraw()：后者看 isShown()，而配对码控件
        // 在对话框里 addView 时 isShown() 还是 false——六个格子一帧都不画
        // （实测对话框打开后只有标题和按钮，中间一片空白）。
        if (!OxEffect.enabled("wireless_pair")) return;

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

    /**
     * 触摸输入（LB38 展开输入）。
     *
     * <p>点格子本身不弹键盘——配对码是六位数字，用系统数字键盘输入
     * 更顺手。这里只处理长按粘贴：长按任意位置从剪贴板取六位数字。
     *
     * <p>返回 true 表示消费了事件，避免穿透到对话框。
     */
    /** 输入回调：宿主接系统数字键盘。 */
    public interface OnRequestInput {
        void onRequestInput();
    }

    @Nullable private OnRequestInput onRequestInput;

    /** 设置输入请求回调（点格子时调，宿主弹数字键盘）。 */
    public void setOnRequestInput(@Nullable OnRequestInput next) {
        onRequestInput = next;
    }

    @Override
    public boolean onTouchEvent(@NonNull android.view.MotionEvent e) {
        if (e.getActionMasked() == android.view.MotionEvent.ACTION_DOWN) {
            // 父容器是 ScrollView，会拦截触摸做滚动——实测点格子没有任何
            // 日志。这里禁止父容器拦截，事件才会到本 View。
            android.view.ViewParent parent = getParent();
            if (parent != null) parent.requestDisallowInterceptTouchEvent(true);
            return true;
        }
        if (e.getActionMasked() != android.view.MotionEvent.ACTION_UP) return true;
        // 短按：请求宿主弹数字键盘（LB38 展开输入）。
        //
        // 自绘 View 没有输入焦点，input text 进不来。点一下让宿主弹
        // 系统数字键盘，用户才能真正输入——这是「展开输入」的应有之义。
        if (e.getEventTime() - e.getDownTime() <= 500) {
            if (onRequestInput != null) onRequestInput.onRequestInput();
            return true;
        }
        // 长按（>500ms）粘贴。
        if (e.getEventTime() - e.getDownTime() > 500) {
            try {
                android.content.ClipboardManager cm =
                        (android.content.ClipboardManager) getContext()
                                .getSystemService(android.content.Context.CLIPBOARD_SERVICE);
                if (cm != null && cm.hasPrimaryClip()) {
                    android.content.ClipData clip = cm.getPrimaryClip();
                    if (clip != null && clip.getItemCount() > 0) {
                        CharSequence text = clip.getItemAt(0).coerceToText(getContext());
                        if (text != null) paste(text.toString());
                    }
                }
            } catch (Throwable ignored) {
                // 剪贴板读不到就什么都不做，不弹假提示。
            }
        }
        return true;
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
