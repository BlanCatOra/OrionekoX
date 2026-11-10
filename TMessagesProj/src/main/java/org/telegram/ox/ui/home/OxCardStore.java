package org.telegram.ox.ui.home;

import android.content.Context;
import android.content.SharedPreferences;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.json.JSONArray;
import org.json.JSONObject;

import java.util.ArrayList;
import java.util.List;

/**
 * 卡片排布的本地存储。
 *
 * <p>存三样：顺序（id 列表）、每张卡的尺寸、哪些卡被隐藏。
 * 用户在编辑态改完，下次打开还是他排的样子。
 *
 * <p>存成一个 JSON 数组，每项 {id, size, hidden}。顺序就是数组顺序。
 */
public final class OxCardStore {

    private static final String PREFS = "ox_home_cards";
    private static final String KEY_LAYOUT = "layout";

    private OxCardStore() {
    }

    /** 一张卡的排布。 */
    public static final class Entry {
        @NonNull public final String id;
        @NonNull public final OxCardSize size;
        public final boolean hidden;

        public Entry(@NonNull String id, @NonNull OxCardSize size, boolean hidden) {
            this.id = id;
            this.size = size;
            this.hidden = hidden;
        }
    }

    /**
     * 读排布。
     *
     * <p>没存过返回空列表，调用方用默认排布。
     */
    @NonNull
    public static List<Entry> load(@NonNull Context ctx) {
        List<Entry> out = new ArrayList<>();
        try {
            SharedPreferences p = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE);
            String raw = p.getString(KEY_LAYOUT, null);
            if (raw == null || raw.isEmpty()) return out;
            JSONArray arr = new JSONArray(raw);
            for (int i = 0; i < arr.length(); i++) {
                JSONObject o = arr.optJSONObject(i);
                if (o == null) continue;
                String id = o.optString("id", "");
                if (id.isEmpty()) continue;
                OxCardSize size = OxCardSize.fromKey(o.optString("size", "1x1"));
                boolean hidden = o.optBoolean("hidden", false);
                out.add(new Entry(id, size, hidden));
            }
        } catch (Throwable t) {
        org.telegram.ox.OxLog.w("OxCardStore", "操作失败", t);
        }
        return out;
    }

    /** 存排布。 */
    public static boolean save(@NonNull Context ctx, @NonNull List<Entry> entries) {
        try {
            JSONArray arr = new JSONArray();
            for (Entry e : entries) {
                JSONObject o = new JSONObject();
                o.put("id", e.id);
                o.put("size", e.size.key);
                o.put("hidden", e.hidden);
                arr.put(o);
            }
            SharedPreferences p = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE);
            return p.edit().putString(KEY_LAYOUT, arr.toString()).commit();
        } catch (Throwable t) {
        org.telegram.ox.OxLog.e("OxCardStore", "读写配置失败", t);
            return false;
        }
    }

    /** 清掉存的排布，回到默认。 */
    public static void clear(@NonNull Context ctx) {
        try {
            ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
                    .edit().remove(KEY_LAYOUT).apply();
        } catch (Throwable t) {
        org.telegram.ox.OxLog.e("OxCardStore", "读写配置失败", t);
        }
    }

    /**
     * 把存的排布套到默认列表上。
     *
     * <p>存的顺序优先；存里没有的卡按默认顺序补在后面；
     * 存里有但默认列表没有的 id 丢掉（卡片被删了）。
     */
    @NonNull
    public static List<OxCardData> apply(@NonNull List<OxCardData> defaults,
                                         @NonNull List<Entry> saved) {
        if (saved.isEmpty()) return defaults;

        List<OxCardData> out = new ArrayList<>();
        List<OxCardData> pool = new ArrayList<>(defaults);

        java.util.Set<String> seen=new java.util.HashSet<>();
        for (Entry e : saved) {
            if(!seen.add(e.id))continue;
            OxCardData found = null;
            for (OxCardData d : pool) {
                if (d.id.equals(e.id)) { found = d; break; }
            }
            if(found==null && e.id.contains("@")) {
                String kind=e.id.substring(0,e.id.indexOf('@'));
                for(OxCardData template:defaults)if(template.id.equals(kind)){found=template.copy(e.id);break;}
                // 实例卡是从模板复制出来的，pool 里放的是模板本身，
                // pool.remove(found) 删不掉（对象不同）。原来没管这一步，
                // 结果模板和实例同时出现在列表里——拖一次多一张卡。
                // 这里按 kind 把模板从 pool 里摘掉。
                if (found != null) {
                    for (int k = 0; k < pool.size(); k++) {
                        if (pool.get(k).id.equals(kind)) { pool.remove(k); break; }
                    }
                }
            }
            if (found == null) continue;
            found.size = e.size;
            found.hidden = e.hidden;
            out.add(found);
            pool.remove(found);
        }

        // 存里没有的补在后面
        out.addAll(pool);
        return out;
    }
}
