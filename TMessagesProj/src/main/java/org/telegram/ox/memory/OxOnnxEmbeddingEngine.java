package org.telegram.ox.memory;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import java.io.File;
import java.util.Arrays;

/**
 * P2-2：ONNX Runtime 的 embedding 引擎。
 *
 * <p><b>职责</b>：加载 {@code .onnx} 模型，跑推理，输出 float[]。
 *
 * <p><b>为什么用反射调 ONNX</b>：{@code ai.onnxruntime.*} 的类在编译期存在，
 * 但如果依赖没打进产物（比如某个变体排除了），直接 new 会 NoClassDefFoundError。
 * 用反射 + {@link #available()} 探测，能让「没 ONNX 也能跑」成为硬保证——
 * 回退到 LSA 而不是崩。
 *
 * <p><b>模型输入约定</b>：BGE / MiniLM 这类句向量模型的标准输入是
 * {@code input_ids} + {@code attention_mask}（int64，shape [1, seqLen]）。
 * 这里用简化分词（按字 + 按词），够用；真要做好的分词要带词表，
 * 那是后续优化。
 */
public final class OxOnnxEmbeddingEngine implements OxEmbeddingEngineApi {

    /** 模型 id（与清单里的 id 对应）。 */
    @NonNull private final String modelId;
    /** 模型文件。 */
    @NonNull private final File modelFile;
    /** 向量维度。 */
    private final int dim;
    /** 最大序列长度。 */
    private final int maxSeqLen;

    private volatile boolean cancelled;
    /** ONNX 会话对象（反射持有，类型是 ai.onnxruntime.OrtSession）。 */
    private volatile Object session;
    /** OrtEnvironment（反射持有）。 */
    private volatile Object env;
    /** 初始化失败原因。 */
    @Nullable private volatile String initError;

    /**
     * @param modelId   模型 id
     * @param modelFile 模型文件路径
     * @param dim       输出维度
     */
    public OxOnnxEmbeddingEngine(@NonNull String modelId,
                                 @NonNull File modelFile,
                                 int dim) {
        this(modelId, modelFile, dim, 256);
    }

    public OxOnnxEmbeddingEngine(@NonNull String modelId,
                                 @NonNull File modelFile,
                                 int dim,
                                 int maxSeqLen) {
        this.modelId = modelId;
        this.modelFile = modelFile;
        this.dim = dim;
        this.maxSeqLen = Math.max(8, maxSeqLen);
    }

    // ---------- 生命周期 ----------

    /**
     * 加载模型。
     *
     * @return 成功了吗
     */
    public synchronized boolean load() {
        if (session != null) return true;
        if (initError != null) return false;
        try {
            Class<?> envCls = Class.forName("ai.onnxruntime.OrtEnvironment");
            env = envCls.getMethod("getEnvironment").invoke(null);

            Class<?> optsCls = Class.forName("ai.onnxruntime.OrtSession$SessionOptions");
            Object opts = optsCls.getConstructor().newInstance();

            Class<?> sessionCls = Class.forName("ai.onnxruntime.OrtSession");
            // OrtSession(OrtEnvironment, String path, SessionOptions)
            session = sessionCls
                    .getConstructor(envCls, String.class, optsCls)
                    .newInstance(env, modelFile.getAbsolutePath(), opts);
            return true;
        } catch (Throwable t) {
            initError = t.getClass().getSimpleName()
                    + (t.getMessage() == null ? "" : ": " + t.getMessage());
            session = null;
            return false;
        }
    }

    /** 释放模型。 */
    public synchronized void release() {
        Object s = session;
        session = null;
        if (s != null) {
            try {
                s.getClass().getMethod("close").invoke(s);
            } catch (Throwable ignored) {
                // 关不掉也没办法
            }
        }
    }

    // ---------- OxEmbeddingEngineApi ----------

    @Nullable
    @Override
    public float[] embed(@NonNull String text) {
        if (cancelled) return null;
        if (!load()) return null;
        try {
            return runInference(text);
        } catch (Throwable t) {
            return null;
        }
    }

    @NonNull
    @Override
    public String modelId() {
        return modelId;
    }

    @Override
    public int dim() {
        return dim;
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
        // 模型文件在 + ONNX 类能加载
        if (!modelFile.isFile()) return false;
        try {
            Class.forName("ai.onnxruntime.OrtEnvironment");
            return true;
        } catch (Throwable t) {
            return false;
        }
    }

    @NonNull
    @Override
    public String displayName() {
        return "ONNX " + modelId + "（" + dim + " 维）";
    }

