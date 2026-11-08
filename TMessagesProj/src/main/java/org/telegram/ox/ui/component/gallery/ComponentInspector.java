package org.telegram.ox.ui.component.gallery;

import android.app.Activity;
import android.view.View;
import android.view.ViewGroup;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.json.JSONArray;
import org.json.JSONObject;

/**
 * 组件自省：把当前界面里所有带 {@code ox_component} tag 的 View 导出成 JSON。
 *
 * <p>C3 的「点哪改哪」和 DIY 覆盖率统计靠这个。遍历整棵 View 树，
 * 收集 id、变体、屏幕坐标、尺寸。
 */
public final class ComponentInspector {

    private ComponentInspector() {
    }

    /**
     * 导出一棵 View 树里所有 OxUI 组件。
     *
     * @return JSON 数组，每项 {@code {id, variant, x, y, w, h}}
     */
    @NonNull
    public static JSONArray export(@Nullable View root) {
        JSONArray out = new JSONArray();
        if (root == null) return out;
        collect(root, out);
        return out;
    }

    private static void collect(@NonNull View v, @NonNull JSONArray out) {
        Object tag = v.getTag(org.telegram.ox.R.id.ox_component);
        if (tag instanceof String) {
            try {
                int[] loc = new int[2];
                v.getLocationOnScreen(loc);
                JSONObject o = new JSONObject();
                o.put("id", tag);
                o.put("x", loc[0]);
                o.put("y", loc[1]);
                o.put("w", v.getWidth());
                o.put("h", v.getHeight());
                o.put("visible", v.getVisibility() == View.VISIBLE);
                out.put(o);
            } catch (Exception t) {
            org.telegram.ox.OxLog.w("ComponentInspector", "操作失败", t);
            }
        }
        if (v instanceof ViewGroup) {
            ViewGroup g = (ViewGroup) v;
            for (int i = 0; i < g.getChildCount(); i++) {
                collect(g.getChildAt(i), out);
            }
        }
    }

    /** 从 Activity 导出。 */
    @NonNull
    public static JSONArray export(@Nullable Activity activity) {
        if (activity == null) return new JSONArray();
        return export(activity.getWindow().getDecorView());
    }
}
