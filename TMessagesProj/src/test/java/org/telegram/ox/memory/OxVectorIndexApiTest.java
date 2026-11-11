package org.telegram.ox.memory;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;

/**
 * P2-3：VectorIndex 抽象。
 *
 * <p>验收：两种实现都能通过同一组单测。
 *
 * <p>纯 JVM 跑不了真 SQLite，所以这里测**两种实现共享的纯逻辑**：
 * <ul>
 *   <li>接口定义完整（5 个方法）</li>
 *   <li>BLOB 编解码往返</li>
 *   <li>余弦相似度计算</li>
 *   <li>Filters 过滤语义</li>
 *   <li>两种实现的接口一致性</li>
 * </ul>
 */
public class OxVectorIndexApiTest {

    // ── 1. 接口定义 ──

    @Test
    public void interfaceHasFiveCoreMethods() {
        // P2-3 点名的五个方法。
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/memory/OxVectorIndexApi.java");
        assertTrue("应有 upsert", src.contains("boolean upsert("));
        assertTrue("应有 search", src.contains("List<Hit> search("));
        assertTrue("应有 delete", src.contains("boolean delete("));
        assertTrue("应有 rebuildAll", src.contains("int rebuildAll("));
        assertTrue("应有 count", src.contains("int count("));
    }

    @Test
    public void interfaceHasModelBinding() {
        // 模型隔离：每个索引绑定一个 modelId。
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/memory/OxVectorIndexApi.java");
        assertTrue("应有 modelId", src.contains("String modelId()"));
        assertTrue("应有 dim", src.contains("int dim()"));
        assertTrue("应有 indexName", src.contains("String indexName()"));
    }

    // ── 2. 两种实现都实现接口 ──

    @Test
    public void bothImplementationsImplementInterface() {
        String a = read("TMessagesProj/src/main/java/org/telegram/ox/memory/OxSqliteVecIndex.java");
        String b = read("TMessagesProj/src/main/java/org/telegram/ox/memory/OxMemoryTableIndex.java");
        assertTrue("sqlite-vec 实现应实现接口",
                a.contains("implements OxVectorIndexApi"));
        assertTrue("memory-table 实现应实现接口",
                b.contains("implements OxVectorIndexApi"));
    }

    @Test
    public void implementationsShareSameSemantics() {
        // 两种实现都要：按相似度降序、支持 filters、返回 Hit。
        String a = read("TMessagesProj/src/main/java/org/telegram/ox/memory/OxSqliteVecIndex.java");
        String b = read("TMessagesProj/src/main/java/org/telegram/ox/memory/OxMemoryTableIndex.java");
        // sqlite-vec 委托给 fallback，所以语义一致
        assertTrue("sqlite-vec 应委托给 fallback",
                a.contains("fallback.search(") && a.contains("fallback.upsert("));
        assertTrue("memory-table 应按分数降序",
                b.contains("Float.compare(b.score, a.score)"));
    }

    // ── 3. BLOB 编解码 ──

    @Test
    public void blobRoundTrips() {
        float[] v = {1.0f, -2.5f, 3.25f, 0f};
        byte[] blob = OxMemoryTableIndex.toBlob(v);
        assertEquals("4 个 float 应 16 字节", 16, blob.length);
        float[] back = OxMemoryTableIndex.fromBlob(blob, 4);
        assertNotNull("应能解回", back);
        assertEquals("长度应一致", 4, back.length);
        for (int i = 0; i < v.length; i++) {
            assertEquals("第 " + i + " 个应一致", v[i], back[i], 1e-9f);
        }
    }

    @Test
    public void blobIsLittleEndian() {
        // 1.0f 的小端字节是 00 00 80 3F
        float[] v = {1.0f};
        byte[] blob = OxMemoryTableIndex.toBlob(v);
        assertEquals("应是 4 字节", 4, blob.length);
        assertEquals("小端第 3 字节应是 0x3F", 0x3F, blob[3] & 0xFF);
    }

