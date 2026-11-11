package org.telegram.ox.memory;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.json.JSONArray;
import org.json.JSONObject;

import java.util.ArrayList;
import java.util.Collections;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

/**
 * P2-2：embedding 模型清单（{@code assets/embedding_models/embedding_models.json}）。
 *
 * <p>每个模型带：版本、维度、大小、SHA256、下载 URL、许可证、回退目标。
 *
 * <p><b>为什么清单要放 assets</b>：模型本身太大（45 MB）不能打进 APK，
 * 但清单只有几 KB，可以。清单里带 SHA256，下载后校验——防止下到半截
 * 或被篡改的文件。
 */
public final class OxModelManifest {

    private OxModelManifest() {}

    /** 清单在 assets 里的路径。 */
    public static final String ASSET_PATH = "embedding_models/embedding_models.json";

    /** 一个模型的元数据。 */
    public static final class ModelInfo {
        @NonNull public String id = "";
        @NonNull public String name = "";
        @NonNull public String display = "";
        public int dim;
        public long sizeBytes;
        /** 空串表示不校验（本地模型）。 */
        @NonNull public String sha256 = "";
        /** 空串表示不需要下载（本地模型）。 */
        @NonNull public String url = "";
        @NonNull public String license = "";
        @NonNull public String licenseUrl = "";
        /** 下载失败时回退到哪个模型；空串表示没有回退。 */
        @NonNull public String fallbackTo = "";
        @NonNull public String note = "";

        /** 需要下载吗。 */
        public boolean needsDownload() {
            return !url.isEmpty();
        }

        /** 有 SHA256 可校验吗。 */
        public boolean hasChecksum() {
            return !sha256.isEmpty();
        }

        /** 有回退目标吗。 */
        public boolean hasFallback() {
            return !fallbackTo.isEmpty();
        }

        @NonNull
        public JSONObject toJson() {
            JSONObject o = new JSONObject();
            try {
                o.put("id", id);
                o.put("name", name);
                o.put("display", display);
                o.put("dim", dim);
                o.put("size_bytes", sizeBytes);
                o.put("sha256", sha256);
                o.put("url", url);
                o.put("license", license);
                o.put("fallback_to", fallbackTo);
            } catch (Exception ignored) {
                // key 都是常量
            }
            return o;
        }
    }

    /** 运行时库信息。 */
    public static final class RuntimeInfo {
        @NonNull public String library = "";
        @NonNull public String version = "";
        public long aarSizeBytes;
        @NonNull public String license = "";
        @NonNull public String licenseUrl = "";
        @NonNull public String note = "";
    }

    /** 解析结果。 */
    public static final class Manifest {
        public int version;
        @NonNull public String defaultId = "";
        @NonNull public final Map<String, ModelInfo> models = new LinkedHashMap<>();
        @NonNull public final RuntimeInfo runtime = new RuntimeInfo();

        /** 默认模型。 */
        @Nullable
        public ModelInfo defaultModel() {
            return models.get(defaultId);
        }

        /** 按 id 取。 */
        @Nullable
        public ModelInfo get(@Nullable String id) {
            if (id == null) return null;
            return models.get(id);
        }

        /** 全部模型 id。 */
        @NonNull
        public List<String> ids() {
            return new ArrayList<>(models.keySet());
        }
    }

    /**
     * 解析清单 JSON。
     *
     * @return 解析结果；JSON 非法返回 null
     */
    @Nullable
    public static Manifest parse(@Nullable String json) {
        if (json == null || json.trim().isEmpty()) return null;
        try {
            JSONObject root = new JSONObject(json);
            Manifest m = new Manifest();
            m.version = root.optInt("version", 1);
            m.defaultId = root.optString("default", "");

            JSONArray arr = root.optJSONArray("models");
            if (arr != null) {
                for (int i = 0; i < arr.length(); i++) {
                    JSONObject o = arr.optJSONObject(i);
                    if (o == null) continue;
                    ModelInfo info = new ModelInfo();
                    info.id = o.optString("id", "");
                    if (info.id.isEmpty()) continue;
                    info.name = o.optString("name", info.id);
                    info.display = o.optString("display", info.name);
                    info.dim = o.optInt("dim", 0);
                    info.sizeBytes = o.optLong("sizeBytes", 0L);
                    info.sha256 = o.optString("sha256", "");
                    info.url = o.optString("url", "");
                    info.license = o.optString("license", "");
                    info.licenseUrl = o.optString("licenseUrl", "");
                    info.fallbackTo = o.optString("fallbackTo", "");
                    info.note = o.optString("note", "");
                    m.models.put(info.id, info);
                }
            }

            JSONObject rt = root.optJSONObject("runtime");
            if (rt != null) {
                m.runtime.library = rt.optString("library", "");
                m.runtime.version = rt.optString("version", "");
                m.runtime.aarSizeBytes = rt.optLong("aarSizeBytes", 0L);
                m.runtime.license = rt.optString("license", "");
                m.runtime.licenseUrl = rt.optString("licenseUrl", "");
                m.runtime.note = rt.optString("note", "");
            }

            return m;
        } catch (Throwable t) {
            return null;
        }
    }

    /**
     * 沿回退链找一个可用模型。
     *
     * <p>P2-2：下载失败回退到更小的模型。这条链最多走 5 步，防止配置成环。
     *
     * @param manifest 清单
     * @param startId  起始模型 id
     * @param usable   判断某个模型是否可用（已下载 / 本地）
     * @return 第一个可用的模型；都不可用返回 null
     */
    @Nullable
    public static ModelInfo resolveFallback(@Nullable Manifest manifest,
                                            @Nullable String startId,
                                            @NonNull Usable usable) {
        if (manifest == null || startId == null) return null;
        String id = startId;
        for (int step = 0; step < 5; step++) {
            ModelInfo info = manifest.get(id);
            if (info == null) return null;
            if (usable.isUsable(info)) return info;
            if (!info.hasFallback()) return null;
            id = info.fallbackTo;
        }
        return null;
    }

    /** 判断某个模型是否可用。 */
    public interface Usable {
        boolean isUsable(@NonNull ModelInfo info);
    }

    /** 空清单（解析失败时的兜底）。 */
    @NonNull
    public static Manifest empty() {
        return new Manifest();
    }

    /** 只读的模型列表（诊断用）。 */
    @NonNull
    public static List<ModelInfo> list(@Nullable Manifest m) {
        if (m == null) return Collections.emptyList();
        return new ArrayList<>(m.models.values());
    }
}
