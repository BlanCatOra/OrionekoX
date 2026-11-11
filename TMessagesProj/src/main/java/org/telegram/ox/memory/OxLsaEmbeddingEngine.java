package org.telegram.ox.memory;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.telegram.ox.OxEmbeddingProvider;

/**
 * P2-1：把现有 48 维 LSA 包成 {@link OxEmbeddingEngineApi}。
 *
 * <p><b>保留做 fallback</b>（P2-1 明确）：ONNX 模型没下载完、
 * 或设备不支持时，回退到这个引擎。
 *
 * <p>LSA 是「按 agent 训练」的——同一个 agent 的向量才可比。
 * 所以 {@link #embed(String)} 需要 agentId，这里用构造参数固定。
 */
public final class OxLsaEmbeddingEngine implements OxEmbeddingEngineApi {

    /** 模型 id，与 {@link OxEmbeddingProvider#MODEL} 一致。 */
    public static final String MODEL_ID = OxEmbeddingProvider.MODEL;

    /** 维度，与 {@link OxEmbeddingProvider#DIM} 一致。 */
    public static final int DIM = OxEmbeddingProvider.DIM;

    @NonNull private final String agentId;
    private volatile boolean cancelled;

    /**
     * @param agentId LSA 空间按 agent 隔离，必须给
     */
    public OxLsaEmbeddingEngine(@NonNull String agentId) {
        this.agentId = agentId;
    }

    @Nullable
    @Override
    public float[] embed(@NonNull String text) {
        if (cancelled) return null;
        // LSA 的 embed 签名要 memId——传 0 表示「不入库，只算向量」。
        return OxEmbeddingProvider.embed(agentId, 0L, text);
    }

    @NonNull
    @Override
    public String modelId() {
        return MODEL_ID;
    }

    @Override
    public int dim() {
        return DIM;
    }

    @Override
    public void cancel() {
        cancelled = true;
    }

    @Override
    public boolean isCancelled() {
        return cancelled;
    }

    @Override
    public void resetCancel() {
        cancelled = false;
    }

    @Override
    public boolean available() {
        // LSA 是纯本地计算，永远可用。
        return true;
    }

    @NonNull
    @Override
    public String displayName() {
        return "本地 LSA（48 维）";
    }
}
