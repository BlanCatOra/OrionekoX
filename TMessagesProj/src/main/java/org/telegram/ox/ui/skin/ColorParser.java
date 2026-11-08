package org.telegram.ox.ui.skin;

import androidx.annotation.ColorInt;
import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

/**
 * 颜色字符串解析。支持三种写法（与 D1-skin.schema.json 的 colorValue 一致）：
 * <ul>
 *   <li>{@code #RRGGBB} / {@code #AARRGGBB}</li>
 *   <li>{@code rgba(r, g, b, a)}，a 是 0–1 的小数</li>
 *   <li>命名色：{@code transparent} / {@code black} / {@code white}</li>
 * </ul>
 *
 * <p>解析失败返回 fallback，不抛异常。
 */
public final class ColorParser {

    private ColorParser() {
    }

    /**
     * @param value    颜色字符串
     * @param fallback 解析失败时返回的值
     * @return ARGB 颜色
     */
    @ColorInt
    public static int parse(@Nullable String value, @ColorInt int fallback) {
        if (value == null) return fallback;
        String s = value.trim();
        if (s.isEmpty()) return fallback;

        // 命名色
        if ("transparent".equalsIgnoreCase(s)) return 0x00000000;
        if ("black".equalsIgnoreCase(s)) return 0xFF000000;
        if ("white".equalsIgnoreCase(s)) return 0xFFFFFFFF;

        // #RGB / #RRGGBB / #AARRGGBB
        if (s.charAt(0) == '#') {
            String hex = s.substring(1);
            try {
                if (hex.length() == 3) {
                    // #RGB 展开成 #RRGGBB
                    int r = Integer.parseInt(hex.substring(0, 1), 16);
                    int g = Integer.parseInt(hex.substring(1, 2), 16);
                    int b = Integer.parseInt(hex.substring(2, 3), 16);
                    return 0xFF000000 | (r * 17) << 16 | (g * 17) << 8 | (b * 17);
                }
                if (hex.length() == 6) {
                    return 0xFF000000 | (int) Long.parseLong(hex, 16);
                }
                if (hex.length() == 8) {
                    return (int) Long.parseLong(hex, 16);
                }
            } catch (NumberFormatException ignored) {
                return fallback;
            }
            return fallback;
        }

        // rgba(r, g, b, a)
        if (s.regionMatches(true, 0, "rgba(", 0, 5) && s.endsWith(")")) {
            String inner = s.substring(5, s.length() - 1);
            String[] parts = inner.split(",");
            if (parts.length != 4) return fallback;
            try {
                int r = clamp255(Integer.parseInt(parts[0].trim()));
                int g = clamp255(Integer.parseInt(parts[1].trim()));
                int b = clamp255(Integer.parseInt(parts[2].trim()));
                float a = Float.parseFloat(parts[3].trim());
                int ai = Math.round(Math.max(0f, Math.min(1f, a)) * 255f);
                return (ai << 24) | (r << 16) | (g << 8) | b;
            } catch (NumberFormatException ignored) {
                return fallback;
            }
        }

        // rgb(r, g, b)
        if (s.regionMatches(true, 0, "rgb(", 0, 4) && s.endsWith(")")) {
            String inner = s.substring(4, s.length() - 1);
            String[] parts = inner.split(",");
            if (parts.length != 3) return fallback;
            try {
                int r = clamp255(Integer.parseInt(parts[0].trim()));
                int g = clamp255(Integer.parseInt(parts[1].trim()));
                int b = clamp255(Integer.parseInt(parts[2].trim()));
                return 0xFF000000 | (r << 16) | (g << 8) | b;
            } catch (NumberFormatException ignored) {
                return fallback;
            }
        }

        return fallback;
    }

    private static int clamp255(int v) {
        return v < 0 ? 0 : (v > 255 ? 255 : v);
    }

    /** 判断字符串是否是合法颜色字面量（不含 $token 引用）。 */
    public static boolean isColorLiteral(@Nullable String value) {
        if (value == null) return false;
        int sentinel = Integer.MIN_VALUE;
        return parse(value, sentinel) != sentinel;
    }

    /** 转成 {@code #AARRGGBB} 形式，调试和导出用。 */
    @NonNull
    public static String toHex(@ColorInt int color) {
        return String.format("#%08X", color);
    }
}
