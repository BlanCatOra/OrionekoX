package org.telegram.ox.memory;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

/**
 * P1-2：MemoryStore 接口化。
 *
 * <p>验收：调用方不直接依赖 {@code OxMemoryStore.}。
 */
public class OxMemoryStoreApiTest {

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

    // ── 1. 接口定义 ──

    @Test
    public void interfaceHasFourCoreMethods() {
        // P1-2 点名四个核心方法。
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/memory/OxMemoryStoreApi.java");
        assertTrue("应有 append", src.contains("long append("));
        assertTrue("应有 readBySession", src.contains("List<Turn> readBySession("));
        assertTrue("应有 readByTurn", src.contains("List<Turn> readByTurn("));
        assertTrue("应有 search", src.contains("String search("));
    }

    @Test
    public void interfaceHasModeConstants() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/memory/OxMemoryStoreApi.java");
        assertTrue("应有 MODE_OFF", src.contains("MODE_OFF"));
        assertTrue("应有 MODE_NORMAL", src.contains("MODE_NORMAL"));
        assertTrue("应有 MODE_VECTOR", src.contains("MODE_VECTOR"));
        assertTrue("应有 MODE_SEMANTIC", src.contains("MODE_SEMANTIC"));
    }

    @Test
    public void interfaceHasTurnDataClass() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/memory/OxMemoryStoreApi.java");
        assertTrue("应有 Turn 类", src.contains("final class Turn"));
        assertTrue("Turn 应有 toJson", src.contains("JSONObject toJson()"));
    }

    // ── 2. 实现类 ──

    @Test
    public void implIsSingleton() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/memory/OxMemoryStoreImpl.java");
        assertTrue("应是单例", src.contains("static OxMemoryStoreImpl get()"));
        assertTrue("应有 volatile INSTANCE", src.contains("volatile OxMemoryStoreImpl INSTANCE"));
    }

    @Test
    public void implImplementsInterface() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/memory/OxMemoryStoreImpl.java");
        assertTrue("应实现接口", src.contains("implements OxMemoryStoreApi"));
    }

    @Test
    public void appendIsInsertOnly() {
        // P1-2：append 只做 INSERT，不 UPDATE 不 DELETE。
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/memory/OxMemoryStoreImpl.java");
        int at = src.indexOf("public long append(");
        assertTrue("应有 append", at > 0);
        String body = src.substring(at, Math.min(at + 1200, src.length()));
        assertTrue("应用 insert", body.contains("d.insert(\"ox_turns\""));
        assertFalse("不该 update", body.contains("d.update("));
        assertFalse("不该 delete", body.contains("d.delete("));
    }

    @Test
    public void readBySessionQueriesTurns() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/memory/OxMemoryStoreImpl.java");
        int at = src.indexOf("public List<Turn> readBySession(");
        String body = src.substring(at, Math.min(at + 500, src.length()));
        assertTrue("应查 session_id", body.contains("session_id=?"));
        assertTrue("应带 agent_id", body.contains("agent_id=?"));
    }

    @Test
    public void readByTurnQueriesTurns() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/memory/OxMemoryStoreImpl.java");
        int at = src.indexOf("public List<Turn> readByTurn(");
        String body = src.substring(at, Math.min(at + 400, src.length()));
        assertTrue("应查 turn_id", body.contains("turn_id=?"));
    }

    // ── 3. 验收：调用方不直接依赖 OxMemoryStore. ──

    @Test
    public void callersDoNotDependOnStoreDirectly() {
        // P1-2 核心验收。
        String[] files = {
                "TMessagesProj/src/main/java/org/telegram/ox/OxBuiltinTools.java",
                "TMessagesProj/src/main/java/org/telegram/ox/OxContextCompactor.java",
                "TMessagesProj/src/main/java/org/telegram/ox/OxEmbeddingProvider.java",
                "TMessagesProj/src/main/java/org/telegram/ox/OxMemoryBridge.java",
                "TMessagesProj/src/main/java/org/telegram/ox/OxMemoryContext.java",
                "TMessagesProj/src/main/java/org/telegram/ox/OxMemoryDistiller.java",
                "TMessagesProj/src/main/java/org/telegram/ox/OxMemoryOntology.java",
                "TMessagesProj/src/main/java/org/telegram/ox/OxRuntime.java",
                "TMessagesProj/src/main/java/org/telegram/ox/ui/agents/OxAgentsActivity.java",
                "TMessagesProj/src/main/java/org/telegram/ox/ui/settings/OxSettingsSubActivity.java",
        };
        for (String f : files) {
            String src = read(f);
            String name = f.substring(f.lastIndexOf('/') + 1);
            assertFalse(name + " 不该有 OxMemoryStore. 方法调用",
                    src.matches("(?s).*OxMemoryStore\\.[a-z][A-Za-z]*\\(.*"));
        }
    }

    @Test
    public void callersUseImplGet() {
        // 调用方应走 OxMemoryStoreImpl.get()。
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/OxBuiltinTools.java");
        assertTrue("应走 OxMemoryStoreImpl.get()",
                src.contains("OxMemoryStoreImpl.get()"));
    }

    @Test
    public void modeConstantsComeFromInterface() {
        // 常量应走接口，不走实现。
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/OxBuiltinTools.java");
        assertTrue("应用 OxMemoryStoreApi.MODE_",
                src.contains("OxMemoryStoreApi.MODE_"));
    }

    // ── 4. 兼容性 ──

    @Test
    public void storeStillWorksForInternalUse() {
        // OxMemoryStore 本身保留——实现类委托给它。
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/memory/OxMemoryStoreImpl.java");
        assertTrue("实现类应委托给 OxMemoryStore",
                src.contains("OxMemoryStore.recall(")
                        || src.contains("OxMemoryStore.rememberFact("));
    }

    @Test
    public void databaseIsPublicNow() {
        // P1-2：database() 改 public 让 memory 包能访问。
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/OxMemoryStore.java");
        assertTrue("database() 应是 public",
                src.contains("public static SQLiteDatabase database()"));
    }

    @Test
    public void tokenizeIsPublicNow() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/OxMemoryStore.java");
        assertTrue("tokenize 应是 public",
                src.contains("public static List<String> tokenize("));
    }
}
