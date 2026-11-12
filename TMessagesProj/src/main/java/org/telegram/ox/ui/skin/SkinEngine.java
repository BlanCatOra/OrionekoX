package org.telegram.ox.ui.skin;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.json.JSONObject;

import java.util.ArrayList;
import java.util.HashMap;
import java.util.Iterator;
import java.util.List;
import java.util.Map;
import java.util.concurrent.CopyOnWriteArrayList;

/**
 * 皮肤引擎：解析入口、样式缓存、变更通知。
 *
 * <p>B2 和所有 C 简报都通过这里拿样式：
 * <pre>
 * ResolvedStyle s = SkinEngine.resolve("button.primary", null, STATE_DEFAULT, scope);
 * int bg = s.color("background", 0xFF000000);
 * </pre>
 *
 * <p><b>缓存键</b>：{@code (componentId, variant, stateFlags, scope, revision)}。
 * 皮肤一变 {@link #revision()} 自增，整个缓存作废。
 *
 * <p><b>线程</b>：读操作可在任意线程；{@link #setDocument} 和监听器回调在主线程。
 * 缓存用 {@code synchronized} 保护，粒度是整张表，因为读多写少且表很小。
 */
public final class SkinEngine {

    // ---------- 状态位 ----------

    public static final int STATE_DEFAULT = 0;
    public static final int STATE_PRESSED = 1;
    public static final int STATE_DISABLED = 1 << 1;
    public static final int STATE_FOCUSED = 1 << 2;
    public static final int STATE_SELECTED = 1 << 3;

    /** 状态位 → 状态名，用于查 {@code states} 覆盖。 */
    private static final String[] STATE_NAMES = {"default", "pressed", "disabled", "focused", "selected"};

    // ---------- 单例状态 ----------

    private static final Object LOCK = new Object();

    /** 当前生效的文档（已合并第 1–4 层，未解析 token）。 */
    @Nullable private static SkinDocument sDocument;

    /** 当前令牌树（单套调色板 + 全局令牌，已拍平）。 */
    @NonNull private static JSONObject sTokens = new JSONObject();

    /** 当前是否深色。 */
    private static boolean sDark;

    /** 皮肤版本号，每次 setDocument 自增。 */
    private static int sRevision;

    /**
     * 样式缓存上限。
     *
     * <p>组件约 30 个 × 4 个状态 = 120 种组合，128 条足够覆盖，
     * 又不会因为长期运行无限增长。
     */
    private static final int CACHE_MAX = 128;

    /**
     * 样式缓存，LRU。
     *
     * <p>原来是 HashMap 无上限。每次 resolve 不同的 componentId + state
     * 组合都往里塞，长期运行会一直涨。
     *
     * <p>accessOrder=true 让 get 也更新顺序，
     * removeEldestEntry 在超限时淘汰最久未用的。
     */
    private static final Map<String, ResolvedStyle> sCache =
            new java.util.LinkedHashMap<String, ResolvedStyle>(64, 0.75f, true) {
                @Override
                protected boolean removeEldestEntry(Map.Entry<String, ResolvedStyle> eldest) {
                    return size() > CACHE_MAX;
                }
            };

    /** 监听器。 */
    private static final CopyOnWriteArrayList<SkinListener> sListeners = new CopyOnWriteArrayList<>();

    private SkinEngine() {
    }

    // ---------- 文档 ----------

    /** 设置当前文档，作废缓存并通知所有监听器。 */
    public static void setDocument(@NonNull SkinDocument doc, @NonNull JSONObject tokens, boolean dark) {
        synchronized (LOCK) {
            sDocument = doc;
            sTokens = tokens == null ? new JSONObject() : tokens;
            sDark = dark;
            sRevision++;
            sCache.clear();
        }
        notifyChanged();
    }

    /** 只切深浅，不换文档。 */
    public static void setDark(boolean dark) {
        synchronized (LOCK) {
            if (sDark == dark) return;
            sDark = dark;
            sRevision++;
            sCache.clear();
        }
        notifyChanged();
    }

