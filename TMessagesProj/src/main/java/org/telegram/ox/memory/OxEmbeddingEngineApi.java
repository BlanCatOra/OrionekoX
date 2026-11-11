package org.telegram.ox.memory;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

/**
 * P2-1：embedding 引擎接口。
 *
 * <p>调用方依赖这个接口，不依赖具体实现——这样从 48 维 LSA 换到
 * ONNX 模型（384/768 维）不用改调用方。
 *
 * <p><b>模型版本字段</b>（P2-1 明确）：每个实现必须给出稳定的
 * {@link #modelId()}，向量表按它分区——<b>禁止混存不同模型的向量</b>，
 * 因为不同模型的向量空间不可比。
 */
public interface OxEmbeddingEngineApi {

    /**
     * 把文本编码成向量。
     *
     * @param text 输入文本
     * @return 长度为 {@link #dim()} 的单位向量；失败返回 null
     */
    @Nullable
    float[] embed(@NonNull String text);

    /**
     * 模型标识（稳定，不可变）。
     *
     * <p>形如 {@code ox-lsa-local-1} / {@code bge-small-zh-v1.5}。
     * 换模型必须换 id，否则向量表会混存。
     */
    @NonNull
    String modelId();

    /** 向量维度。 */
    int dim();

    /**
     * 取消当前正在进行的编码。
     *
     * <p>实现可以是「设一个 flag，下次循环检查」——不必真的中断线程。
     * 对单条短文本的编码，这个方法通常无事可做。
     */
    void cancel();

    /**
     * 是否已取消。
     *
     * <p>长任务（全量重算）循环里要检查这个。
     */
    boolean isCancelled();

    /** 重置取消状态（开始新一轮任务前调）。 */
    void resetCancel();

    /**
     * 引擎是否可用。
     *
     * <p>ONNX 模型没下载完时返回 false，调用方应回退到 LSA。
     */
    boolean available();

    /** 引擎的人类可读名字（给设置页显示）。 */
    @NonNull
    String displayName();
}
