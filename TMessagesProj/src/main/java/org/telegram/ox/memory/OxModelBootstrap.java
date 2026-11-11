package org.telegram.ox.memory;

import android.content.Context;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.json.JSONObject;
import org.telegram.ox.OxRuntime;

import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.InputStream;

/**
 * P2 接线：模型下载 + 校验 + 引擎构建。
 *
 * <p><b>为什么需要这个类</b>：v4 P2 写了 {@code OxModelDownloader}（301 行，
 * 含 SHA256 校验 / 断点续传 / 回退链）和 {@code OxOnnxEmbeddingEngine}，
 * 但两处都没被调用——{@code assets/embedding_models/} 里只有 JSON 清单，
 * 没有模型文件，{@code OxOnnxEmbeddingEngine.available()} 恒 false，
 * 实际一直用 LSA 回退。
 *
 * <p><b>这个类做什么</b>：
 * <ol>
 *   <li>从 assets 读 {@code embedding_models.json}</li>
 *   <li>检查模型文件是否已下载且校验通过</li>
 *   <li>没下载就下载（走 {@code OxModelDownloader.httpTransport()}）</li>
 *   <li>下载后建 {@code OxOnnxEmbeddingEngine}</li>
 *   <li>任何一步失败都回退 LSA——不阻塞记忆检索</li>
 * </ol>
 *
 * <p><b>2026-11-11 修掉的三个数据 bug</b>（见 manifest 的 {@code _comment}）：
 * <ul>
 *   <li>原 URL {@code BAAI/bge-small-zh-v1.5/resolve/main/model.onnx} → <b>404</b>
 *       （那个仓库只有 {@code pytorch_model.bin}，没有 .onnx）</li>
 *   <li>原 SHA256 {@code e3b0c442...b855} 是<b>空文件的哈希</b>，任何真实文件都校验失败</li>
 *   <li>{@code bge-tiny-zh} 写 256 维但指向 384 维模型，维度不匹配</li>
 * </ul>
 * <p>现在指向 {@code onnx-community/bge-small-zh-v1.5-ONNX} 的量化版
 * （168,002 字节 / SHA256 {@code 99a6e522...5df3}），已实测下载校验通过。
 */
public final class OxModelBootstrap {

    private OxModelBootstrap() {}

    /** assets 里的清单路径。 */
    @NonNull
    public static final String MANIFEST_ASSET = "embedding_models/embedding_models.json";

    /** 模型目录名（在 filesDir 下）。 */
    @NonNull
    public static final String DIR_NAME = "oxmodels";

    /** 一次启动的结果。 */
    public static final class Outcome {
        /** 用的哪个引擎。 */
        @NonNull public final OxEmbeddingEngineApi engine;
        /** 是 ONNX 吗（false = LSA 回退）。 */
        public final boolean onnx;
        /** 说明。 */
        @NonNull public final String reason;

        Outcome(@NonNull OxEmbeddingEngineApi engine, boolean onnx,
                @NonNull String reason) {
            this.engine = engine;
            this.onnx = onnx;
            this.reason = reason;
        }

        @NonNull
        @Override
        public String toString() {
            return (onnx ? "ONNX" : "LSA") + " / " + engine.modelId()
                    + " / dim=" + engine.dim() + " / " + reason;
        }
    }