    @Nullable
    public static SkinDocument document() {
        synchronized (LOCK) {
            return sDocument;
        }
    }

    public static boolean isDark() {
        synchronized (LOCK) {
            return sDark;
        }
    }

    /** 当前皮肤版本号。 */
    public static int revision() {
        synchronized (LOCK) {
            return sRevision;
        }
    }

    // ---------- 解析 ----------

    /**
     * 解析一个组件的样式。
     *
     * @param componentId 组件 id，如 {@code button.primary}、{@code bubble.in}
     * @param variant     变体名，可空
     * @param stateFlags  状态位组合，如 {@code STATE_PRESSED}
     * @param scope       作用域，可空（等同 {@link ScopeKey#GLOBAL}）
     * @return 解析结果，永不为 null
     */
    @NonNull
    public static ResolvedStyle resolve(@NonNull String componentId,
                                        @Nullable String variant,
                                        int stateFlags,
                                        @Nullable ScopeKey scope) {
        ScopeKey sk = scope == null ? ScopeKey.GLOBAL : scope;
        String key = cacheKey(componentId, variant, stateFlags, sk);

        synchronized (LOCK) {
            ResolvedStyle cached = sCache.get(key);
            if (cached != null && cached.revision == sRevision) {
                return cached;
            }
        }

        ResolvedStyle computed = compute(componentId, variant, stateFlags, sk);

        synchronized (LOCK) {
            sCache.put(key, computed);
        }
        return computed;
    }

    /** 清空缓存，强制下次重算。调试用。 */
    public static void invalidateCache() {
        synchronized (LOCK) {
            sCache.clear();
        }
    }

    private static String cacheKey(String componentId, @Nullable String variant,
                                   int stateFlags, ScopeKey scope) {
        return componentId + '\u0002'
                + (variant == null ? "-" : variant) + '\u0002'
                + stateFlags + '\u0002'
                + scope.cacheKey();
    }

    @NonNull
    private static ResolvedStyle compute(String componentId, @Nullable String variant,
                                         int stateFlags, ScopeKey scope) {
        SkinDocument doc;
        JSONObject tokens;
        boolean dark;
        int rev;
        synchronized (LOCK) {
            doc = sDocument;
            tokens = sTokens;
            dark = sDark;
            rev = sRevision;
        }
        if (doc == null) return ResolvedStyle.empty(rev);

        // 第 5–7 层：作用域链
        List<JSONObject> scopeChain = doc.scopeChain(scope);

        // 第 1–4 层已经在 setDocument 时合并好，这里把作用域链叠上去
        JSONObject merged = SkinMerger.mergeDocument(
                doc.toJson(), null, null, null, scopeChain);

        // 取这个组件的属性表
        //
        // 组件不存在时不能直接返回空样式 —— 那样任何未定义的组件
        // 都拿不到全局令牌，所有颜色退兜底。正确做法是继续往下走，
        // 只叠全局 tokens.color，组件覆盖为空。
        JSONObject comps = merged.optJSONObject("components");
        JSONObject props = comps == null ? null : comps.optJSONObject(componentId);
        if (props == null) props = new JSONObject();

        // 基础层：tokens.color 里的颜色。
        // 皮肤的结构是 tokens.color.bg / surface / text …，
        // 组件只写自己覆盖的那几项。不叠这一层的话，
        // 页面取 page.color("background") 永远拿不到值，全退兜底色。
        JSONObject effective = new JSONObject();
        JSONObject allTokens = merged.optJSONObject("tokens");
        JSONObject colorTokens = allTokens == null ? null : allTokens.optJSONObject("color");
        if (colorTokens != null) {
            copyInto(effective, colorTokens);
            // 别名：皮肤里写的是 bg / text / onAccent / border，
            // 代码里取的是 background / foreground / accentOn / borderColor。
            // 不补别名的话这些全退兜底色，深色模式看起来一片黑。
            alias(effective, colorTokens, "background", "bg");
            alias(effective, colorTokens, "foreground", "text");
            alias(effective, colorTokens, "muted", "textTertiary");
            alias(effective, colorTokens, "secondary", "textSecondary");
            alias(effective, colorTokens, "accentOn", "onAccent");
            alias(effective, colorTokens, "accentInk", "text");
            alias(effective, colorTokens, "borderColor", "border");
            alias(effective, colorTokens, "raised", "surfaceRaised");
            alias(effective, colorTokens, "fieldBackground", "surfaceRaised");
            // 状态色的前景色：皮肤里叫 onError / onSuccess / onWarning，
            // 代码里取 onError 等，名字一致但可能缺失，补一层兜底
            alias(effective, colorTokens, "onError", "text");
            alias(effective, colorTokens, "onSuccess", "text");
            alias(effective, colorTokens, "onWarning", "text");
        }

        // 组件自己的属性覆盖上去
        copyInto(effective, props);

        if (variant != null) {
            JSONObject variants = props.optJSONObject("variants");
            JSONObject v = variants == null ? null : variants.optJSONObject(variant);
            if (v != null) copyInto(effective, v);
        }

        // 状态覆盖，按状态位从低到高叠
        JSONObject states = props.optJSONObject("states");
        if (states != null) {
            for (int i = 0; i < STATE_NAMES.length; i++) {
                int bit = (i == 0) ? 0 : (1 << (i - 1));
                boolean active = (i == 0) ? (stateFlags == 0) : ((stateFlags & bit) != 0);
                if (!active) continue;
                JSONObject st = states.optJSONObject(STATE_NAMES[i]);
                if (st != null) copyInto(effective, st);
            }
        }

        // 晚绑定：token 解析
        JSONObject resolved = SkinMerger.resolveTokens(effective, tokens, dark);
        return ResolvedStyle.fromJson(resolved, rev);
    }

