package org.telegram.ox.ui.font;

import android.content.Context;
import android.graphics.Typeface;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

/**
 * 字体加载。
 *
 * <p>设计稿用 DM Sans 做界面文字，等宽用系统等宽。
 * DM Sans 只有拉丁字形，中文会回退到系统字体，这是正常的：
 * Android 的字体回退会按字形逐个找，不会整行换字体。
 *
 * <p>字体文件在 {@code assets/oxfonts/}，从 {@code 产出/fonts/*.woff2} 转的 TTF。
 */
public final class OxFonts {

    private OxFonts() {
    }

    @Nullable private static Typeface regular;
    @Nullable private static Typeface medium;
    @Nullable private static Typeface serif;
    private static boolean loaded;

    /** 正文字体。 */
    @NonNull
    public static Typeface regular(@NonNull Context c) {
        ensure(c);
        return regular != null ? regular : Typeface.DEFAULT;
    }

    /** 中等字重，用于名字、标签、按钮。 */
    @NonNull
    public static Typeface medium(@NonNull Context c) {
        ensure(c);
        return medium != null ? medium : Typeface.DEFAULT_BOLD;
    }

    /**
     * 衬线字体，用于 Agent 名字这类需要气质的地方。
     *
     * <p>设计稿用 Crimson Pro，替代 Claude app 原来的 Tiempos Text。
     */
    @NonNull
    public static Typeface serif(@NonNull Context c) {
        ensure(c);
        return serif != null ? serif : Typeface.SERIF;
    }

    /** 等宽，用于时间戳和代码。 */
    @NonNull
    /**
     * 按用户设置的正文字体族取 Typeface。
     *
     * <p>Q03 的字体族设置原来只改了排版页预览，聊天正文仍固定用
     * {@link #regular}。这里统一入口，正文两条路径都调它。
     */
    public static Typeface body(@NonNull Context c) {
        switch (org.telegram.ox.OxMode.getBodyFont()) {
            case "medium":
                return medium(c);
            case "serif":
                return serif(c);
            case "mono":
                return mono();
            case "regular":
            default:
                return regular(c);
        }
    }

    public static Typeface mono() {
        return Typeface.MONOSPACE;
    }

    private static synchronized void ensure(@NonNull Context c) {
        if (loaded) return;
        loaded = true;
        try {
            regular = Typeface.createFromAsset(c.getAssets(), "oxfonts/DMSans-Regular.ttf");
        } catch (Throwable t) {
            org.telegram.ox.OxLog.w("OxFonts", "操作失败", t);
            regular = null;
        }
        try {
            medium = Typeface.createFromAsset(c.getAssets(), "oxfonts/DMSans-Medium.ttf");
        } catch (Throwable t) {
            org.telegram.ox.OxLog.w("OxFonts", "操作失败", t);
            medium = null;
        }
        try {
            serif = Typeface.createFromAsset(c.getAssets(), "oxfonts/CrimsonPro-Regular.ttf");
        } catch (Throwable t) {
            org.telegram.ox.OxLog.w("OxFonts", "操作失败", t);
            serif = null;
        }
    }
}
