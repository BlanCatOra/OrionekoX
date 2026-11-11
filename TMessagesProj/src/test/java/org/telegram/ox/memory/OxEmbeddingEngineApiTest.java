package org.telegram.ox.memory;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertNull;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

/**
 * P2-1：EmbeddingEngine 接口。
 *
 * <p>验收：接口定义完整，现有实现能编译。
 */
public class OxEmbeddingEngineApiTest {

    // ── 1. 接口定义 ──

    @Test
    public void interfaceHasRequiredMethods() {
        // P2-1 点名的四个方法。
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/memory/OxEmbeddingEngineApi.java");
        assertTrue("应有 embed(text) -> float[]",
                src.contains("float[] embed(@NonNull String text)"));
        assertTrue("应有 modelId()", src.contains("String modelId()"));
        assertTrue("应有 dim()", src.contains("int dim()"));
        assertTrue("应有 cancel()", src.contains("void cancel()"));
    }

    @Test
    public void interfaceHasCancelState() {
        // 长任务（全量重算）要检查取消状态。
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/memory/OxEmbeddingEngineApi.java");
        assertTrue("应有 isCancelled", src.contains("boolean isCancelled()"));
        assertTrue("应有 resetCancel", src.contains("void resetCancel()"));
    }

    @Test
    public void interfaceHasAvailability() {
        // ONNX 没下载完时返回 false，调用方回退。
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/memory/OxEmbeddingEngineApi.java");
        assertTrue("应有 available", src.contains("boolean available()"));
        assertTrue("应有 displayName", src.contains("String displayName()"));
    }

    // ── 2. LSA 实现 ──

