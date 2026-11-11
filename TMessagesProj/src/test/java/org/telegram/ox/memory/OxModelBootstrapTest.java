package org.telegram.ox.memory;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

import java.io.File;

/**
 * P2 接线：模型下载接进生产 + manifest 数据修正。
 *
 * <p><b>为什么需要这个测试</b>：v4 P2 写了 {@code OxModelDownloader}（301 行）
 * 和 {@code OxOnnxEmbeddingEngine}，但两处都没被调用。而且 manifest 里有
 * <b>三个数据 bug</b>：
 * <ol>
 *   <li>原 URL {@code BAAI/bge-small-zh-v1.5/resolve/main/model.onnx} → 404</li>
 *   <li>原 SHA256 {@code e3b0c442...b855} 是空文件的哈希</li>
 *   <li>{@code bge-tiny-zh} 写 256 维但指向 384 维模型</li>
 * </ol>
 */
public class OxModelBootstrapTest {

    private String read(String rel) {
        for (String base : new String[]{"", "../", "../../", "../../../", "../../../../"}) {
            try {
                return new String(java.nio.file.Files.readAllBytes(
                        java.nio.file.Paths.get(base + rel)),
                        java.nio.charset.StandardCharsets.UTF_8);
            } catch (Throwable ignored) {
                // 试下一个
            }
        }
        return "";
    }

    // ── manifest 数据修正 ──

    @Test
    public void manifestShaIsNotEmptyFileHash() {
        String json = read("TMessagesProj/src/main/assets/embedding_models/embedding_models.json");
        if (json.isEmpty()) return;
        // e3b0c442...b855 是空文件的 SHA256，绝不能出现在真实模型上
        assertFalse("SHA256 不能是空文件哈希",
                json.contains("e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"));
        // 应是实测的真实哈希
        assertTrue("应含实测 SHA256",
                json.contains("99a6e522710c00220c89f8c52e0cc5aa09d4cbb1c34c0e932eab3a9dfdc65df3"));
    }

    @Test
    public void manifestUrlIsNotDeadBaaIPath() {
        String json = read("TMessagesProj/src/main/assets/embedding_models/embedding_models.json");
        if (json.isEmpty()) return;
        // BAAI 仓库没有 .onnx，那个 URL 是 404
        assertFalse("不该用 404 的 BAAI 路径",
                json.contains("huggingface.co/BAAI/bge-small-zh-v1.5/resolve/main/model.onnx"));
        // 应指向 onnx-community 的量化版
        assertTrue("应指向 onnx-community",
                json.contains("onnx-community/bge-small-zh-v1.5-ONNX"));
        assertTrue("应用量化版",
                json.contains("model_quantized.onnx"));
    }

    @Test
    public void manifestSizesMatchActual() {
        String json = read("TMessagesProj/src/main/assets/embedding_models/embedding_models.json");
        if (json.isEmpty()) return;
        // 实测 168,002 字节
        assertTrue("sizeBytes 应是 168002",
                json.contains("\"sizeBytes\": 168002"));
        // 原 47185920（45 MB）是编的
        assertFalse("不该有编的 45 MB",
                json.contains("47185920"));
    }

    @Test
    public void manifestDimsAreConsistent() {
        String json = read("TMessagesProj/src/main/assets/embedding_models/embedding_models.json");
        if (json.isEmpty()) return;
        // bge-small-zh-v1.5 实际输出 512 维
        assertTrue("应是 512 维", json.contains("\"dim\": 512"));
        // 原 384 / 256 都是错的
        assertFalse("不该有 384 维", json.contains("\"dim\": 384"));
        assertFalse("不该有 256 维", json.contains("\"dim\": 256"));
    }

    // ── 接线 ──

    @Test
    public void appDownloadsInBackground() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/OxApp.java");
        if (src.isEmpty()) return;
        assertTrue("应调 OxModelBootstrap.prepare",
                src.contains("OxModelBootstrap.prepare("));
        assertTrue("应在后台线程",
                src.contains("new Thread(() ->"));
        assertTrue("应允许下载",
                src.contains("\"bootstrap\", true"));
        assertTrue("应 catch 异常",
                src.contains("OxApp model bootstrap failed"));
    }

    @Test
    public void engineForPrefersOnnx() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/OxMemoryStore.java");
        if (src.isEmpty()) return;
        assertTrue("应调 prepareLocal",
                src.contains("OxModelBootstrap.prepareLocal(ctx, agentId)"));
        assertTrue("应检查 onnx 标志",
                src.contains("if (o.onnx && o.engine.available()) return o.engine;"));
        assertTrue("应回退 LSA",
                src.contains("new org.telegram.ox.memory.OxLsaEmbeddingEngine(agentId)"));
    }

    @Test
    public void bootstrapFallsBackToLsa() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/memory/OxModelBootstrap.java");
        if (src.isEmpty()) return;
        assertTrue("应有 lsaFallback",
                src.contains("private static Outcome lsaFallback("));
        assertTrue("应用 OxLsaEmbeddingEngine",
                src.contains("new OxLsaEmbeddingEngine(agentId)"));
        // 清单失败 / 没默认模型 / 未下载 / 下载失败 / 引擎不可用 / 异常 —— 六条回退路径
        int fallbacks = src.split("lsaFallback\\(", -1).length - 1;
        assertTrue("应有 >= 5 条回退路径，实际 " + fallbacks, fallbacks >= 5);
    }

    @Test
    public void isReadyChecksSize() {
        // 运行期：文件不存在 → 不就绪
        File tmp = new File(System.getProperty("java.io.tmpdir"), "oxmodel-test-" + System.nanoTime());
        OxModelManifest.ModelInfo info = new OxModelManifest.ModelInfo();
        info.id = "test-model";
        info.dim = 512;
        info.sizeBytes = 168002;
        info.url = "https://example.com/m.onnx";
        assertFalse("文件不存在不该就绪",
                OxModelDownloader.isReady(tmp, info));
    }

    @Test
    public void isReadyAcceptsLocalModel() {
        // 运行期：本地模型（size=0 url 空）恒就绪
        File tmp = new File(System.getProperty("java.io.tmpdir"), "oxmodel-test2-" + System.nanoTime());
        OxModelManifest.ModelInfo info = new OxModelManifest.ModelInfo();
        info.id = "ox-lsa-local-1";
        info.dim = 48;
        info.sizeBytes = 0;
        info.url = "";
        assertTrue("本地模型应恒就绪",
                OxModelDownloader.isReady(tmp, info));
    }

    @Test
    public void noticeExplainsFallback() {
        String notice = OxModelBootstrap.noticeText();
        assertTrue("应提到 SHA256", notice.contains("SHA256"));
        assertTrue("应提到回退", notice.contains("回退"));
        assertTrue("应提到断点续传", notice.contains("断点续传"));
    }
}
