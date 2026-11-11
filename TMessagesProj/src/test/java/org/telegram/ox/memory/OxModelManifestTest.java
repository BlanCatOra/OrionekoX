package org.telegram.ox.memory;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertNull;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

import java.io.ByteArrayInputStream;
import java.io.File;
import java.io.FileOutputStream;
import java.nio.charset.StandardCharsets;

/**
 * P2-2：ONNX Runtime 接入——清单、下载、校验、断点续传、回退。
 *
 * <p>验收：真机上 {@code embed("测试")} 返回正确维度的 float[]，耗时记录在日志。
 *
 * <p>纯 JVM 测不了 ONNX 推理（需要 native 库），这里测**下载链路**——
 * 那是 P2-2 的核心工程部分，ONNX 只是执行后端。
 */
public class OxModelManifestTest {

    private static final String MANIFEST_JSON = "{\n"
            + "  \"version\": 1,\n"
            + "  \"default\": \"big\",\n"
            + "  \"models\": [\n"
            + "    {\"id\":\"big\",\"dim\":384,\"sizeBytes\":20,\"sha256\":\"\","
            + "     \"url\":\"https://x/big.onnx\",\"fallbackTo\":\"small\",\"license\":\"MIT\"},\n"
            + "    {\"id\":\"small\",\"dim\":256,\"sizeBytes\":10,\"sha256\":\"\","
            + "     \"url\":\"https://x/small.onnx\",\"fallbackTo\":\"local\",\"license\":\"MIT\"},\n"
            + "    {\"id\":\"local\",\"dim\":48,\"sizeBytes\":0,\"sha256\":\"\","
            + "     \"url\":\"\",\"fallbackTo\":\"\",\"license\":\"Apache-2.0\"}\n"
            + "  ],\n"
            + "  \"runtime\": {\"library\":\"onnxruntime-android\",\"version\":\"1.20.0\","
            + "                \"aarSizeBytes\":27867924,\"license\":\"MIT\"}\n"
            + "}";

    // ── 1. 清单解析 ──

    @Test
    public void parsesManifest() {
        OxModelManifest.Manifest m = OxModelManifest.parse(MANIFEST_JSON);
        assertNotNull("应能解析", m);
        assertEquals("版本应是 1", 1, m.version);
        assertEquals("默认应是 big", "big", m.defaultId);
        assertEquals("应有 3 个模型", 3, m.models.size());
    }

    @Test
    public void parsesModelFields() {
        OxModelManifest.Manifest m = OxModelManifest.parse(MANIFEST_JSON);
        OxModelManifest.ModelInfo big = m.get("big");
        assertNotNull("应有 big", big);
        assertEquals("维度应是 384", 384, big.dim);
        assertEquals("大小应是 20", 20L, big.sizeBytes);
        assertEquals("回退应是 small", "small", big.fallbackTo);
        assertEquals("许可证应是 MIT", "MIT", big.license);
        assertTrue("big 需要下载", big.needsDownload());
        assertTrue("big 有回退", big.hasFallback());
    }

    @Test
    public void localModelNeedsNoDownload() {
        OxModelManifest.Manifest m = OxModelManifest.parse(MANIFEST_JSON);
        OxModelManifest.ModelInfo local = m.get("local");
        assertNotNull("应有 local", local);
        assertFalse("本地模型不需要下载", local.needsDownload());
        assertFalse("本地模型没有回退", local.hasFallback());
        assertEquals("本地模型 48 维", 48, local.dim);
    }

    @Test
    public void parsesRuntimeInfo() {
        OxModelManifest.Manifest m = OxModelManifest.parse(MANIFEST_JSON);
        assertEquals("库名应正确", "onnxruntime-android", m.runtime.library);
        assertEquals("版本应正确", "1.20.0", m.runtime.version);
        assertEquals("AAR 大小应正确", 27867924L, m.runtime.aarSizeBytes);
        assertEquals("许可证应正确", "MIT", m.runtime.license);
    }

    @Test
    public void parseHandlesInvalidJson() {
        assertNull("null 返回 null", OxModelManifest.parse(null));
        assertNull("空串返回 null", OxModelManifest.parse(""));
        assertNull("非法 JSON 返回 null", OxModelManifest.parse("not json"));
    }

    @Test
    public void defaultModelResolves() {
        OxModelManifest.Manifest m = OxModelManifest.parse(MANIFEST_JSON);
        OxModelManifest.ModelInfo d = m.defaultModel();
        assertNotNull("应有默认模型", d);
        assertEquals("默认应是 big", "big", d.id);
    }

    // ── 2. 回退链 ──