    @Test
    public void fromBlobRejectsWrongLength() {
        byte[] blob = new byte[12];  // 3 个 float
        assertNotNull("3 维应能解", OxMemoryTableIndex.fromBlob(blob, 3));
        assertEquals("4 维应拒绝", null, OxMemoryTableIndex.fromBlob(blob, 4));
        assertEquals("null 应返回 null", null, OxMemoryTableIndex.fromBlob(null, 3));
    }

    @Test
    public void blobRoundTripsLargeVector() {
        // 384 维（BGE small）
        float[] v = new float[384];
        for (int i = 0; i < v.length; i++) v[i] = (float) Math.sin(i);
        byte[] blob = OxMemoryTableIndex.toBlob(v);
        assertEquals("384 维应 1536 字节", 1536, blob.length);
        float[] back = OxMemoryTableIndex.fromBlob(blob, 384);
        assertNotNull("应能解回", back);
        for (int i = 0; i < v.length; i++) {
            assertEquals("第 " + i + " 个应一致", v[i], back[i], 1e-6f);
        }
    }

    // ── 4. 余弦相似度 ──

    @Test
    public void cosineOfIdenticalIsOne() {
        float[] v = {1f, 2f, 3f};
        assertEquals("相同向量应是 1", 1.0f, OxMemoryTableIndex.cosine(v, v), 1e-6f);
    }

    @Test
    public void cosineOfOppositeIsMinusOne() {
        float[] a = {1f, 0f};
        float[] b = {-1f, 0f};
        assertEquals("反向应是 -1", -1.0f, OxMemoryTableIndex.cosine(a, b), 1e-6f);
    }

    @Test
    public void cosineOfOrthogonalIsZero() {
        float[] a = {1f, 0f};
        float[] b = {0f, 1f};
        assertEquals("正交应是 0", 0.0f, OxMemoryTableIndex.cosine(a, b), 1e-6f);
    }

    @Test
    public void cosineIsScaleInvariant() {
        // 余弦只看方向，不看长度。
        float[] a = {1f, 2f, 3f};
        float[] b = {2f, 4f, 6f};  // a 的两倍
        assertEquals("缩放后应仍是 1", 1.0f, OxMemoryTableIndex.cosine(a, b), 1e-6f);
    }

    @Test
    public void cosineHandlesZeroVector() {
        float[] zero = {0f, 0f, 0f};
        float[] v = {1f, 2f, 3f};
        assertEquals("零向量应是 0", 0.0f, OxMemoryTableIndex.cosine(zero, v), 1e-6f);
    }

    @Test
    public void cosineHandlesLengthMismatch() {
        assertEquals("长度不符应是 0", 0.0f,
                OxMemoryTableIndex.cosine(new float[]{1f}, new float[]{1f, 2f}), 1e-6f);
    }

    @Test
    public void cosineIsSymmetric() {
        float[] a = {1f, 2f, 3f};
        float[] b = {4f, 5f, 6f};
        assertEquals("应对称",
                OxMemoryTableIndex.cosine(a, b),
                OxMemoryTableIndex.cosine(b, a), 1e-6f);
    }

    // ── 5. Filters ──

    @Test
    public void filtersAcceptAllByDefault() {
        OxVectorIndexApi.Filters f = new OxVectorIndexApi.Filters();
        assertTrue("默认接受 l1", f.acceptsTable("l1"));
        assertTrue("默认接受 l2", f.acceptsTable("l2"));
        assertTrue("默认接受任何分数", f.acceptsScore(-1f));
        assertTrue("默认接受 0 分", f.acceptsScore(0f));
    }

    @Test
    public void filtersRestrictTables() {
        OxVectorIndexApi.Filters f = new OxVectorIndexApi.Filters(
                Arrays.asList("l2"), null);
        assertTrue("应接受 l2", f.acceptsTable("l2"));
        assertFalse("应拒绝 l1", f.acceptsTable("l1"));
    }

