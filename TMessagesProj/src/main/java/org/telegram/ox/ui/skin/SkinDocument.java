package org.telegram.ox.ui.skin;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.json.JSONArray;
import org.json.JSONObject;

import java.util.ArrayList;
import java.util.List;

/**
 * 一份皮肤文档。对应 {@code D1-skin.schema.json} 的十个顶层字段。
 *
 * <p>这是唯一皮肤数据模型（架构决策 D1）。旧的 {@code OxUiSkin}、{@code OxChatTheme}、
 * {@code OxTheme} 三处数据都迁移到这里，旧类降为只读兼容层，G5 删。
 *
 * <p>本类只做数据承载和序列化，不做合并、不做解析。合并看 {@link SkinMerger}，
 * 解析入口看 {@link SkinEngine}。
 */
public final class SkinDocument {

    /** 当前支持的 schema 版本。 */
    public static final String SCHEMA_VERSION = "oxskin/1";

    /** 渲染目标：OxUI 界面。 */
    public static final String TARGET_OXUI = "oxui";
    /** 渲染目标：Telegram 原生界面。 */
    public static final String TARGET_TELEGRAM = "telegram";

    // ---------- 十个顶层字段 ----------

    /** 文档格式版本，固定 {@code oxskin/1}。 */
    @NonNull public String schema = SCHEMA_VERSION;

    /** {@link #TARGET_OXUI} 或 {@link #TARGET_TELEGRAM}。 */
    @NonNull public String target = TARGET_OXUI;

    /** 元信息：id、name、author、basedOn、overlays、createdAt。 */
    @NonNull public JSONObject meta = new JSONObject();

    /** 令牌：color / type / space / radius / elevation / motion / material。 */
    @NonNull public JSONObject tokens = new JSONObject();

    /** 组件覆盖：组件 id → 属性 → 值。 */
    @NonNull public JSONObject components = new JSONObject();

    /** 外壳：导航形态、位置、材质、密度。 */
    @NonNull public JSONObject shell = new JSONObject();

    /** 终端：配色预设、字体、字号、快捷键、标签栏。 */
    @NonNull public JSONObject terminal = new JSONObject();

    /** 作用域覆盖：{@code dialog} / {@code agent}。 */
    @NonNull public JSONObject scopes = new JSONObject();

    /** 实例覆盖：{@code message.<id>}。 */
    @NonNull public JSONObject instances = new JSONObject();

    /** 竞品未映射字段，导出时原样带回。 */
    @NonNull public JSONObject extensions = new JSONObject();

    public SkinDocument() {
    }

    // ---------- 便捷访问 ----------

    @NonNull
    public String id() {
        return meta.optString("id", "");
    }

    @NonNull
    public String name() {
        return meta.optString("name", "");
    }

    /** {@code basedOn} 链，从根到叶。 */
    @NonNull
    public List<String> basedOn() {
        return stringList(meta.optJSONArray("basedOn"));
    }

    /** {@code overlays} 列表，按应用顺序。 */
    @NonNull
    public List<String> overlays() {
        return stringList(meta.optJSONArray("overlays"));
    }

    public boolean isDark() {
        return "dark".equals(meta.optString("mode", "light"));
    }

    private static List<String> stringList(@Nullable JSONArray arr) {
        List<String> out = new ArrayList<>();
        if (arr == null) return out;
        for (int i = 0; i < arr.length(); i++) {
            String s = arr.optString(i, null);
            if (s != null && !s.isEmpty()) out.add(s);
        }
        return out;
    }

    // ---------- 序列化 ----------

    @NonNull
    public JSONObject toJson() {
        JSONObject o = new JSONObject();
        try {
            o.put("schema", schema);
            o.put("target", target);
            o.put("meta", meta);
            o.put("tokens", tokens);
            o.put("components", components);
            o.put("shell", shell);
            o.put("terminal", terminal);
            o.put("scopes", scopes);
            o.put("instances", instances);
            o.put("extensions", extensions);
        } catch (Exception t) {
        org.telegram.ox.OxLog.w("SkinDocument", "操作失败", t);
        }
        return o;
    }