    @Test
    public void fallbackResolvesToFirstUsable() {
        OxModelManifest.Manifest m = OxModelManifest.parse(MANIFEST_JSON);
        // 只有 local 可用
        OxModelManifest.ModelInfo r = OxModelManifest.resolveFallback(m, "big",
                info -> "local".equals(info.id));
        assertNotNull("应回退到 local", r);
        assertEquals("应是 local", "local", r.id);
    }

    @Test
    public void fallbackStopsAtFirstUsable() {
        OxModelManifest.Manifest m = OxModelManifest.parse(MANIFEST_JSON);
        // small 和 local 都可用，应停在 small
        OxModelManifest.ModelInfo r = OxModelManifest.resolveFallback(m, "big",
                info -> "small".equals(info.id) || "local".equals(info.id));
        assertNotNull("应回退", r);
        assertEquals("应停在 small", "small", r.id);
    }

    @Test
    public void fallbackReturnsNullWhenNoneUsable() {
        OxModelManifest.Manifest m = OxModelManifest.parse(MANIFEST_JSON);
        OxModelManifest.ModelInfo r = OxModelManifest.resolveFallback(m, "big",
                info -> false);
        assertNull("都不可用应返回 null", r);
    }

    @Test
    public void fallbackHandlesUnknownStart() {
        OxModelManifest.Manifest m = OxModelManifest.parse(MANIFEST_JSON);
        assertNull("未知模型应返回 null",
                OxModelManifest.resolveFallback(m, "nonexistent", info -> true));
    }

    @Test
    public void fallbackChainIsBounded() {
        // 配置成环也不能死循环——最多走 5 步。
        String cyclic = "{\"version\":1,\"default\":\"a\",\"models\":["
                + "{\"id\":\"a\",\"url\":\"u\",\"fallbackTo\":\"b\"},"
                + "{\"id\":\"b\",\"url\":\"u\",\"fallbackTo\":\"a\"}]}";
        OxModelManifest.Manifest m = OxModelManifest.parse(cyclic);
        assertNotNull("应能解析", m);
        OxModelManifest.ModelInfo r = OxModelManifest.resolveFallback(m, "a", info -> false);
        assertNull("成环应返回 null 而不是死循环", r);
    }

    // ── 3. 下载：成功路径 ──

    @Test
    public void downloadWritesFile() throws Exception {
        File dir = tempDir();
        OxModelManifest.ModelInfo info = model("m1", 20, "");
        OxModelDownloader.Transport t = fakeTransport("01234567890123456789");

        OxModelDownloader.Result r = OxModelDownloader.download(info,
                new File(dir, "m1.onnx"), t);

        assertTrue("应成功", r.ok);
        assertEquals("应写 20 字节", 20L, r.bytes);
        assertFalse("不是续传", r.resumed);
        File target = new File(dir, "m1.onnx");
        assertTrue("文件应存在", target.isFile());
        assertEquals("文件大小应 20", 20L, target.length());
        assertFalse("不该留 .part", new File(dir, "m1.onnx.part").exists());
        cleanup(dir);
    }

    @Test
    public void downloadVerifiesChecksum() throws Exception {
        File dir = tempDir();
        String body = "01234567890123456789";
        // 先算正确的 SHA256
        File tmp = new File(dir, "tmp");
        try (FileOutputStream out = new FileOutputStream(tmp)) {
            out.write(body.getBytes(StandardCharsets.UTF_8));
        }
        String good = OxModelDownloader.sha256(tmp);
        tmp.delete();

        OxModelManifest.ModelInfo info = model("m1", 20, good);
        OxModelDownloader.Result r = OxModelDownloader.download(info,
                new File(dir, "m1.onnx"), fakeTransport(body));
        assertTrue("正确 SHA256 应通过", r.ok);
        cleanup(dir);
    }

    @Test
    public void downloadRejectsBadChecksum() throws Exception {
        File dir = tempDir();
        OxModelManifest.ModelInfo info = model("m1", 20,
                "0000000000000000000000000000000000000000000000000000000000000000");
        OxModelDownloader.Result r = OxModelDownloader.download(info,
                new File(dir, "m1.onnx"), fakeTransport("01234567890123456789"));

        assertFalse("错误 SHA256 应拒绝", r.ok);
        assertTrue("错误应提到 SHA256", r.error.contains("SHA256"));
        assertFalse("不该留正式文件", new File(dir, "m1.onnx").exists());
        assertFalse("不该留 .part", new File(dir, "m1.onnx.part").exists());
        cleanup(dir);
    }

    @Test
    public void downloadRejectsWrongSize() throws Exception {
        File dir = tempDir();
        OxModelManifest.ModelInfo info = model("m1", 20, "");
        // 只给 10 字节
        OxModelDownloader.Result r = OxModelDownloader.download(info,
                new File(dir, "m1.onnx"), fakeTransport("0123456789"));

        assertFalse("大小不符应拒绝", r.ok);
        assertTrue("错误应提到大小", r.error.contains("大小"));
        cleanup(dir);
    }