    @Test
    public void lsaEngineImplementsInterface() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/memory/OxLsaEmbeddingEngine.java");
        assertTrue("应实现接口", src.contains("implements OxEmbeddingEngineApi"));
    }

    @Test
    public void lsaModelIdMatchesProvider() {
        assertEquals("modelId 应与 OxEmbeddingProvider.MODEL 一致",
                "ox-lsa-local-1", OxLsaEmbeddingEngine.MODEL_ID);
    }

    @Test
    public void lsaDimIs48() {
        assertEquals("LSA 维度应是 48", 48, OxLsaEmbeddingEngine.DIM);
    }

    @Test
    public void lsaAlwaysAvailable() {
        // LSA 是纯本地计算，永远可用。
        OxLsaEmbeddingEngine e = new OxLsaEmbeddingEngine("agent1");
        assertTrue("LSA 应永远可用", e.available());
    }

    @Test
    public void lsaCancelWorks() {
        OxLsaEmbeddingEngine e = new OxLsaEmbeddingEngine("agent1");
        assertFalse("初始未取消", e.isCancelled());
        e.cancel();
        assertTrue("取消后应标记", e.isCancelled());
        e.resetCancel();
        assertFalse("重置后应恢复", e.isCancelled());
    }

    @Test
    public void lsaEmbedReturnsNullWhenCancelled() {
        OxLsaEmbeddingEngine e = new OxLsaEmbeddingEngine("agent1");
        e.cancel();
        assertNull("取消后不该编码", e.embed("test"));
    }

    @Test
    public void lsaDisplayNameIsReadable() {
        OxLsaEmbeddingEngine e = new OxLsaEmbeddingEngine("agent1");
        String name = e.displayName();
        assertNotNull("应有显示名", name);
        assertFalse("显示名不该为空", name.isEmpty());
        assertTrue("应提到 LSA", name.contains("LSA"));
    }

    // ── 3. 注册表 ──

    @Test
    public void registryRegisterAndGet() {
        OxEmbeddingRegistry.clear();
        OxLsaEmbeddingEngine e = new OxLsaEmbeddingEngine("a");
        OxEmbeddingRegistry.register(e);

        assertEquals("应注册 1 个", 1, OxEmbeddingRegistry.modelIds().size());
        assertNotNull("应能取到", OxEmbeddingRegistry.get("ox-lsa-local-1"));
        OxEmbeddingRegistry.clear();
    }

    @Test
    public void registryUnregister() {
        OxEmbeddingRegistry.clear();
        OxEmbeddingRegistry.register(new OxLsaEmbeddingEngine("a"));
        OxEmbeddingRegistry.unregister("ox-lsa-local-1");
        assertEquals("应清空", 0, OxEmbeddingRegistry.modelIds().size());
        assertNull("应取不到", OxEmbeddingRegistry.get("ox-lsa-local-1"));
    }

    @Test
    public void registryPickFallsBack() {
        OxEmbeddingRegistry.clear();
        OxEmbeddingRegistry.register(new OxLsaEmbeddingEngine("a"));
        // 指定一个不存在的模型，应回退到 LSA
        OxEmbeddingEngineApi picked = OxEmbeddingRegistry.pick("a", "nonexistent-model");
        assertNotNull("应回退到可用引擎", picked);
        assertEquals("应回退到 LSA", "ox-lsa-local-1", picked.modelId());
        OxEmbeddingRegistry.clear();
    }

    @Test
    public void registryRemembersActive() {
        OxEmbeddingRegistry.clear();
        OxEmbeddingRegistry.register(new OxLsaEmbeddingEngine("a"));
        OxEmbeddingRegistry.pick("a", null);
        assertEquals("应记住 active", "ox-lsa-local-1",
                OxEmbeddingRegistry.activeModelId("a"));
        OxEmbeddingRegistry.clear();
    }

    // ── 4. 禁止混存 ──

    @Test
    public void emptyIndexAcceptsAnyModel() {
        // 空索引第一次写入，任何模型都行。
        assertNull("空索引应接受任何模型",
                OxEmbeddingRegistry.checkModelMatch(null, "model-a"));
        assertNull("空串索引也应接受",
                OxEmbeddingRegistry.checkModelMatch("", "model-a"));
    }

    @Test
    public void sameModelPasses() {
        assertNull("同模型应通过",
                OxEmbeddingRegistry.checkModelMatch("model-a", "model-a"));
    }

    @Test
    public void differentModelRejected() {
        // P2-1 核心：禁止混存。
        String err = OxEmbeddingRegistry.checkModelMatch("model-a", "model-b");
        assertNotNull("不同模型应拒绝", err);
        assertTrue("错误应提到禁止混存", err.contains("禁止混存"));
        assertTrue("错误应提到旧模型", err.contains("model-a"));
        assertTrue("错误应提到新模型", err.contains("model-b"));
        assertTrue("错误应提到全量重算", err.contains("全量重算"));
    }

    @Test
    public void nullVectorModelRejected() {
        String err = OxEmbeddingRegistry.checkModelMatch("model-a", null);
        assertNotNull("空 modelId 应拒绝", err);
        assertTrue("错误应提到 modelId", err.contains("modelId"));
    }

    @Test
    public void canMixReflectsCheck() {
        assertTrue("同模型可混", OxEmbeddingRegistry.canMix("a", "a"));
        assertFalse("不同模型不可混", OxEmbeddingRegistry.canMix("a", "b"));
        assertTrue("空索引可混", OxEmbeddingRegistry.canMix(null, "a"));
    }

    // ── 5. 换模型需要重算 ──

    @Test
    public void needsRebuildOnModelChange() {
        assertTrue("换模型需要重算",
                OxEmbeddingRegistry.needsRebuild("model-a", "model-b"));
        assertFalse("同模型不需要",
                OxEmbeddingRegistry.needsRebuild("model-a", "model-a"));
        assertFalse("旧模型为空不需要",
                OxEmbeddingRegistry.needsRebuild(null, "model-b"));
        assertFalse("新模型为空不需要",
                OxEmbeddingRegistry.needsRebuild("model-a", null));
        assertFalse("都空不需要",
                OxEmbeddingRegistry.needsRebuild(null, null));
    }

    // ── 6. 源码级：模型版本字段 ──

    @Test
    public void modelIdIsDocumentedAsImmutable() {
        // P2-1：加模型版本字段，禁止混存不同模型的向量。
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/memory/OxEmbeddingEngineApi.java");
        assertTrue("应说明 modelId 稳定不可变",
                src.contains("稳定") && src.contains("不可变"));
        assertTrue("应说明禁止混存",
                src.contains("禁止混存"));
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