    /**
     * 从 JSON 构造。缺字段用空对象补，不抛异常。
     *
     * <p>schema 版本不认识时仍然解析，但在 {@link #schema} 里保留原值，
     * 由调用方决定是否拒绝加载。
     */
    @NonNull
    public static SkinDocument fromJson(@Nullable JSONObject o) {
        SkinDocument d = new SkinDocument();
        if (o == null) return d;
        d.schema = o.optString("schema", SCHEMA_VERSION);
        d.target = TARGET_TELEGRAM.equals(o.optString("target")) ? TARGET_TELEGRAM : TARGET_OXUI;
        d.meta = o.optJSONObject("meta") != null ? o.optJSONObject("meta") : new JSONObject();
        d.tokens = o.optJSONObject("tokens") != null ? o.optJSONObject("tokens") : new JSONObject();
        d.components = o.optJSONObject("components") != null ? o.optJSONObject("components") : new JSONObject();
        d.shell = o.optJSONObject("shell") != null ? o.optJSONObject("shell") : new JSONObject();
        d.terminal = o.optJSONObject("terminal") != null ? o.optJSONObject("terminal") : new JSONObject();
        d.scopes = o.optJSONObject("scopes") != null ? o.optJSONObject("scopes") : new JSONObject();
        d.instances = o.optJSONObject("instances") != null ? o.optJSONObject("instances") : new JSONObject();
        d.extensions = o.optJSONObject("extensions") != null ? o.optJSONObject("extensions") : new JSONObject();
        return d;
    }

    /** 深拷贝。 */
    @NonNull
    public SkinDocument copy() {
        return fromJson(SkinMerger.copy(toJson()));
    }

    // ---------- 作用域取值 ----------

    /** 取会话作用域覆盖，没有返回 null。 */
    @Nullable
    public JSONObject dialogScope(@Nullable String dialogId) {
        if (dialogId == null) return null;
        JSONObject dialogs = scopes.optJSONObject("dialog");
        return dialogs == null ? null : dialogs.optJSONObject(dialogId);
    }

    /** 取 agent 作用域覆盖，没有返回 null。 */
    @Nullable
    public JSONObject agentScope(@Nullable String agentId) {
        if (agentId == null) return null;
        JSONObject agents = scopes.optJSONObject("agent");
        return agents == null ? null : agents.optJSONObject(agentId);
    }

    /** 取实例覆盖，没有返回 null。 */
    @Nullable
    public JSONObject instanceScope(@Nullable String messageId) {
        if (messageId == null) return null;
        JSONObject msgs = instances.optJSONObject("message");
        if (msgs == null) return null;
        JSONObject entry = msgs.optJSONObject(messageId);
        return entry == null ? null : entry.optJSONObject("components");
    }

    /**
     * 按作用域链取出第 5–7 层，顺序：dialog → agent → instance。
     * 每层包装成 {@code {components: ...}} 形态，和文档结构一致。
     */
    @NonNull
    public List<JSONObject> scopeChain(@Nullable ScopeKey scope) {
        List<JSONObject> chain = new ArrayList<>();
        if (scope == null) return chain;

        JSONObject dialog = dialogScope(scope.dialogId);
        if (dialog != null) chain.add(wrapComponents(dialog));

        JSONObject agent = agentScope(scope.agentId);
        if (agent != null) chain.add(wrapComponents(agent));

        JSONObject instance = instanceScope(scope.messageId);
        if (instance != null) chain.add(wrapComponents(instance));

        return chain;
    }

    private static JSONObject wrapComponents(JSONObject comps) {
        JSONObject o = new JSONObject();
        try {
            o.put("components", comps);
        } catch (Exception t) {
        org.telegram.ox.OxLog.e("SkinDocument", "解析 JSON 失败", t);
        }
        return o;
    }

    @Override
    public String toString() {
        return "SkinDocument{" + id() + " (" + name() + "), target=" + target
                + ", schema=" + schema + '}';
    }
}
