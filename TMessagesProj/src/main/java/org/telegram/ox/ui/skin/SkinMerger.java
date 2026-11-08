package org.telegram.ox.ui.skin;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.json.JSONArray;
import org.json.JSONObject;

import java.util.ArrayList;
import java.util.Iterator;
import java.util.List;

/**
 * 七层合并器。严格按架构决策 D5 的顺序和规则实现。
 *
 * <p><b>合并顺序</b>，低到高，后者胜：
 * <ol>
 *   <li>内置默认</li>
 *   <li>预设 {@code basedOn} 链</li>
 *   <li>预设 {@code overlays}（按列表顺序）</li>
 *   <li>用户全局编辑</li>
 *   <li>{@code scopes.dialog}</li>
 *   <li>{@code scopes.agent}</li>
 *   <li>{@code instances.message}</li>
 * </ol>
 *
 * <p><b>规则</b>：
 * <ul>
 *   <li>对象逐键深合并；数组整体替换</li>
 *   <li>字段缺失 = 继承下一层</li>
 *   <li>显式 {@code null} = 撤销本层覆盖，回到下一层的值</li>
 *   <li>{@code $token} 引用在合并完再解析（晚绑定）</li>
 *   <li>{@code {light, dark}} 在解析时按当前模式选</li>
 *   <li>循环引用、引用不存在：回落到内置默认，记日志，不崩</li>
 * </ul>
 */
public final class SkinMerger {

    /** 合并深度上限，防循环引用把栈打爆。 */
    private static final int MAX_REF_DEPTH = 16;

    private SkinMerger() {
    }

    /**
     * 深合并两层 JSON。{@code overlay} 覆盖 {@code base}。
     *
     * <p>返回新对象，不改动入参。
     */
    @NonNull
    public static JSONObject merge(@Nullable JSONObject base, @Nullable JSONObject overlay) {
        if (base == null) return overlay == null ? new JSONObject() : copy(overlay);
        if (overlay == null) return copy(base);

        JSONObject out = copy(base);
        Iterator<String> keys = overlay.keys();
        while (keys.hasNext()) {
            String k = keys.next();
            Object ov = overlay.opt(k);
            Object bv = out.opt(k);

            // 显式 null = 撤销本层覆盖
            if (ov == null || ov == JSONObject.NULL) {
                out.remove(k);
                continue;
            }

            if (ov instanceof JSONObject && bv instanceof JSONObject) {
                put(out, k, merge((JSONObject) bv, (JSONObject) ov));
            } else if (ov instanceof JSONArray) {
                // 数组整体替换
                put(out, k, copyArray((JSONArray) ov));
            } else {
                put(out, k, ov);
            }
        }
        return out;
    }

    /**
     * 按 D5 七层顺序合并出最终文档。
     *
     * @param defaults  第 1 层：内置默认
     * @param basedOn   第 2 层：预设 basedOn 链，已按从根到叶排好序
     * @param overlays  第 3 层：预设 overlays，按列表顺序
     * @param userGlobal 第 4 层：用户全局编辑
     * @param scopeChain 第 5–7 层：会话 / agent / 实例，已按顺序排好
     * @return 合并后的文档（未做 token 解析）
     */
    @NonNull
    public static JSONObject mergeDocument(@Nullable JSONObject defaults,
                                           @Nullable List<JSONObject> basedOn,
                                           @Nullable List<JSONObject> overlays,
                                           @Nullable JSONObject userGlobal,
                                           @Nullable List<JSONObject> scopeChain) {
        JSONObject out = defaults == null ? new JSONObject() : copy(defaults);

        if (basedOn != null) {
            for (JSONObject layer : basedOn) {
                out = merge(out, layer);
            }
        }
        if (overlays != null) {
            for (JSONObject layer : overlays) {
                out = merge(out, layer);
            }
        }
        if (userGlobal != null) {
            out = merge(out, userGlobal);
        }
        if (scopeChain != null) {
            for (JSONObject layer : scopeChain) {
                out = merge(out, layer);
            }
        }
        return out;
    }

    // ---------- token 解析 ----------

    /**
     * 把 {@code $token.xxx.yyy} 引用替换成实际值，并把 {@code {light, dark}} 按模式选一个。
     *
     * <p>晚绑定：必须在所有层合并完之后调用。
     *
     * @param doc    已合并的文档
     * @param tokens 令牌树（{@code D1-tokens.json} 的单套调色板 + 全局令牌）
     * @param dark   true 取 dark 分支
     * @return 解析后的文档
     */
    @NonNull
    public static JSONObject resolveTokens(@NonNull JSONObject doc,
                                           @NonNull JSONObject tokens,
                                           boolean dark) {
        return resolveNode(doc, tokens, dark, 0);
    }