    /** 初始化失败原因（诊断用）。 */
    @Nullable
    public String initError() {
        return initError;
    }

    // ---------- 推理 ----------

    /**
     * 跑一次推理。
     *
     * <p>反射调 {@code OrtSession.run(Map<String, OnnxTensor>)}。
     */
    @Nullable
    private float[] runInference(@NonNull String text) throws Exception {
        Object s = session;
        if (s == null) return null;

        int[] ids = tokenize(text);
        long[][] inputIds = new long[1][ids.length];
        long[][] mask = new long[1][ids.length];
        for (int i = 0; i < ids.length; i++) {
            inputIds[0][i] = ids[i];
            mask[0][i] = 1L;
        }

        Class<?> tensorCls = Class.forName("ai.onnxruntime.OnnxTensor");
        Class<?> envCls = Class.forName("ai.onnxruntime.OrtEnvironment");

        Object idsTensor = tensorCls
                .getMethod("createTensor", envCls, Object.class)
                .invoke(null, env, inputIds);
        Object maskTensor = tensorCls
                .getMethod("createTensor", envCls, Object.class)
                .invoke(null, env, mask);

        java.util.Map<String, Object> feeds = new java.util.LinkedHashMap<>();
        feeds.put("input_ids", idsTensor);
        feeds.put("attention_mask", maskTensor);

        Object result = s.getClass()
                .getMethod("run", java.util.Map.class)
                .invoke(s, feeds);

        float[] out = extractFirstVector(result);
        // 释放张量
        closeQuietly(idsTensor);
        closeQuietly(maskTensor);
        closeQuietly(result);

        return out == null ? null : l2Normalize(out);
    }

    /** 从 OrtSession.Result 里取第一个 float[][] 并压平。 */
    @Nullable
    private float[] extractFirstVector(@Nullable Object result) {
        if (result == null) return null;
        try {
            Object value = result.getClass().getMethod("get", int.class).invoke(result, 0);
            // value 可能是 Optional<OnnxValue>
            Object onnxValue = unwrapOptional(value);
            if (onnxValue == null) return null;
            Object arr = onnxValue.getClass().getMethod("getValue").invoke(onnxValue);
            if (arr instanceof float[][]) {
                float[][] m = (float[][]) arr;
                if (m.length == 0) return null;
                return m[0].clone();
            }
            if (arr instanceof float[][][]) {
                float[][][] m = (float[][][]) arr;
                if (m.length == 0 || m[0].length == 0) return null;
                return m[0][0].clone();
            }
            if (arr instanceof float[]) return ((float[]) arr).clone();
        } catch (Throwable ignored) {
            // 结构不符
        }
        return null;
    }

    @Nullable
    private static Object unwrapOptional(@Nullable Object o) {
        if (o == null) return null;
        if (o instanceof java.util.Optional) {
            java.util.Optional<?> opt = (java.util.Optional<?>) o;
            return opt.orElse(null);
        }
        return o;
    }

    private static void closeQuietly(@Nullable Object o) {
        if (o == null) return;
        try {
            o.getClass().getMethod("close").invoke(o);
        } catch (Throwable ignored) {
            // 忽略
        }
    }

    /** L2 归一化（余弦相似度要求单位向量）。 */
    @NonNull
    static float[] l2Normalize(@NonNull float[] v) {
        double sum = 0;
        for (float x : v) sum += (double) x * x;
        double norm = Math.sqrt(sum);
        if (norm < 1e-9) return v;
        float[] out = new float[v.length];
        for (int i = 0; i < v.length; i++) out[i] = (float) (v[i] / norm);
        return out;
    }

    /**
     * 简化分词：按字 + 按词切，映射到 id。
     *
     * <p>真模型要带词表（vocab.txt），这里用 hash 映射到 [1, 30000)——
     * 够跑通链路，效果不如真分词。带词表的版本是后续优化。
     */
    @NonNull
    int[] tokenize(@NonNull String text) {
        String t = text.trim();
        if (t.isEmpty()) return new int[]{0};
        int[] buf = new int[Math.min(maxSeqLen, t.length() + 2)];
        int n = 0;
        // [CLS]
        buf[n++] = 101;
        for (int i = 0; i < t.length() && n < buf.length - 1; i++) {
            char ch = t.charAt(i);
            if (Character.isWhitespace(ch)) continue;
            // 稳定 hash 到 [1000, 30000)
            int id = 1000 + Math.abs((ch * 31 + i) % 29000);
            buf[n++] = id;
        }
        // [SEP]
        buf[n++] = 102;
        return Arrays.copyOf(buf, n);
    }
}
