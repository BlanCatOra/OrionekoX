package org.telegram.ox.ui.skin;

import androidx.annotation.ColorInt;
import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.json.JSONObject;

import java.util.Collections;
import java.util.HashMap;
import java.util.Iterator;
import java.util.Map;

/**
 * 一次样式解析的结果：某个组件在某个变体、某个状态、某个作用域下的最终属性值。
 *
 * <p>合并和 {@code $token} 解析在构造时一次做完（晚绑定，见架构决策 D5），
 * 之后取值是纯查表，没有递归、没有 JSON 解析。
 *
 * <p>属性值有三种形态，分别用 {@link #color}、{@link #dimen}、{@link #string} 取：
 * <ul>
 *   <li>颜色：解析成 {@code int}（ARGB）</li>
 *   <li>尺寸：解析成 {@code float}（dp）</li>
 *   <li>其它：字符串、布尔</li>
 * </ul>
 *
 * <p>取不到的属性返回调用方给的 fallback，不抛异常。这是刻意的：
 * 皮肤写错一个属性名不该让界面崩。
 */
public final class ResolvedStyle {

    /** 属性名 → 已解析的值。值只可能是 Integer / Float / String / Boolean。 */
    @NonNull private final Map<String, Object> values;

    /** 这个结果对应的皮肤版本号，用于缓存失效判断。 */
    public final int revision;

    ResolvedStyle(@NonNull Map<String, Object> values, int revision) {
        this.values = values;
        this.revision = revision;
    }

    static ResolvedStyle empty(int revision) {
        return new ResolvedStyle(Collections.<String, Object>emptyMap(), revision);
    }

    /** 从已解析的 JSON 构造。值必须已经过 token 解析。 */
    static ResolvedStyle fromJson(@Nullable JSONObject o, int revision) {
        if (o == null) return empty(revision);
        Map<String, Object> m = new HashMap<>();
        Iterator<String> keys = o.keys();
        while (keys.hasNext()) {
            String k = keys.next();
            Object v = o.opt(k);
            if (v == null || v == JSONObject.NULL) continue;
            if (v instanceof Number) {
                m.put(k, ((Number) v).floatValue());
            } else if (v instanceof Boolean) {
                m.put(k, v);
            } else {
                m.put(k, String.valueOf(v));
            }
        }
        return new ResolvedStyle(m, revision);
    }

    // ---------- 取值 ----------

    /** 取颜色。值不是颜色时返回 fallback。 */
    @ColorInt
    public int color(@NonNull String prop, @ColorInt int fallback) {
        Object v = values.get(prop);
        if (v instanceof Integer) return (Integer) v;
        if (v instanceof String) {
            int parsed = ColorParser.parse((String) v, Integer.MIN_VALUE);
            if (parsed != Integer.MIN_VALUE) return parsed;
        }
        return fallback;
    }

    /** 取尺寸（dp）。值不是数字时返回 fallback。 */
    public float dimen(@NonNull String prop, float fallback) {
        Object v = values.get(prop);
        if (v instanceof Float) return (Float) v;
        if (v instanceof Integer) return (Integer) v;
        if (v instanceof String) {
            try {
                return Float.parseFloat((String) v);
            } catch (NumberFormatException ignored) {
            }
        }
        return fallback;
    }

    /** 取尺寸并转成像素。 */
    public int dimenPx(@NonNull String prop, float fallbackDp, float density) {
        return Math.round(dimen(prop, fallbackDp) * density);
    }

    /** 取字符串。 */
    @NonNull
    public String string(@NonNull String prop, @NonNull String fallback) {
        Object v = values.get(prop);
        if (v == null) return fallback;
        if (v instanceof String) return (String) v;
        return String.valueOf(v);
    }

    /** 取布尔。 */
    public boolean bool(@NonNull String prop, boolean fallback) {
        Object v = values.get(prop);
        if (v instanceof Boolean) return (Boolean) v;
        if (v instanceof String) return Boolean.parseBoolean((String) v);
        return fallback;
    }

    /** 属性是否存在。 */
    public boolean has(@NonNull String prop) {
        return values.containsKey(prop);
    }

    /** 只读快照，调试和组件自省用。 */
    @NonNull
    public Map<String, Object> snapshot() {
        return Collections.unmodifiableMap(values);
    }

    @Override
    public String toString() {
        return "ResolvedStyle{rev=" + revision + ", props=" + values.size() + '}';
    }
}
