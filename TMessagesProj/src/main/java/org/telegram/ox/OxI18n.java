package org.telegram.ox;

import android.content.Context;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;
import androidx.annotation.StringRes;

/**
 * K-05：OxUI 的 i18n 入口。
 *
 * <p>背景：OxUI 里有 3400+ 处硬编码中文（`setText("记忆")` 这种），
 * 系统切英文后界面还是中文。这个类提供统一入口，迁移时逐处替换。
 *
 * <p>用法：
 * <pre>
 *   // 原来
 *   title.setText("记忆");
 *   // 改成
 *   title.setText(OxI18n.t(ctx, R.string.OxPageMemory));
 * </pre>
 *
 * <p>为什么不用 {@code context.getString()} 直接调：OxUI 里有大量
 * 静态方法拿不到 Context，还有一批在构造期就要文案的地方。这层封装
 * 让「拿不到 Context」时可以退回中文兜底，不至于崩。
 *
 * <p>兜底策略：资源缺失时返回传入的 fallback（通常是原中文），
 * 保证迁移过程中界面不会变空白。
 */
public final class OxI18n {

    private OxI18n() {}

    /**
     * 取本地化字符串。
     *
     * @param ctx      上下文，可为 null（null 时返回 fallback）
     * @param resId    字符串资源 id
     * @param fallback 资源缺失时的兜底文案（一般是原中文）
     */
    @NonNull
    public static String t(@Nullable Context ctx, @StringRes int resId,
                           @NonNull String fallback) {
        if (ctx == null || resId == 0) return fallback;
        try {
            String s = ctx.getString(resId);
            return s == null || s.isEmpty() ? fallback : s;
        } catch (Throwable t) {
            return fallback;
        }
    }

    /**
     * 取本地化字符串（无兜底）。
     *
     * <p>资源缺失时返回空串——调用方自己决定怎么处理。
     */
    @NonNull
    public static String t(@Nullable Context ctx, @StringRes int resId) {
        if (ctx == null || resId == 0) return "";
        try {
            String s = ctx.getString(resId);
            return s == null ? "" : s;
        } catch (Throwable t) {
            return "";
        }
    }

    /**
     * 带格式参数的本地化字符串。
     */
    @NonNull
    public static String t(@Nullable Context ctx, @StringRes int resId,
                           @NonNull String fallback, @NonNull Object... args) {
        if (ctx == null || resId == 0) return fallback;
        try {
            String s = ctx.getString(resId, args);
            return s == null || s.isEmpty() ? fallback : s;
        } catch (Throwable t) {
            return fallback;
        }
    }

    /**
     * 当前是否中文环境。
     *
     * <p>用于少数「中英文法结构不同、没法直接换词」的地方。
     */
    public static boolean isChinese(@Nullable Context ctx) {
        if (ctx == null) return true;
        try {
            // minSdk 23，getLocales() 要 24，用 locale 字段（API 1 起就有）。
            java.util.Locale loc = ctx.getResources().getConfiguration().locale;
            return loc != null && "zh".equals(loc.getLanguage());
        } catch (Throwable t) {
            return true;
        }
    }
}