    /**
     * 补一个别名。
     *
     * <p>皮肤里叫 {@code from}，代码里取 {@code to}。
     * 只在目标键不存在时补，不覆盖组件自己写的值。
     */
    private static void alias(@NonNull JSONObject target, @NonNull JSONObject src,
                              @NonNull String to, @NonNull String from) {
        if (target.has(to)) return;
        Object v = src.opt(from);
        if (v == null) return;
        try {
            target.put(to, v);
        } catch (Exception t) {
        org.telegram.ox.OxLog.w("SkinEngine", "操作失败", t);
        }
    }

    private static void copyInto(JSONObject target, JSONObject src) {
        Iterator<String> it = src.keys();
        while (it.hasNext()) {
            String k = it.next();
            if ("states".equals(k) || "variants".equals(k)) continue;
            try {
                target.put(k, src.opt(k));
            } catch (Exception t) {
            org.telegram.ox.OxLog.w("SkinEngine", "操作失败", t);
            }
        }
    }

    // ---------- 监听 ----------

    public interface SkinListener {
        /** 皮肤变了，界面应重绘（不是重建）。 */
        void onSkinChanged(int newRevision);
    }

    public static void addListener(@NonNull SkinListener l) {
        if (!sListeners.contains(l)) sListeners.add(l);
    }

    public static void removeListener(@NonNull SkinListener l) {
        sListeners.remove(l);
    }

    private static void notifyChanged() {
        int rev = revision();
        for (SkinListener l : sListeners) {
            try {
                l.onSkinChanged(rev);
            } catch (Throwable t) {
                org.telegram.ox.OxLog.w("SkinEngine", "操作失败", t);
                // 一个监听器抛异常不影响其它监听器
            }
        }
    }

    // ---------- 调试 ----------

    /** 当前缓存条目数。 */
    public static int cacheSize() {
        synchronized (LOCK) {
            return sCache.size();
        }
    }

    /** 已注册的监听器数量。 */
    public static int listenerCount() {
        return sListeners.size();
    }
}
