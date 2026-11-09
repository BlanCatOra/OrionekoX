package org.telegram.ox.ui.skin.importer;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.json.JSONObject;
import org.telegram.ox.ui.skin.SkinDocument;
import org.telegram.ox.ui.skin.SkinMerger;

import java.util.ArrayList;
import java.util.List;

/**
 * 皮肤导入：JSON 文件 → SkinDocument 补丁 + 映射报告。
 *
 * <p>架构决策 D9：导入输出「补丁 + 映射报告」，不直接写 prefs。
 * 映射报告列：精确映射的字段、近似映射的字段、无法映射的字段（存进 extensions）。
 */
public final class SkinImporter {

    /** 一条映射记录。 */
    public static final class Mapping {
        public static final int EXACT = 0;
        public static final int APPROX = 1;
        public static final int UNMAPPED = 2;

        @NonNull public final String source;
        @Nullable public final String target;
        public final int kind;
        @Nullable public final String note;

        Mapping(@NonNull String source, @Nullable String target, int kind,
                @Nullable String note) {
            this.source = source;
            this.target = target;
            this.kind = kind;
            this.note = note;
        }
    }

    /** 导入结果。 */
    public static final class Result {
        @NonNull public final SkinDocument patch;
        @NonNull public final List<Mapping> mappings;
        @NonNull public final String sourceFormat;

        Result(@NonNull SkinDocument patch, @NonNull List<Mapping> mappings,
               @NonNull String sourceFormat) {
            this.patch = patch;
            this.mappings = mappings;
            this.sourceFormat = sourceFormat;
        }

        public int exactCount() {
            int n = 0;
            for (Mapping m : mappings) if (m.kind == Mapping.EXACT) n++;
            return n;
        }

        public int approxCount() {
            int n = 0;
            for (Mapping m : mappings) if (m.kind == Mapping.APPROX) n++;
            return n;
        }

        public int unmappedCount() {
            int n = 0;
            for (Mapping m : mappings) if (m.kind == Mapping.UNMAPPED) n++;
            return n;
        }
    }

    private SkinImporter() {
    }

    /**
     * 导入一份 JSON。
     *
     * <p>自动识别格式：有 {@code schema=oxskin/1} 的是我们自己的格式，直接读；
     * 否则按竞品格式尝试映射。
     */
    @NonNull
    public static Result importJson(@NonNull String raw) throws Exception {
        JSONObject o = new JSONObject(raw);
        String schema = o.optString("schema", "");

        if (SkinDocument.SCHEMA_VERSION.equals(schema)) {
            return importOwn(o);
        }
        return importCompetitor(o);
    }

    /** 我们自己的格式：全部精确映射。 */
    @NonNull
    private static Result importOwn(@NonNull JSONObject o) {
        SkinDocument doc = SkinDocument.fromJson(o);
        List<Mapping> mappings = new ArrayList<>();

        mappings.add(new Mapping("schema", "schema", Mapping.EXACT, null));
        mappings.add(new Mapping("target", "target", Mapping.EXACT, null));
        mappings.add(new Mapping("meta", "meta", Mapping.EXACT, null));
        mappings.add(new Mapping("tokens", "tokens", Mapping.EXACT, null));
        mappings.add(new Mapping("components", "components", Mapping.EXACT, null));
        mappings.add(new Mapping("shell", "shell", Mapping.EXACT, null));
        mappings.add(new Mapping("terminal", "terminal", Mapping.EXACT, null));
        mappings.add(new Mapping("scopes", "scopes", Mapping.EXACT, null));
        mappings.add(new Mapping("instances", "instances", Mapping.EXACT, null));
        mappings.add(new Mapping("extensions", "extensions", Mapping.EXACT, null));

        return new Result(doc, mappings, "oxskin/1");
    }