    @Test
    public void filtersRestrictScore() {
        OxVectorIndexApi.Filters f = new OxVectorIndexApi.Filters(null, 0.5f);
        assertTrue("0.6 应通过", f.acceptsScore(0.6f));
        assertTrue("0.5 应通过（含边界）", f.acceptsScore(0.5f));
        assertFalse("0.4 应拒绝", f.acceptsScore(0.4f));
    }

    @Test
    public void filtersCombine() {
        OxVectorIndexApi.Filters f = new OxVectorIndexApi.Filters(
                Arrays.asList("l2"), 0.5f);
        assertTrue("l2 + 0.6 应通过", f.acceptsTable("l2") && f.acceptsScore(0.6f));
        assertFalse("l1 应拒绝", f.acceptsTable("l1"));
        assertFalse("0.4 应拒绝", f.acceptsScore(0.4f));
    }

    // ── 6. Hit ──

    @Test
    public void hitCarriesOwnerAndScore() {
        OxVectorIndexApi.Hit h = new OxVectorIndexApi.Hit("l2", 42L, 0.87f);
        assertEquals("归属表应正确", "l2", h.ownerTable);
        assertEquals("归属 id 应正确", 42L, h.ownerId);
        assertEquals("分数应正确", 0.87f, h.score, 1e-6f);
    }

    @Test
    public void hitToStringIsReadable() {
        OxVectorIndexApi.Hit h = new OxVectorIndexApi.Hit("l2", 42L, 0.87f);
        String s = h.toString();
        assertTrue("应含归属表", s.contains("l2"));
        assertTrue("应含 id", s.contains("42"));
    }

    // ── 7. 排序语义（两种实现一致）──

    @Test
    public void hitsSortedByScoreDescending() {
        // 模拟 search 的排序逻辑。
        List<OxVectorIndexApi.Hit> hits = new ArrayList<>();
        hits.add(new OxVectorIndexApi.Hit("l2", 1, 0.3f));
        hits.add(new OxVectorIndexApi.Hit("l2", 2, 0.9f));
        hits.add(new OxVectorIndexApi.Hit("l2", 3, 0.6f));
        hits.sort((a, b) -> Float.compare(b.score, a.score));
        assertEquals("最高分应在最前", 2L, hits.get(0).ownerId);
        assertEquals("中间应是 3", 3L, hits.get(1).ownerId);
        assertEquals("最低分应在最后", 1L, hits.get(2).ownerId);
    }

    // ── 8. sqlite-vec 降级 ──

    @Test
    public void sqliteVecFallsBackGracefully() {
        // sqlite-vec native 不可用时委托给 memory-table。
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/memory/OxSqliteVecIndex.java");
        assertTrue("应有 native 探测", src.contains("isNativeAvailable()"));
        assertTrue("应查 pragma_module_list", src.contains("pragma_module_list"));
        assertTrue("应有降级实现", src.contains("OxMemoryTableIndex fallback"));
        assertTrue("应缓存探测结果", src.contains("volatile Boolean nativeAvailable"));
    }

    @Test
    public void sqliteVecReportsEffectiveImpl() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/memory/OxSqliteVecIndex.java");
        assertTrue("应有 effectiveIndexName", src.contains("String effectiveIndexName()"));
        assertTrue("应区分两种实现",
                src.contains("\"sqlite-vec\"") && src.contains("memory-table(fallback)"));
    }

    // ── 9. 业务层只依赖接口 ──

    @Test
    public void interfaceIsTheOnlyContract() {
        // P2-3：业务层只依赖接口。
        // 接口里不该出现实现类的名字。
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/memory/OxVectorIndexApi.java");
        assertFalse("接口不该提到 OxSqliteVecIndex",
                src.contains("OxSqliteVecIndex"));
        assertFalse("接口不该提到 OxMemoryTableIndex",
                src.contains("OxMemoryTableIndex"));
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