    // ── 4. 断点续传 ──

    @Test
    public void downloadResumesFromPartial() throws Exception {
        File dir = tempDir();
        File part = new File(dir, "m1.onnx.part");
        // 已有前 10 字节
        try (FileOutputStream out = new FileOutputStream(part)) {
            out.write("0123456789".getBytes(StandardCharsets.UTF_8));
        }

        OxModelManifest.ModelInfo info = model("m1", 20, "");
        // 传输层只给后 10 字节，并断言 fromByte=10
        final long[] askedFrom = {-1};
        OxModelDownloader.Transport t = (url, fromByte) -> {
            askedFrom[0] = fromByte;
            return new OxModelDownloader.Stream(
                    new ByteArrayInputStream("9876543210".getBytes(StandardCharsets.UTF_8)),
                    20, true);
        };

        OxModelDownloader.Result r = OxModelDownloader.download(info,
                new File(dir, "m1.onnx"), t);

        assertEquals("应从第 10 字节续传", 10L, askedFrom[0]);
        assertTrue("应成功", r.ok);
        assertTrue("应标记为续传", r.resumed);
        assertEquals("最终应 20 字节", 20L, r.bytes);
        cleanup(dir);
    }

    @Test
    public void downloadStartsFromZeroWithoutPartial() throws Exception {
        File dir = tempDir();
        final long[] askedFrom = {-1};
        OxModelDownloader.Transport t = (url, fromByte) -> {
            askedFrom[0] = fromByte;
            return new OxModelDownloader.Stream(
                    new ByteArrayInputStream("01234567890123456789".getBytes(StandardCharsets.UTF_8)),
                    20, false);
        };
        OxModelDownloader.Result r = OxModelDownloader.download(model("m1", 20, ""),
                new File(dir, "m1.onnx"), t);
        assertEquals("应从 0 开始", 0L, askedFrom[0]);
        assertFalse("不是续传", r.resumed);
        assertTrue("应成功", r.ok);
        cleanup(dir);
    }

    // ── 5. 回退 ──

    @Test
    public void downloadFallsBackOnFailure() throws Exception {
        File dir = tempDir();
        OxModelManifest.Manifest m = OxModelManifest.parse(MANIFEST_JSON);
        // big 失败（传输层抛异常），small 成功
        OxModelDownloader.Transport t = (url, fromByte) -> {
            if (url.contains("big")) throw new java.io.IOException("网络断了");
            return new OxModelDownloader.Stream(
                    new ByteArrayInputStream("0123456789".getBytes(StandardCharsets.UTF_8)),
                    10, false);
        };

        OxModelDownloader.Result r = OxModelDownloader.downloadWithFallback(
                m, "big", dir, t);

        assertTrue("回退后应成功", r.ok);
        assertEquals("应回退到 small", "small", r.modelId);
        assertTrue("应标记回退", r.fellBack);
        cleanup(dir);
    }

    @Test
    public void downloadFallsBackToLocalModel() throws Exception {
        File dir = tempDir();
        OxModelManifest.Manifest m = OxModelManifest.parse(MANIFEST_JSON);
        // 两个远程都失败，应回退到 local（不需要下载）
        OxModelDownloader.Transport t = (url, fromByte) -> {
            throw new java.io.IOException("全断");
        };
        OxModelDownloader.Result r = OxModelDownloader.downloadWithFallback(
                m, "big", dir, t);
        assertTrue("应回退到本地模型并成功", r.ok);
        assertEquals("应是 local", "local", r.modelId);
        assertEquals("本地模型 0 字节", 0L, r.bytes);
        cleanup(dir);
    }

    @Test
    public void downloadFailsWhenNoFallback() throws Exception {
        File dir = tempDir();
        OxModelManifest.Manifest m = OxModelManifest.parse(MANIFEST_JSON);
        OxModelDownloader.Transport t = (url, fromByte) -> {
            throw new java.io.IOException("全断");
        };
        // 从 local 开始——它不需要下载，直接成功
        OxModelDownloader.Result r = OxModelDownloader.downloadWithFallback(
                m, "local", dir, t);
        assertTrue("本地模型应直接成功", r.ok);
        cleanup(dir);
    }

    // ── 6. 工具方法 ──

