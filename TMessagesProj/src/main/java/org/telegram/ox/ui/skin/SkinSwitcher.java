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
     * E-12：跟随系统深浅色。
     *
     * <p>原来 app 只认「用户手动切过的皮肤」，系统切到浅色后 app 仍是深色——
     * 用户说「做了，也没什么感觉不好的地方」，但实际根本没跟随系统。
     *
     * <p>规则：用户手动切过（存盘里有记录）就以存盘为准；没切过就跟系统。
     *
     * @return 切换成功返回 true
     */
    public static boolean followSystem(@NonNull Context ctx) {
        // 用户手动切过就不覆盖。
        if (userChoseExplicitly(ctx)) return false;
        // U03 / Q4：现代材质默认深色（解决自动文字反差观感，首页与全局初始一致），
        // 不能因为手机系统处于浅色模式就在未手动选择时把默认深色覆写成浅色并落盘。
        if (org.telegram.ox.OxMode.isModernMaterialEnabled()) {
            SkinDocument cur = SkinEngine.document();
            if (cur != null && cur.isDark()) return false;
            return setDark(ctx, true);
        }
        boolean systemDark = isSystemDark(ctx);
        SkinDocument cur = SkinEngine.document();
        if (cur != null && cur.isDark() == systemDark) return false;
        return setDark(ctx, systemDark);
    }

    /** 用户是否手动切过深浅。 */
    private static boolean userChoseExplicitly(@NonNull Context ctx) {
        return ctx.getSharedPreferences("ox_skin", Context.MODE_PRIVATE)
                .getBoolean("user_chose_dark", false);
    }

    /** 标记用户手动切过。 */
    public static void markUserChose(@NonNull Context ctx) {
        ctx.getSharedPreferences("ox_skin", Context.MODE_PRIVATE)
                .edit().putBoolean("user_chose_dark", true).apply();
    }

    /** 系统当前是否深色。 */
    private static boolean isSystemDark(@NonNull Context ctx) {
        try {
            int mode = ctx.getResources().getConfiguration().uiMode
                    & android.content.res.Configuration.UI_MODE_NIGHT_MASK;
            return mode == android.content.res.Configuration.UI_MODE_NIGHT_YES;
        } catch (Throwable t) {
            return true;
        }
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
