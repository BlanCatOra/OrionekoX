package org.telegram.ox;

import android.content.Context;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import java.util.ArrayList;
import java.util.List;

/**
 * D-03：启动页展示哪些应用。
 *
 * <p>用户在启动页设置里勾选若干「应用」，启动页每次随机展示其中一个。
 * 勾选状态存 SharedPreferences，逗号分隔。
 */
public final class OxSplashApps {

    private OxSplashApps() {}

    private static final String PREFS = "ox_splash_apps";
    private static final String KEY_SELECTED = "selected";

    /** 一个可展示的应用。 */
    public static final class App {
        @NonNull public final String id;
        @NonNull public final String label;

        App(@NonNull String id, @NonNull String label) {
            this.id = id;
            this.label = label;
        }
    }

    /** 候选应用，顺序即设置页里的显示顺序。 */
    // M2.10：「一起听」原来把「在一起的起始日」当歌曲名显示，属于伪造内容，已移除。
    // 目前没有可用的系统「正在播放」数据源，最近在听只展示真实空态。
    @NonNull
    public static final App[] ALL = {
            new App("recent", "最近在听"),
            new App("days", "在一起多少天"),
            new App("notes", "便签"),
            new App("todo", "待办"),
    };

    /** 按 id 查应用。找不到返回 null。 */
    @Nullable
    public static App byId(@Nullable String id) {
        if (id == null) return null;
        for (App a : ALL) if (a.id.equals(id)) return a;
        return null;
    }

    /** 已勾选的应用 id。没勾过返回全部（默认全开）。 */
    @NonNull
    public static List<String> selected(@NonNull Context ctx) {
        String raw = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
                .getString(KEY_SELECTED, null);
        if (raw == null) {
            List<String> all = new ArrayList<>();
            for (App a : ALL) all.add(a.id);
            return all;
        }
        List<String> out = new ArrayList<>();
        for (String part : raw.split(",")) {
            String id = part.trim();
            if (!id.isEmpty() && byId(id) != null) out.add(id);
        }
        return out;
    }

    /** 设置勾选。空列表视为「不限制」，回落到全部。 */
    public static void setSelected(@NonNull Context ctx, @NonNull List<String> ids) {
        StringBuilder sb = new StringBuilder();
        for (String id : ids) {
            if (byId(id) == null) continue;
            if (sb.length() > 0) sb.append(',');
            sb.append(id);
        }
        ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
                .edit().putString(KEY_SELECTED, sb.toString()).apply();
    }

    /**
     * 随机挑一个已勾选的应用。
     *
     * <p>只勾了一个就返回那一个；一个都没勾返回 null（调用方回落到默认）。
     */
    @Nullable
    public static App pickRandom(@NonNull Context ctx) {
        List<String> ids = selected(ctx);
        if (ids.isEmpty()) return null;
        int index = (int) (Math.random() * ids.size());
        return byId(ids.get(Math.min(index, ids.size() - 1)));
    }
}