    @Test
    public void sha256IsStable() throws Exception {
        File dir = tempDir();
        File f = new File(dir, "a");
        try (FileOutputStream out = new FileOutputStream(f)) {
            out.write("hello".getBytes(StandardCharsets.UTF_8));
        }
        String h1 = OxModelDownloader.sha256(f);
        String h2 = OxModelDownloader.sha256(f);
        assertEquals("两次应一致", h1, h2);
        assertEquals("应是 64 字符十六进制", 64, h1.length());
        assertTrue("应是小写", h1.equals(h1.toLowerCase()));
        cleanup(dir);
    }

    @Test
    public void cleanPartialsRemovesPartFiles() throws Exception {
        File dir = tempDir();
        new File(dir, "a.onnx.part").createNewFile();
        new File(dir, "b.onnx.part").createNewFile();
        new File(dir, "c.onnx").createNewFile();
        int n = OxModelDownloader.cleanPartials(dir);
        assertEquals("应删 2 个", 2, n);
        assertTrue("正式文件应保留", new File(dir, "c.onnx").exists());
        cleanup(dir);
    }

    @Test
    public void isReadyChecksSize() throws Exception {
        File dir = tempDir();
        OxModelManifest.ModelInfo info = model("m1", 20, "");
        assertFalse("没有文件时不该 ready", OxModelDownloader.isReady(dir, info));
        File f = new File(dir, "m1.onnx");
        try (FileOutputStream out = new FileOutputStream(f)) {
            out.write(new byte[20]);
        }
        assertTrue("大小对时应 ready", OxModelDownloader.isReady(dir, info));
        cleanup(dir);
    }

    @Test
    public void localModelAlwaysReady() throws Exception {
        File dir = tempDir();
        OxModelManifest.Manifest m = OxModelManifest.parse(MANIFEST_JSON);
        assertTrue("本地模型应永远 ready",
                OxModelDownloader.isReady(dir, m.get("local")));
        cleanup(dir);
    }

    // ── 7. 日志行 ──

    @Test
    public void resultLogLineIsReadable() {
        OxModelDownloader.Result ok = OxModelDownloader.Result.success(
                "m1", 100L, 250L, true, false);
        String line = ok.toLogLine();
        assertTrue("应含 modelId", line.contains("m1"));
        assertTrue("应含字节数", line.contains("100"));
        assertTrue("应含耗时", line.contains("250"));
        assertTrue("应标 resumed", line.contains("resumed"));

        OxModelDownloader.Result fail = OxModelDownloader.Result.failure(
                "m2", "网络断了", 0L, 10L);
        assertTrue("失败行应含 FAILED", fail.toLogLine().contains("FAILED"));
        assertTrue("失败行应含原因", fail.toLogLine().contains("网络断了"));
    }

    // ── 8. 真实清单文件 ──

    @Test
    public void realManifestFileIsValid() throws Exception {
        // 仓库里的 assets/embedding_models/embedding_models.json 应能解析。
        String json = read("TMessagesProj/src/main/assets/embedding_models/embedding_models.json");
        assertFalse("清单文件应存在", json.isEmpty());
        OxModelManifest.Manifest m = OxModelManifest.parse(json);
        assertNotNull("应能解析真实清单", m);
        assertTrue("应有模型", m.models.size() >= 3);
        assertNotNull("应有默认模型", m.defaultModel());
        assertNotNull("应有本地回退", m.get("ox-lsa-local-1"));
        assertTrue("应记录 ONNX AAR 体积", m.runtime.aarSizeBytes > 0);
        assertTrue("应记录许可证", !m.runtime.license.isEmpty());
    }

    // ── 辅助 ──

    private OxModelManifest.ModelInfo model(String id, long size, String sha) {
        OxModelManifest.ModelInfo info = new OxModelManifest.ModelInfo();
        info.id = id;
        info.dim = 384;
        info.sizeBytes = size;
        info.sha256 = sha;
        info.url = "https://x/" + id + ".onnx";
        return info;
    }

    private OxModelDownloader.Transport fakeTransport(String body) {
        byte[] bytes = body.getBytes(StandardCharsets.UTF_8);
        return (url, fromByte) -> new OxModelDownloader.Stream(
                new ByteArrayInputStream(bytes), bytes.length, false);
    }

    private File tempDir() throws Exception {
        File d = File.createTempFile("oxmodel", "");
        d.delete();
        d.mkdirs();
        return d;
    }

    private void cleanup(File dir) {
        File[] fs = dir.listFiles();
        if (fs != null) for (File f : fs) f.delete();
        dir.delete();
    }

    private String read(String rel) {
        for (String base : new String[]{"", "../", "../../"}) {
            try {
                return new String(java.nio.file.Files.readAllBytes(
                        java.nio.file.Paths.get(base + rel)),
                        java.nio.charset.StandardCharsets.UTF_8);
            } catch (Throwable ignored) {
                // 试下一个 base
            }
        }
        return "";
    }
}
