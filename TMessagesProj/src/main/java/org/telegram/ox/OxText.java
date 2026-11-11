package org.telegram.ox;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

public final class OxText {

    private OxText() {}

    /** 中文 / 日文 / 韩文的字符范围（CJK）。 */
    private static boolean isCjk(char c) {
        return (c >= 0x4E00 && c <= 0x9FFF)      // CJK 统一表意
                || (c >= 0x3400 && c <= 0x4DBF)  // 扩展 A
                || (c >= 0x3040 && c <= 0x30FF)  // 平假名 / 片假名
                || (c >= 0xAC00 && c <= 0xD7AF)  // 韩文
                || (c >= 0xFF00 && c <= 0xFFEF); // 全角标点
    }

    /** 西文字母 / 数字。 */
    private static boolean isLatin(char c) {
        return (c >= 'a' && c <= 'z')
                || (c >= 'A' && c <= 'Z')
                || (c >= '0' && c <= '9');
    }

    /**
     * 盘古之白：在中文与西文之间插入半角空格。
     *
     * <p>幂等：对已经处理过的文本再调一次不会多出空格。
     *
     * @param text 原文
     * @return 处理后的文本；null 返回空串
     */
    @NonNull
    public static String pangu(@Nullable String text) {
        if (text == null || text.isEmpty()) return "";
        StringBuilder out = new StringBuilder(text.length() + 16);
        int n = text.length();
        for (int i = 0; i < n; i++) {
            char c = text.charAt(i);
            out.append(c);
            if (i + 1 >= n) break;
            char next = text.charAt(i + 1);
            // 中文 → 西文：加空格
            if (isCjk(c) && isLatin(next)) {
                out.append(' ');
            }
            // 西文 → 中文：加空格
            else if (isLatin(c) && isCjk(next)) {
                out.append(' ');
            }
        }
        return out.toString();
    }

    /**
     * 盘古之白（保护版）：跳过代码块、行内代码、URL。
     *
     * <p>用于聊天正文这种可能含 Markdown 的地方。
     *
     * @param text 原文
     * @return 处理后的文本
     */
    @NonNull
    public static String panguSafe(@Nullable String text) {
        if (text == null || text.isEmpty()) return "";
        StringBuilder out = new StringBuilder(text.length() + 32);
        int n = text.length();
        int i = 0;
        while (i < n) {
            // 代码块 ```...```
            if (i + 2 < n && text.charAt(i) == '`'
                    && text.charAt(i + 1) == '`' && text.charAt(i + 2) == '`') {
                int end = text.indexOf("```", i + 3);
                if (end < 0) end = n - 3;
                out.append(text, i, end + 3);
                i = end + 3;
                continue;
            }
            // 行内代码 `...`
            if (text.charAt(i) == '`') {
                int end = text.indexOf('`', i + 1);
                if (end < 0) end = n - 1;
                out.append(text, i, end + 1);
                i = end + 1;
                continue;
            }
            // URL（http:// 或 https://）
            if (i + 7 < n && (text.startsWith("http://", i) || text.startsWith("https://", i))) {
                int end = i;
                while (end < n && !Character.isWhitespace(text.charAt(end))) end++;
                out.append(text, i, end);
                i = end;
                continue;
            }
            // 普通字符：走 pangu 逻辑
            char c = text.charAt(i);
            out.append(c);
            if (i + 1 < n) {
                char next = text.charAt(i + 1);
                if ((isCjk(c) && isLatin(next)) || (isLatin(c) && isCjk(next))) {
                    out.append(' ');
                }
            }
            i++;
        }
        return out.toString();
    }

    /**
     * 说明文案（给设置页显示）。
     */
    @NonNull
    public static String notice() {
        return "中文与西文之间加半角空格（盘古之白）。代码块、行内代码、URL 不加。";
    }
}
