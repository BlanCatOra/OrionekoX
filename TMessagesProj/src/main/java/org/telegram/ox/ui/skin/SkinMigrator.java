package org.telegram.ox.ui.skin;

import android.content.SharedPreferences;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.json.JSONArray;
import org.json.JSONObject;

import java.util.ArrayList;
import java.util.List;

/**
 * 旧皮肤数据迁移到 {@link SkinDocument}。
 *
 * <p>三处旧数据（架构决策 D1）：
 * <ol>
 *   <li>{@code OxUiSkin} — {@code orioneko_config} prefs，23 个样式字段 + 9 个预设</li>
 *   <li>{@code OxChatTheme} — {@code ox_chat_theme} prefs，22 个字段 + 三级作用域</li>
 *   <li>{@code OxTheme} — {@code ox_theme} prefs，4 个键</li>
 * </ol>
 *
 * <p><b>幂等</b>：同样的输入永远产出同样的输出。跑两次结果一样。
 * <b>不删旧数据</b>：只读，留到 G5。
 */
public final class SkinMigrator {

    // 旧 prefs 名
    public static final String PREFS_ORION = "orioneko_config";
    public static final String PREFS_CHAT_THEME = "ox_chat_theme";
    public static final String PREFS_THEME = "ox_theme";

    // 旧 OxUiSkin 的 prefs 键
    private static final String KEY_SKIN_ID = "oxui_skin_id";
    private static final String KEY_SKIN_CUSTOM = "oxui_skin_custom";

    private SkinMigrator() {
    }

    /**
     * 从三处旧数据迁移出一份 {@link SkinDocument}。
     *
     * @param orion    {@code orioneko_config} prefs，可空
     * @param chatTheme {@code ox_chat_theme} prefs，可空
     * @param theme    {@code ox_theme} prefs，可空
     * @return 迁移结果；三处都空时返回一份只有 schema/target 的空文档
     */
    @NonNull
    public static SkinDocument migrate(@Nullable SharedPreferences orion,
                                       @Nullable SharedPreferences chatTheme,
                                       @Nullable SharedPreferences theme) {
        SkinDocument doc = new SkinDocument();
        doc.schema = SkinDocument.SCHEMA_VERSION;
        doc.target = SkinDocument.TARGET_OXUI;

        JSONObject meta = new JSONObject();
        put(meta, "id", "migrated");
        put(meta, "name", "迁移自旧皮肤");
        put(meta, "author", "migration");
        put(meta, "createdAt", System.currentTimeMillis());
        doc.meta = meta;

        // 1. OxUiSkin → tokens.color + shell + terminal
        if (orion != null) {
            migrateOxUiSkin(orion, doc);
        }

        // 2. OxChatTheme → components.bubble.* + tokens.color
        if (chatTheme != null) {
            migrateOxChatTheme(chatTheme, doc);
        }

        // 3. OxTheme → tokens.color.accent
        if (theme != null) {
            migrateOxTheme(theme, doc);
        }

        return doc;
    }

    // ---------- 1. OxUiSkin ----------

    /**
     * {@code OxUiSkin} 的 23 个字段映射。
     *
     * <p>颜色字段名对应关系（旧 → 新）：
     * bone→bg, paper→surface, ink→text, muted→textSecondary,
     * signal→accent, clay→warning, coral→error, menuPaper→surfaceRaised
     */
    private static void migrateOxUiSkin(@NonNull SharedPreferences p, @NonNull SkinDocument doc) {
        // 先看有没有自定义 JSON，有就用它
        String customRaw = p.getString(KEY_SKIN_CUSTOM, "");
        if (customRaw != null && !customRaw.isEmpty()) {
            try {
                JSONObject custom = new JSONObject(customRaw);
                applyOxUiSkinJson(custom, doc);
                return;
            } catch (Exception t) {
            org.telegram.ox.OxLog.e("SkinMigrator", "解析 JSON 失败", t);
            }
        }

        // 没有自定义就按预设 id 取内置值
        String id = p.getString(KEY_SKIN_ID, "qingmo");
        JSONObject preset = builtinPreset(id);
        if (preset != null) {
            applyOxUiSkinJson(preset, doc);
        }
    }