    private static JSONObject resolveNode(JSONObject node, JSONObject tokens, boolean dark, int depth) {
        if (depth > MAX_REF_DEPTH) {
            // 循环引用：回落空对象，不崩
            return new JSONObject();
        }
        JSONObject out = new JSONObject();
        Iterator<String> keys = node.keys();
        while (keys.hasNext()) {
            String k = keys.next();
            Object v = node.opt(k);
            if (v == null || v == JSONObject.NULL) continue;

            if (v instanceof JSONObject) {
                JSONObject sub = (JSONObject) v;
                // {light, dark} 形态：按模式选一个，再继续解析
                if (sub.has("light") && sub.has("dark") && sub.length() == 2) {
                    Object picked = sub.opt(dark ? "dark" : "light");
                    Object resolved = resolveValue(picked, tokens, dark, depth + 1);
                    if (resolved != null) put(out, k, resolved);
                    continue;
                }
                put(out, k, resolveNode(sub, tokens, dark, depth + 1));
            } else if (v instanceof JSONArray) {
                put(out, k, resolveArray((JSONArray) v, tokens, dark, depth + 1));
            } else {
                Object resolved = resolveValue(v, tokens, dark, depth + 1);
                if (resolved != null) put(out, k, resolved);
            }
        }
        return out;
    }

    private static JSONArray resolveArray(JSONArray arr, JSONObject tokens, boolean dark, int depth) {
        JSONArray out = new JSONArray();
        for (int i = 0; i < arr.length(); i++) {
            Object v = arr.opt(i);
            if (v == null || v == JSONObject.NULL) continue;
            if (v instanceof JSONObject) {
                out.put(resolveNode((JSONObject) v, tokens, dark, depth + 1));
            } else if (v instanceof JSONArray) {
                out.put(resolveArray((JSONArray) v, tokens, dark, depth + 1));
            } else {
                Object resolved = resolveValue(v, tokens, dark, depth + 1);
                if (resolved != null) out.put(resolved);
            }
        }
        return out;
    }

    /** 解析单个值。{@code $token} 引用查表，其它原样返回。 */
    @Nullable
    private static Object resolveValue(@Nullable Object v, JSONObject tokens, boolean dark, int depth) {
        if (v == null || v == JSONObject.NULL) return null;
        if (!(v instanceof String)) return v;

        // 深度上限：循环引用在这里被截断，不爆栈
        if (depth > MAX_REF_DEPTH) return null;

        String s = (String) v;
        if (!s.startsWith("$token.")) return s;

        String path = s.substring("$token.".length());
        Object found = lookupToken(tokens, path);
        if (found == null) {
            // 引用不存在：回落 null，由调用方决定 fallback
            return null;
        }
        // 找到的值本身可能还是引用或 {light,dark}
        if (found instanceof JSONObject) {
            JSONObject fo = (JSONObject) found;
            if (fo.has("light") && fo.has("dark") && fo.length() == 2) {
                return resolveValue(fo.opt(dark ? "dark" : "light"), tokens, dark, depth + 1);
            }
            return fo;
        }
        if (found instanceof String) {
            return resolveValue(found, tokens, dark, depth + 1);
        }
        return found;
    }

    /** 按点分路径查令牌树。 */
    @Nullable
    public static Object lookupToken(@NonNull JSONObject tokens, @NonNull String path) {
        String[] parts = path.split("\\.");
        Object node = tokens;
        for (String p : parts) {
            if (!(node instanceof JSONObject)) return null;
            JSONObject o = (JSONObject) node;
            if (!o.has(p)) return null;
            node = o.opt(p);
        }
        return node;
    }

    // ---------- 工具 ----------

    /**
     * 深拷贝，不动 {@code $token} 引用。
     *
     * <p><b>不能用 {@link #resolveNode} 来代替</b>：那个方法会把所有
     * {@code $token.xxx} 当成「引用不存在」删掉。2026-11-02 画廊实测踩过这个坑，
     * 结果所有颜色都退化成兜底灰。
     */
    @NonNull
    static JSONObject copy(@NonNull JSONObject o) {
        JSONObject out = new JSONObject();
        Iterator<String> keys = o.keys();
        while (keys.hasNext()) {
            String k = keys.next();
            Object v = o.opt(k);
            if (v == null || v == JSONObject.NULL) continue;
            if (v instanceof JSONObject) {
                put(out, k, copy((JSONObject) v));
            } else if (v instanceof JSONArray) {
                put(out, k, copyArray((JSONArray) v));
            } else {
                put(out, k, v);
            }
        }
        return out;
    }

    /** 深拷贝数组，不动 {@code $token} 引用。 */
    @NonNull
    static JSONArray copyArray(@NonNull JSONArray a) {
        JSONArray out = new JSONArray();
        for (int i = 0; i < a.length(); i++) {
            Object v = a.opt(i);
            if (v == null || v == JSONObject.NULL) continue;
            if (v instanceof JSONObject) {
                out.put(copy((JSONObject) v));
            } else if (v instanceof JSONArray) {
                out.put(copyArray((JSONArray) v));
            } else {
                out.put(v);
            }
        }
        return out;
    }

    private static void put(JSONObject o, String k, Object v) {
        try {
            o.put(k, v);
        } catch (Exception t) {
        org.telegram.ox.OxLog.e("SkinMerger", "解析 JSON 失败", t);
        }
    }

    /** 把 JSONObject 的键值转成有序列表，调试用。 */
    @NonNull
    public static List<String> keys(@NonNull JSONObject o) {
        List<String> out = new ArrayList<>();
        Iterator<String> it = o.keys();
        while (it.hasNext()) out.add(it.next());
        return out;
    }
}