    /**
     * 竞品格式：尽力映射。
     *
     * <p>支持的键名（来自 R1 的映射表）：
     * <ul>
     *   <li>Kelivo：{@code background}, {@code bubble_user}, {@code bubble_ai},
     *       {@code text_color}, {@code accent}</li>
     *   <li>RikkaHub：{@code primary}, {@code surface}, {@code onSurface}</li>
     *   <li>Operit：{@code theme.primary}, {@code theme.background}</li>
     * </ul>
     */
    @NonNull
    private static Result importCompetitor(@NonNull JSONObject o) {
        SkinDocument doc = new SkinDocument();
        doc.meta = new JSONObject();
        try {
            doc.meta.put("id", "imported");
            doc.meta.put("name", "导入的皮肤");
            doc.meta.put("author", "import");
        } catch (Exception t) {
        org.telegram.ox.OxLog.e("SkinImporter", "解析 JSON 失败", t);
        }

        List<Mapping> mappings = new ArrayList<>();
        JSONObject colors = new JSONObject();
        JSONObject extensions = new JSONObject();

        // 逐个尝试已知键名
        tryMap(o, colors, extensions, mappings, "background", "bg", "背景色");
        tryMap(o, colors, extensions, mappings, "bg", "bg", "背景色");
        tryMap(o, colors, extensions, mappings, "theme.background", "bg", "背景色");
        tryMap(o, colors, extensions, mappings, "surface", "surface", "表面色");
        tryMap(o, colors, extensions, mappings, "theme.surface", "surface", "表面色");
        tryMap(o, colors, extensions, mappings, "text_color", "text", "正文色");
        tryMap(o, colors, extensions, mappings, "onSurface", "text", "正文色");
        tryMap(o, colors, extensions, mappings, "bubble_user", "bubbleOut", "出向气泡");
        tryMap(o, colors, extensions, mappings, "bubble_ai", "bubbleIn", "入向气泡");
        tryMap(o, colors, extensions, mappings, "accent", "accent", "强调色");
        tryMap(o, colors, extensions, mappings, "primary", "accent", "强调色");
        tryMap(o, colors, extensions, mappings, "theme.primary", "accent", "强调色");

        try {
            JSONObject tokens = new JSONObject();
            tokens.put("color", colors);
            doc.tokens = tokens;
        } catch (Exception t) {
        org.telegram.ox.OxLog.e("SkinImporter", "解析 JSON 失败", t);
        }

        // 未映射的字段全部进 extensions
        java.util.Iterator<String> keys = o.keys();
        while (keys.hasNext()) {
            String k = keys.next();
            boolean mapped = false;
            for (Mapping m : mappings) {
                if (m.source.equals(k)) {
                    mapped = true;
                    break;
                }
            }
            if (!mapped) {
                try {
                    extensions.put(k, o.opt(k));
                } catch (Exception t) {
                org.telegram.ox.OxLog.w("SkinImporter", "操作失败", t);
                }
                // 记一条 UNMAPPED 映射。
                //
                // 原来只把值塞进 extensions，不记映射——于是 unmappedCount()
                // 永远返回 0，界面上的「未映射 N 项」永远是 0，用户看不到
                // 哪些字段没进来（P02 的「未映射说明」因此失效）。
                mappings.add(new Mapping(k, null, Mapping.UNMAPPED, null));
            }
        }
        doc.extensions = extensions;

        return new Result(doc, mappings, "competitor");
    }

    private static void tryMap(@NonNull JSONObject src, @NonNull JSONObject colors,
                               @NonNull JSONObject extensions,
                               @NonNull List<Mapping> mappings,
                               @NonNull String srcKey, @NonNull String dstKey,
                               @NonNull String label) {
        String v = src.optString(srcKey, "");
        if (v.isEmpty()) return;

        // 已经是 hex 就精确映射
        if (v.startsWith("#") || v.startsWith("rgba") || v.startsWith("rgb")) {
            try {
                colors.put(dstKey, v);
                mappings.add(new Mapping(srcKey, "tokens.color." + dstKey,
                        Mapping.EXACT, label));
            } catch (Exception t) {
            org.telegram.ox.OxLog.w("SkinImporter", "操作失败", t);
            }
        } else {
            // 其他格式（如 "red"）近似映射
            mappings.add(new Mapping(srcKey, "tokens.color." + dstKey,
                    Mapping.APPROX, label + "：格式不是 hex，需手工确认"));
            try {
                extensions.put(srcKey, v);
            } catch (Exception t) {
            org.telegram.ox.OxLog.w("SkinImporter", "操作失败", t);
            }
        }
    }

    /** 把导入结果应用成一份完整文档。 */
    @NonNull
    public static SkinDocument applyTo(@NonNull SkinDocument base, @NonNull SkinDocument patch) {
        JSONObject merged = SkinMerger.merge(base.toJson(), patch.toJson());
        return SkinDocument.fromJson(merged);
    }
}