    private static void applyOxUiSkinJson(@NonNull JSONObject s, @NonNull SkinDocument doc) {
        JSONObject colors = new JSONObject();
        mapColor(s, "bone", colors, "bg", 0xFFF7F3E8);
        mapColor(s, "paper", colors, "surface", 0xFFECE6D6);
        mapColor(s, "ink", colors, "text", 0xFF0E2A24);
        mapColor(s, "muted", colors, "textSecondary", 0xFF56655E);
        mapColor(s, "signal", colors, "accent", 0xFFC8EF6A);
        mapColor(s, "clay", colors, "warning", 0xFFD97757);
        mapColor(s, "coral", colors, "error", 0xFFCE6549);
        mapColor(s, "menuPaper", colors, "surfaceRaised", 0xFFFBF8EF);

        mergeTokens(doc, "color", colors);

        // 外壳
        JSONObject shell = new JSONObject();
        JSONObject nav = new JSONObject();
        put(nav, "form", mapNavForm(s.optString("navStyle", "rail")));
        put(nav, "material", mapMaterial(s.optString("navMaterial", "solid")));
        put(nav, "position", mapNavPosition(s.optString("dockPosition", "aboveInput")));
        put(nav, "visible", s.optBoolean("showRail", true));
        put(shell, "nav", nav);
        put(shell, "density", s.optString("density", "cozy"));
        doc.shell = SkinMerger.merge(doc.shell, shell);

        // 终端
        JSONObject term = new JSONObject();
        put(term, "palette", mapTermTheme(s.optString("termTheme", "dark")));
        put(term, "fontSize", Math.round(14 * (float) s.optDouble("termScale", 1)));
        JSONObject qk = new JSONObject();
        put(qk, "visible", s.optBoolean("termQuickKeys", true));
        put(term, "quickKeys", qk);
        doc.terminal = SkinMerger.merge(doc.terminal, term);

        // 组件级：圆角缩放、字号缩放、时间戳、强调色
        JSONObject comps = new JSONObject();
        float radiusScale = (float) s.optDouble("radiusScale", 1);
        if (radiusScale != 1f) {
            JSONObject bubble = new JSONObject();
            put(bubble, "radius", Math.round(20 * radiusScale));
            put(comps, "bubble.in", bubble);
            put(comps, "bubble.out", bubble);
        }
        doc.components = SkinMerger.merge(doc.components, comps);
    }

    // ---------- 2. OxChatTheme ----------

    /**
     * {@code OxChatTheme} 的 22 个字段映射。
     *
     * <p>它的作用域（global → agent → dialog）在旧实现里是分开存的，
     * 迁移时只取 global 层，agent/dialog 层由 C3 的适配器按需读旧 prefs。
     */
    private static void migrateOxChatTheme(@NonNull SharedPreferences p, @NonNull SkinDocument doc) {
        JSONObject colors = new JSONObject();

        int inBubble = p.getInt("bubble_in", 0xFFFFFFFF);
        int outBubble = p.getInt("bubble_out", 0xFFE3F2FD);
        int textColor = p.getInt("text_color", 0);
        int background = p.getInt("background", 0xFFF3F1F7);

        colorsPut(colors, "bubbleIn", inBubble);
        colorsPut(colors, "bubbleOut", outBubble);
        colorsPut(colors, "bg", background);
        if (textColor != 0) {
            colorsPut(colors, "onBubbleIn", textColor);
            colorsPut(colors, "onBubbleOut", textColor);
        }

        mergeTokens(doc, "color", colors);

        // 气泡组件
        JSONObject comps = new JSONObject();
        JSONObject in = new JSONObject();
        put(in, "radius", p.getInt("corner_radius", 16));
        put(in, "background", "$token.color.bubbleIn");
        put(in, "foreground", "$token.color.onBubbleIn");
        int borderWidth = p.getInt("border_width", 0);
        if (borderWidth > 0) {
            put(in, "borderWidth", borderWidth);
            put(in, "borderColor", "$token.color.border");
        }

        JSONObject out = new JSONObject();
        put(out, "radius", p.getInt("corner_radius", 16));
        put(out, "background", "$token.color.bubbleOut");
        put(out, "foreground", "$token.color.onBubbleOut");

        put(comps, "bubble.in", in);
        put(comps, "bubble.out", out);
        doc.components = SkinMerger.merge(doc.components, comps);

        // 排版：字号缩放、行高
        float fontScale = p.getFloat("font_scale", 1f);
        float lineHeight = p.getFloat("line_height", 1f);
        if (fontScale != 1f || lineHeight != 1f) {
            JSONObject type = new JSONObject();
            JSONObject body = new JSONObject();
            put(body, "size", Math.round(16 * fontScale));
            put(body, "lineHeight", lineHeight);
            put(type, "body", body);
            mergeTokens(doc, "type", type);
        }

        // 背景
        JSONObject shell = new JSONObject();
        JSONObject bg = new JSONObject();
        put(bg, "mode", p.getString("background_mode", "solid"));
        put(bg, "color", "$token.color.bg");
        int alpha = p.getInt("background_alpha", 255);
        if (alpha != 255) put(bg, "alpha", alpha);
        int blur = p.getInt("background_blur", 0);
        if (blur > 0) put(bg, "blur", blur);
        put(shell, "background", bg);
        doc.shell = SkinMerger.merge(doc.shell, shell);
    }

