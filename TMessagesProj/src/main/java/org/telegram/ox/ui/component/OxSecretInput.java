package org.telegram.ox.ui.component;

import android.content.Context;
import android.text.method.PasswordTransformationMethod;
import android.view.View;
import android.view.inputmethod.EditorInfo;
import android.widget.EditText;
import android.widget.LinearLayout;
import android.widget.TextView;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.telegram.ox.OxMode;

/**
 * M3.10 / Q2=A：敏感字段输入的统一实现。
 *
 * <p>同一件事（单行、掩码、显隐切换、禁自动填充、按用户开关决定是否请求系统安全键盘）
 * 原来在引导页、Agent 配置页、终端设置里各写一遍，行为不一致：
 *
 * <ul>
 *   <li>引导页 API Key 有显隐、局域网 Token 没有；</li>
 *   <li>Agent 配置页 API Key 自己拼了一套显示/隐藏，局域网 Token 又是掩码无切换；</li>
 *   <li>三处都在各自判断 {@link OxMode#isSecureKeyboardEnabled()}，改一处漏两处。</li>
 * </ul>
 *
 * <p>这里只做「把某个 EditText 变成敏感字段」和「给一个已有的切换控件绑定行为」，
 * 不改变各页面自己的配色与排版。
 */
public final class OxSecretInput {

    private OxSecretInput() {}

    /**
     * 把输入框做成敏感字段：默认掩码、无联想、禁自动填充，并按隐私开关附加密码输入变体。
     *
     * @param masked 初始是否掩码
     */
    public static void harden(@NonNull EditText field, boolean masked) {
        field.setSingleLine(true);
        field.setImeOptions(field.getImeOptions() | EditorInfo.IME_FLAG_NO_PERSONALIZED_LEARNING);
        if (android.os.Build.VERSION.SDK_INT >= 26) {
            field.setImportantForAutofill(View.IMPORTANT_FOR_AUTOFILL_NO);
        }
        applyMask(field, masked);
    }

    /**
     * 只切换掩码状态，保留光标位置。
     *
     * <p>系统的 {@link PasswordTransformationMethod} 会改变可见字符宽度，直接切换
     * 可能让光标跳到开头；这里把选择位置夹回合法范围。
     */
    public static void applyMask(@NonNull EditText field, boolean masked) {
        int sel = Math.max(0, field.getSelectionEnd());
        int type = android.text.InputType.TYPE_CLASS_TEXT
                | android.text.InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS;
        // Q2=A：只有用户显式开启「敏感字段请求系统安全键盘」时才附加密码变体；
        // 默认不挂，避免 HyperOS 把普通输入识别成密码框而拉起 SECURE 键盘。
        if (OxMode.isSecureKeyboardEnabled()) {
            type |= masked
                    ? android.text.InputType.TYPE_TEXT_VARIATION_PASSWORD
                    : android.text.InputType.TYPE_TEXT_VARIATION_VISIBLE_PASSWORD;
        }
        field.setInputType(type);
        field.setTransformationMethod(masked ? PasswordTransformationMethod.getInstance() : null);
        if (field.getText() != null) {
            field.setSelection(Math.min(sel, field.getText().length()));
        }
    }

    /** 当前是否处于掩码状态。 */
    public static boolean isMasked(@Nullable EditText field) {
        return field != null && field.getTransformationMethod() instanceof PasswordTransformationMethod;
    }

    /**
     * 绑定一个已有的切换控件：点击在掩码/明文之间切换，并把切换控件文案同步成「显示 / 隐藏」。
     *
     * <p>调用方决定切换控件长什么样（引导页是文字链，Agent 配置页是胶囊按钮），
     * 这里只接管状态与文案，避免两处各写一份。
     */
    public static void bindReveal(@NonNull EditText field, @NonNull TextView toggle) {
        toggle.setText(isMasked(field) ? "显示" : "隐藏");
        toggle.setOnClickListener(v -> {
            boolean nowMasked = !isMasked(field);
            applyMask(field, nowMasked);
            toggle.setText(nowMasked ? "显示" : "隐藏");
        });
    }

    /**
     * 生成「输入框 + 显示/隐藏」一行，切换控件沿用调用方的样式。
     *
     * @param toggle 调用方已创建好的切换控件（会被加入这一行）
     * @param gapPx  两者间距（px）
     */
    @NonNull
    public static LinearLayout rowWithReveal(@NonNull Context context,
                                             @NonNull EditText field,
                                             @NonNull TextView toggle,
                                             int gapPx) {
        LinearLayout row = new LinearLayout(context);
        row.setOrientation(LinearLayout.HORIZONTAL);
        row.setGravity(android.view.Gravity.CENTER_VERTICAL);
        row.addView(field, new LinearLayout.LayoutParams(
                0, LinearLayout.LayoutParams.MATCH_PARENT, 1f));
        LinearLayout.LayoutParams tlp = new LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.MATCH_PARENT);
        tlp.leftMargin = gapPx;
        row.addView(toggle, tlp);
        bindReveal(field, toggle);
        return row;
    }
}
