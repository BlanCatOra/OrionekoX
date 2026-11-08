package org.telegram.ox.ui.skin;

import android.content.Context;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.json.JSONObject;

import java.io.InputStream;

/**
 * 明暗切换。
 *
 * <p>皮肤是成对的：qingmo-light / qingmo-dark。
 * 切深色不是改一个标志位，是换整套皮肤文档。
 *
 * <p>切的时候记住当前是哪套基础皮肤（青墨 / 暖纸 / 鼠尾草 …），
 * 只换明暗后缀，不跳回默认。
 */
public final class SkinSwitcher {

    private static final String ASSET = "oxskin/all-skins.json";
    private static final String PREFS = "ox_dark_style";
    private static final String KEY_STYLE = "style";

    private SkinSwitcher() {
    }

    /** 读当前深色风格。 */
    @NonNull
    public static DarkStyle getStyle(@NonNull Context ctx) {
        try {
            String k = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
                    .getString(KEY_STYLE, DarkStyle.DEFAULT.key);
            return DarkStyle.fromKey(k);
        } catch (Throwable e) {
            return DarkStyle.DEFAULT;
        }
    }

    /** 存深色风格。 */
    public static void setStyle(@NonNull Context ctx, @NonNull DarkStyle style) {
        try {
            ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
                    .edit().putString(KEY_STYLE, style.key).apply();
        } catch (Throwable t) {
        org.telegram.ox.OxLog.e("SkinSwitcher", "读写配置失败", t);
        }
    }

    /**
     * 换深色风格，立刻生效。
     *
     * <p>重新加载当前基础皮肤的深色版，再套上风格。
     * 已经是深色就直接换风格，不用重载。
     */
    public static boolean applyStyle(@NonNull Context ctx, @NonNull DarkStyle style) {
        setStyle(ctx, style);

        SkinDocument cur = SkinEngine.document();
        if (cur == null || !cur.isDark()) {
            // 当前不是深色，切到深色再套风格
            setDark(ctx, true);
            cur = SkinEngine.document();
            if (cur == null) return false;
        } else {
            // 已经是深色：重载原始深色版，避免风格叠加
            String base = baseOf(cur);
            SkinDocument fresh = loadPreset(ctx, base + "-dark");
            if (fresh != null) {
                SkinEngine.setDocument(fresh, fresh.tokens, true);
                cur = fresh;
            }
        }

        DarkStyleApplier.apply(cur, style);
        SkinEngine.setDocument(cur, cur.tokens, true);

        try {
            new SkinStore(ctx.getFilesDir()).saveCurrent(cur);
        } catch (Throwable t) {
        org.telegram.ox.OxLog.w("SkinSwitcher", "操作失败", t);
        }
        return true;
    }

    /**
     * 切换明暗。
     *
     * @param ctx  上下文，用来读 assets
     * @param dark true 切深色，false 切浅色
     * @return 切成功返回 true
     */
    public static boolean setDark(@NonNull Context ctx, boolean dark) {
        SkinDocument cur = SkinEngine.document();
        String base = baseOf(cur);
        String key = base + (dark ? "-dark" : "-light");

        SkinDocument next = loadPreset(ctx, key);
        if (next == null) {
            // 这套没有对应明暗，退回默认
            next = loadPreset(ctx, dark ? "qingmo-dark" : "qingmo-light");
        }
        if (next == null) return false;

        // 切到深色时套上用户选的深色风格
        if (next.isDark()) {
            DarkStyleApplier.apply(next, getStyle(ctx));
        }

        SkinEngine.setDocument(next, next.tokens, next.isDark());

        // 存盘：不存的话重启又回默认皮肤
        try {
            new SkinStore(ctx.getFilesDir()).saveCurrent(next);
        } catch (Throwable t) {
        org.telegram.ox.OxLog.w("SkinSwitcher", "操作失败", t);
        }
        return true;
    }

    /**
     * 从皮肤 id 里取基础名。
     *
     * <p>{@code qingmo-dark} → {@code qingmo}。
     * 取不到就返回 {@code qingmo}。
     */
    @NonNull
    private static String baseOf(@Nullable SkinDocument doc) {
        if (doc == null) return "qingmo";
        String id = doc.id();
        if (id.isEmpty()) return "qingmo";
        if (id.endsWith("-light")) return id.substring(0, id.length() - 6);
        if (id.endsWith("-dark")) return id.substring(0, id.length() - 5);
        return id;
    }

    /** 从 assets 读一套预设。 */
    @Nullable
    private static SkinDocument loadPreset(@NonNull Context ctx, @NonNull String key) {
        try {
            InputStream in = ctx.getAssets().open(ASSET);
            byte[] buf = new byte[in.available()];
            int read = in.read(buf);
            in.close();
            JSONObject all = new JSONObject(new String(buf, 0, read, "UTF-8"));
            JSONObject o = all.optJSONObject(key);
            return o == null ? null : SkinDocument.fromJson(o);
        } catch (Throwable e) {
            return null;
        }
    }
}
