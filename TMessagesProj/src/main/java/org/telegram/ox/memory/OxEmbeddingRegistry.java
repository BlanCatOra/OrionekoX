package org.telegram.ox.memory;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import java.util.ArrayList;
import java.util.Collections;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

/**
 * P2-1：embedding 引擎注册表——统一入口 + 禁止混存校验。
 *
 * <p><b>禁止混存</b>（P2-1 明确）：不同模型的向量空间不可比，
 * 混在一个索引里检索结果就是垃圾。这个类负责：
 * <ul>
 *   <li>按 modelId 分区</li>
 *   <li>写入前校验 modelId 与索引一致</li>
 *   <li>换模型时要求全量重算（P2-4）</li>
 * </ul>
 */
public final class OxEmbeddingRegistry {

    private OxEmbeddingRegistry() {}

    /** 已注册的引擎，按 modelId 索引。 */
    private static final Map<String, OxEmbeddingEngineApi> ENGINES = new LinkedHashMap<>();

    /** 每个 agent 当前选中的 modelId。 */
    private static final Map<String, String> ACTIVE = new LinkedHashMap<>();

    /** 注册一个引擎。 */
    public static synchronized void register(@NonNull OxEmbeddingEngineApi engine) {
        ENGINES.put(engine.modelId(), engine);
    }

    /** 注销一个引擎。 */
    public static synchronized void unregister(@NonNull String modelId) {
        ENGINES.remove(modelId);
        ACTIVE.values().removeIf(modelId::equals);
    }

    /** 清空全部（测试用）。 */
    public static synchronized void clear() {
        ENGINES.clear();
        ACTIVE.clear();
    }

    /** 已注册的 modelId 列表。 */
    @NonNull
    public static synchronized List<String> modelIds() {
        return new ArrayList<>(ENGINES.keySet());
    }

    /** 按 modelId 取引擎。 */
    @Nullable
    public static synchronized OxEmbeddingEngineApi get(@Nullable String modelId) {
        if (modelId == null) return null;
        return ENGINES.get(modelId);
    }

    /**
     * 给某个 agent 选一个引擎。
     *
     * <p>优先用指定的 modelId；不可用就回退到 LSA。
     */
    @Nullable
    public static synchronized OxEmbeddingEngineApi pick(@NonNull String agentId,
                                                         @Nullable String preferredModelId) {
        OxEmbeddingEngineApi preferred = get(preferredModelId);
        if (preferred != null && preferred.available()) {
            ACTIVE.put(agentId, preferred.modelId());
            return preferred;
        }
        // 回退：找第一个可用的
        for (OxEmbeddingEngineApi e : ENGINES.values()) {
            if (e.available()) {
                ACTIVE.put(agentId, e.modelId());
                return e;
            }
        }
        return null;
    }

    /** 某个 agent 当前用的 modelId。 */
    @Nullable
    public static synchronized String activeModelId(@NonNull String agentId) {
        return ACTIVE.get(agentId);
    }

    /** 手动设某个 agent 的 modelId（用户覆盖）。 */
    public static synchronized void setActive(@NonNull String agentId, @NonNull String modelId) {
        ACTIVE.put(agentId, modelId);
    }

    // ---------- 禁止混存校验 ----------

    /**
     * 写入前校验：这条向量的 modelId 与索引的 modelId 一致吗。
     *
     * @param indexModelId  索引当前的 modelId
     * @param vectorModelId 要写入的向量的 modelId
     * @return 错误信息；null 表示可以写
     */
    @Nullable
    public static String checkModelMatch(@Nullable String indexModelId,
                                         @Nullable String vectorModelId) {
        if (vectorModelId == null || vectorModelId.isEmpty()) {
            return "向量的 modelId 不能为空";
        }
        if (indexModelId == null || indexModelId.isEmpty()) {
            // 空索引，任何模型都能写（第一次写入确定索引的模型）
            return null;
        }
        if (!indexModelId.equals(vectorModelId)) {
            return "禁止混存：索引是 " + indexModelId
                    + "，向量是 " + vectorModelId
                    + "。换模型需要全量重算。";
        }
        return null;
    }

    /** 两个模型能混存吗。 */
    public static boolean canMix(@Nullable String a, @Nullable String b) {
        return checkModelMatch(a, b) == null;
    }

    /**
     * 换模型需要全量重算吗。
     *
     * @param oldModelId 旧模型
     * @param newModelId 新模型
     */
    public static boolean needsRebuild(@Nullable String oldModelId, @Nullable String newModelId) {
        if (oldModelId == null || oldModelId.isEmpty()) return false;
        if (newModelId == null || newModelId.isEmpty()) return false;
        return !oldModelId.equals(newModelId);
    }

    /** 已注册引擎的只读视图（诊断用）。 */
    @NonNull
    public static synchronized Map<String, OxEmbeddingEngineApi> snapshot() {
        return Collections.unmodifiableMap(new LinkedHashMap<>(ENGINES));
    }
}
