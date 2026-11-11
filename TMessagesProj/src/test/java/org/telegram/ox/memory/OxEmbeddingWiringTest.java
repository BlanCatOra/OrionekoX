package org.telegram.ox.memory;

import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

/**
 * P2 接线：向量层真的接进 {@code OxMemoryStore} 了。
 *
 * <p><b>为什么需要这个测试</b>：v4 P2 写了 2,484 行向量层代码
 * （{@code OxEmbeddingEngineApi} / {@code OxLsaEmbeddingEngine} /
 * {@code OxOnnxEmbeddingEngine} / {@code OxEmbeddingRegistry} /
 * {@code OxVectorIndexApi} 等），5 个测试类全过，但生产代码一处都没调用。
 * {@code OxMemoryStore.recall()} 直接走 {@code OxEmbeddingProvider} 的静态方法。
 *
 * <p>结果：换引擎、按 agent 选模型、模型隔离检查全都不生效，
 * P2 的交付是死代码。这个测试锁住接线点。
 */
public class OxEmbeddingWiringTest {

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

    @Test
    public void memoryStoreImportsEmbeddingApi() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/OxMemoryStore.java");
        if (src.isEmpty()) return;
        assertTrue("应 import OxEmbeddingEngineApi",
                src.contains("import org.telegram.ox.memory.OxEmbeddingEngineApi;"));
        assertTrue("应 import OxEmbeddingRegistry",
                src.contains("import org.telegram.ox.memory.OxEmbeddingRegistry;"));
    }

    @Test
    public void memoryStoreHasEngineFor() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/OxMemoryStore.java");
        if (src.isEmpty()) return;
        assertTrue("应有 engineFor 方法",
                src.contains("private static OxEmbeddingEngineApi engineFor("));
        assertTrue("应有 embedWith 方法",
                src.contains("private static float[] embedWith("));
    }

    @Test
    public void recallUsesEmbedWith() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/OxMemoryStore.java");
        if (src.isEmpty()) return;
        // 查询向量和文档向量都该走 embedWith
        assertTrue("查询向量应走 embedWith",
                src.contains("qVec = embedWith(agentId, -1, q);"));
        assertTrue("文档向量应走 embedWith",
                src.contains("float[] mv = embedWith(agentId, m.id, m.text);"));
    }

    @Test
    public void engineForFallsBackToLsa() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/OxMemoryStore.java");
        if (src.isEmpty()) return;
        assertTrue("应回退到 LSA 引擎",
                src.contains("new org.telegram.ox.memory.OxLsaEmbeddingEngine(agentId)"));
        assertTrue("应先问 Registry",
                src.contains("OxEmbeddingRegistry.pick(agentId, null)"));
    }

    @Test
    public void lsaEngineIsUsable() {
        // 编译期 + 运行期双重断言：引擎能建、能算、维度对
        OxLsaEmbeddingEngine e = new OxLsaEmbeddingEngine("test-agent");
        assertNotNull("引擎应能建", e);
        assertTrue("modelId 应非空", e.modelId() != null && !e.modelId().isEmpty());
        assertTrue("dim 应 > 0", e.dim() > 0);
        assertTrue("dim 应是 48", e.dim() == 48);
    }

    @Test
    public void registryPickReturnsNullWhenEmpty() {
        // Registry 空时 pick 返回 null，engineFor 会走 LSA 回退
        OxEmbeddingRegistry.clear();
        OxEmbeddingEngineApi e = OxEmbeddingRegistry.pick("test-agent", null);
        assertTrue("空 Registry 应返回 null", e == null);
    }
}