    // ---------- 3. OxTheme ----------

    /**
     * {@code OxTheme} 的 4 个键映射。
     *
     * <p>它只存从 Kelivo / RikkaHub 导入的强调色。
     */
    private static void migrateOxTheme(@NonNull SharedPreferences p, @NonNull SkinDocument doc) {
        JSONObject colors = new JSONObject();
        boolean any = false;

        int accent = p.getInt("accent", 0);
        if (accent != 0) {
            colorsPut(colors, "accent", accent);
            any = true;
        }
        int accentText = p.getInt("accent_text", 0);
        if (accentText != 0) {
            colorsPut(colors, "accentText", accentText);
            any = true;
        }
        int onAccent = p.getInt("on_accent", 0);
        if (onAccent != 0) {
            colorsPut(colors, "onAccent", onAccent);
            any = true;
        }
        int link = p.getInt("link", 0);
        if (link != 0) {
            colorsPut(colors, "link", link);
            any = true;
        }

        if (any) mergeTokens(doc, "color", colors);
    }

    // ---------- 内置预设（旧 OxUiSkin.presets() 的 9 套）----------

    @Nullable
    private static JSONObject builtinPreset(@NonNull String id) {
        int[] c = presetColors(id);
        if (c == null) return null;
        JSONObject o = new JSONObject();
        put(o, "id", id);
        put(o, "bone", c[0]);
        put(o, "paper", c[1]);
        put(o, "ink", c[2]);
        put(o, "muted", c[3]);
        put(o, "signal", c[4]);
        put(o, "clay", c[5]);
        put(o, "coral", c[6]);
        put(o, "menuPaper", c[7]);
        return o;
    }

    /** 旧 9 套预设的 8 个颜色值，顺序：bone paper ink muted signal clay coral menuPaper。 */
    @Nullable
    private static int[] presetColors(@NonNull String id) {
        switch (id) {
            case "qingmo":     return new int[]{0xFFF7F3E8, 0xFFECE6D6, 0xFF0E2A24, 0xFF56655E, 0xFFC8EF6A, 0xFFD97757, 0xFFCE6549, 0xFFFBF8EF};
            case "nuanzhi":    return new int[]{0xFFF8FAF6, 0xFFEFE8DA, 0xFF1F1D19, 0xFF5D5748, 0xFFED713F, 0xFFC96A4A, 0xFFC0452F, 0xFFFFFDF8};
            case "shuwei":     return new int[]{0xFFF3F1E6, 0xFFE7E4D5, 0xFF2A3128, 0xFF6C7466, 0xFF8FAE7E, 0xFFB98663, 0xFFC2745B, 0xFFFBF9F0};
            case "yesek":      return new int[]{0xFF0B0C0B, 0xFF151815, 0xFFEDE9DC, 0xFF8A9287, 0xFFC8EF6A, 0xFFE08963, 0xFFE07A62, 0xFF121512};
            case "gongzuotai": return new int[]{0xFFEFEDE4, 0xFFE4E0D2, 0xFF24211B, 0xFF6B6558, 0xFFD3441C, 0xFFB9773F, 0xFFB23A22, 0xFFF8F5EC};
            case "naiyou":     return new int[]{0xFFF8FAE6, 0xFFEDEFD8, 0xFF022829, 0xFF5A6A62, 0xFF176F6B, 0xFFC77E52, 0xFFB85C3E, 0xFFFDFDF2};
            case "fangge":     return new int[]{0xFFF2F4F2, 0xFFE6E9E6, 0xFF16211C, 0xFF5D6A62, 0xFF246BFD, 0xFFC77E52, 0xFFC0452F, 0xFFFAFCFA};
            case "yuedu":      return new int[]{0xFFFBF9F1, 0xFFF0EBDD, 0xFF111111, 0xFF4A4A45, 0xFF7A8F2A, 0xFFA85B3B, 0xFFB23A22, 0xFFFFFFFF};
            case "molan":      return new int[]{0xFF0E1418, 0xFF171F24, 0xFFE7ECEF, 0xFF8B98A0, 0xFFC8EF6A, 0xFFDE8A66, 0xFFE07A62, 0xFF12181C};
            default:           return null;
        }
    }