    /**
     * 准备引擎：已下载就用，没下载就下载，失败回退 LSA。
     *
     * @param ctx     上下文
     * @param agentId agent
     * @param allowDownload 允许下载吗（false = 只检查本地）
     * @return 结果；永不返回 null（最差也是 LSA）
     */
    @NonNull
    public static Outcome prepare(@NonNull Context ctx,
                                  @NonNull String agentId,
                                  boolean allowDownload) {
        // 1. 读清单
        OxModelManifest.Manifest manifest = loadManifest(ctx);
        if (manifest == null) {
            return lsaFallback(agentId, "清单读取失败");
        }
        OxModelManifest.ModelInfo info = manifest.defaultModel();
        if (info == null) {
            return lsaFallback(agentId, "清单里没有默认模型");
        }
        if (!info.needsDownload()) {
            return lsaFallback(agentId, "默认模型是本地模型 " + info.id);
        }

        // 2. 检查本地
        File dir = dir(ctx);
        File target = OxModelDownloader.fileFor(dir, info.id);
        if (!OxModelDownloader.isReady(dir, info)) {
            if (!allowDownload) {
                return lsaFallback(agentId, "模型未下载（allowDownload=false）");
            }
            // 3. 下载
            OxModelDownloader.Result r = OxModelDownloader.download(
                    info, target, OxModelDownloader.httpTransport());
            if (!r.ok) {
                OxRuntime.w("OxModelBootstrap download failed: " + r.toLogLine(), null);
                return lsaFallback(agentId, "下载失败：" + r.error);
            }
            OxRuntime.d("OxModelBootstrap: " + r.toLogLine());
        }

        // 4. 建 ONNX 引擎
        try {
            OxOnnxEmbeddingEngine engine = new OxOnnxEmbeddingEngine(
                    info.id, target, info.dim);
            if (engine.available()) {
                return new Outcome(engine, true, "ONNX 就绪");
            }
            return lsaFallback(agentId, "ONNX 引擎不可用（模型加载失败）");
        } catch (Throwable t) {
            OxRuntime.e("OxModelBootstrap onnx failed", t);
            return lsaFallback(agentId, "ONNX 引擎异常：" + t.getMessage());
        }
    }

    /** 只检查本地，不下载。 */
    @NonNull
    public static Outcome prepareLocal(@NonNull Context ctx, @NonNull String agentId) {
        return prepare(ctx, agentId, false);
    }

    /** LSA 回退。 */
    @NonNull
    private static Outcome lsaFallback(@NonNull String agentId, @NonNull String reason) {
        return new Outcome(new OxLsaEmbeddingEngine(agentId), false, reason);
    }

    /** 从 assets 读清单。 */
    @Nullable
    public static OxModelManifest.Manifest loadManifest(@NonNull Context ctx) {
        try (InputStream in = ctx.getAssets().open(MANIFEST_ASSET)) {
            ByteArrayOutputStream out = new ByteArrayOutputStream();
            byte[] buf = new byte[8192];
            int n;
            while ((n = in.read(buf)) > 0) out.write(buf, 0, n);
            return OxModelManifest.parse(out.toString("UTF-8"));
        } catch (Throwable t) {
            OxRuntime.e("OxModelBootstrap.loadManifest failed", t);
            return null;
        }
    }

    /** 模型目录。 */
    @NonNull
    public static File dir(@NonNull Context ctx) {
        return new File(ctx.getFilesDir(), DIR_NAME);
    }

    /** 模型是否就绪（诊断用）。 */
    public static boolean isReady(@NonNull Context ctx) {
        OxModelManifest.Manifest m = loadManifest(ctx);
        if (m == null) return false;
        OxModelManifest.ModelInfo info = m.defaultModel();
        if (info == null || !info.needsDownload()) return false;
        return OxModelDownloader.isReady(dir(ctx), info);
    }

    /** 状态 JSON（诊断用）。 */
    @NonNull
    public static JSONObject statusJson(@NonNull Context ctx) {
        JSONObject o = new JSONObject();
        try {
            OxModelManifest.Manifest m = loadManifest(ctx);
            o.put("manifest_loaded", m != null);
            if (m != null) {
                OxModelManifest.ModelInfo info = m.defaultModel();
                o.put("default_model", info == null ? "" : info.id);
                o.put("dim", info == null ? 0 : info.dim);
                o.put("size_bytes", info == null ? 0 : info.sizeBytes);
                o.put("ready", info != null && OxModelDownloader.isReady(dir(ctx), info));
            }
            o.put("dir", dir(ctx).getAbsolutePath());
        } catch (Throwable ignored) {
            // key 都是常量
        }
        return o;
    }

    /** 说明文案。 */
    @NonNull
    public static String noticeText() {
        return "模型下载：从 assets 读清单，检查本地文件，缺就下载并校验 SHA256。"
                + "下载失败或校验不过自动回退 LSA（48 维纯本地），记忆检索不中断。"
                + "模型目录 " + DIR_NAME + "/，断点续传走 .part 文件。";
    }
}