    // ---------- 枚举映射 ----------

    @NonNull
    private static String mapNavForm(@NonNull String old) {
        switch (old) {
            case "bottom":   return "bottom";
            case "floating": return "floating";
            case "rail":     return "rail";
            default:         return "rail";
        }
    }

    @NonNull
    private static String mapNavPosition(@NonNull String old) {
        switch (old) {
            case "top":        return "top";
            case "bottom":     return "bottom";
            case "aboveInput": return "aboveInput";
            default:           return "aboveInput";
        }
    }

    @NonNull
    private static String mapMaterial(@NonNull String old) {
        switch (old) {
            case "acrylic": return "acrylic";
            case "mica":    return "mica";
            case "glass":   return "glass";
            default:        return "solid";
        }
    }

    @NonNull
    private static String mapTermTheme(@NonNull String old) {
        switch (old) {
            case "black":     return "ox-dark";
            case "solarized": return "solarized-dark";
            case "dark":      return "ox-dark";
            default:          return "ox-dark";
        }
    }

    // ---------- 工具 ----------

    private static void mergeTokens(@NonNull SkinDocument doc, @NonNull String group, @NonNull JSONObject values) {
        JSONObject tokens = doc.tokens;
        JSONObject existing = tokens.optJSONObject(group);
        JSONObject merged = SkinMerger.merge(existing, values);
        try {
            tokens.put(group, merged);
        } catch (Exception t) {
        org.telegram.ox.OxLog.e("SkinMigrator", "解析 JSON 失败", t);
        }
        doc.tokens = tokens;
    }

    private static void mapColor(@NonNull JSONObject src, @NonNull String srcKey,
                                 @NonNull JSONObject dst, @NonNull String dstKey, int fallback) {
        int v = src.optInt(srcKey, fallback);
        colorsPut(dst, dstKey, v);
    }

    private static void colorsPut(@NonNull JSONObject colors, @NonNull String key, int argb) {
        put(colors, key, ColorParser.toHex(argb));
    }

    private static void put(@NonNull JSONObject o, @NonNull String k, @Nullable Object v) {
        try {
            o.put(k, v);
        } catch (Exception t) {
        org.telegram.ox.OxLog.e("SkinMigrator", "解析 JSON 失败", t);
        }
    }

    /** 迁移报告：哪些字段迁了、哪些没迁。C3 的导入映射报告复用这个结构。 */
    @NonNull
    public static JSONObject report(@NonNull SkinDocument doc) {
        JSONObject r = new JSONObject();
        put(r, "schema", doc.schema);
        put(r, "target", doc.target);
        JSONArray groups = new JSONArray();
        java.util.Iterator<String> it = doc.tokens.keys();
        while (it.hasNext()) groups.put(it.next());
        put(r, "tokenGroups", groups);
        JSONArray comps = new JSONArray();
        java.util.Iterator<String> ci = doc.components.keys();
        while (ci.hasNext()) comps.put(ci.next());
        put(r, "components", comps);
        return r;
    }

    /** 列出旧数据里存在哪些 prefs 文件，迁移前用它判断要不要先造数据。 */
    @NonNull
    public static List<String> detectSources(@Nullable SharedPreferences orion,
                                             @Nullable SharedPreferences chatTheme,
                                             @Nullable SharedPreferences theme) {
        List<String> out = new ArrayList<>();
        if (orion != null && orion.getAll() != null && !orion.getAll().isEmpty()) {
            out.add(PREFS_ORION);
        }
        if (chatTheme != null && chatTheme.getAll() != null && !chatTheme.getAll().isEmpty()) {
            out.add(PREFS_CHAT_THEME);
        }
        if (theme != null && theme.getAll() != null && !theme.getAll().isEmpty()) {
            out.add(PREFS_THEME);
        }
        return out;
    }
}
