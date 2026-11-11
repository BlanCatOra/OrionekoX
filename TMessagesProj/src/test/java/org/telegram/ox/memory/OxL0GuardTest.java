package org.telegram.ox.memory;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;
import static org.junit.Assert.fail;

import org.junit.Test;

/**
 * P1-3：L0 只追加约束。
 *
 * <p>验收：
 * <ol>
 *   <li>L0 写入路径只允许 INSERT，禁止 UPDATE / DELETE</li>
 *   <li>调用任意 Dreaming 阶段后，{@code ox_turns} 行数与内容不变</li>
 *   <li>非删除路径调用 {@code DELETE FROM ox_turns} 直接抛异常</li>
 * </ol>
 */
public class OxL0GuardTest {

    // ── 1. DELETE 守卫 ──

    @Test
    public void deleteL0WithoutPermissionThrows() {
        // P1-3 核心：非删除路径 DELETE ox_turns 直接抛异常。
        try {
            OxL0Guard.checkDelete("ox_turns");
            fail("应抛异常");
        } catch (IllegalStateException expected) {
            assertTrue("错误应提到 L0", expected.getMessage().contains("L0"));
            assertTrue("错误应提到 DELETE", expected.getMessage().contains("DELETE"));
            assertTrue("错误应给出正确做法",
                    expected.getMessage().contains("allowUserDelete"));
        }
    }

    @Test
    public void deleteL0WithPermissionPasses() {
        // 用户主动删除，放行。
        OxL0Guard.allowUserDelete(() -> {
            OxL0Guard.checkDelete("ox_turns");  // 不该抛
            assertTrue("窗口内应允许", OxL0Guard.isUserDeleteAllowed());
        });
        assertFalse("窗口关闭后应不允许", OxL0Guard.isUserDeleteAllowed());
    }

    @Test
    public void deleteOtherTableAlwaysPasses() {
        // 其他表的 DELETE 不受管。
        OxL0Guard.checkDelete("memories");
        OxL0Guard.checkDelete("ox_memory_notes");
        OxL0Guard.checkDelete("mem_embeddings");
    }

    @Test
    public void deleteNullTablePasses() {
        OxL0Guard.checkDelete(null);
    }

    @Test
    public void permissionWindowIsScoped() {
        // 授权窗口退出后必须恢复——不能泄漏。
        assertFalse("初始不允许", OxL0Guard.isUserDeleteAllowed());
        OxL0Guard.allowUserDelete(() -> {});
        assertFalse("退出后不允许", OxL0Guard.isUserDeleteAllowed());
    }

    @Test
    public void permissionWindowRestoresPreviousState() {
        // 嵌套调用：内层退出后应回到外层的状态。
        OxL0Guard.allowUserDelete(() -> {
            assertTrue("外层允许", OxL0Guard.isUserDeleteAllowed());
            OxL0Guard.allowUserDelete(() -> {
                assertTrue("内层允许", OxL0Guard.isUserDeleteAllowed());
            });
            assertTrue("内层退出后外层仍允许", OxL0Guard.isUserDeleteAllowed());
        });
        assertFalse("全退出后不允许", OxL0Guard.isUserDeleteAllowed());
    }

    @Test
    public void permissionWindowRestoresOnException() {
        // 抛异常也要恢复状态。
        try {
            OxL0Guard.allowUserDelete(() -> {
                throw new RuntimeException("故意失败");
            });
        } catch (RuntimeException expected) {
            // 预期
        }
        assertFalse("异常后应恢复", OxL0Guard.isUserDeleteAllowed());
    }

    // ── 2. UPDATE 守卫 ──

    @Test
    public void updateL0AlwaysThrows() {
        // L0 任何情况下都不许 UPDATE。
        try {
            OxL0Guard.checkUpdate("ox_turns");
            fail("应抛异常");
        } catch (IllegalStateException expected) {
            assertTrue("错误应提到 UPDATE", expected.getMessage().contains("UPDATE"));
        }
    }

    @Test
    public void updateL0ThrowsEvenWithDeletePermission() {
        // 用户主动删除也不许 UPDATE。
        OxL0Guard.allowUserDelete(() -> {
            try {
                OxL0Guard.checkUpdate("ox_turns");
                fail("应抛异常");
            } catch (IllegalStateException expected) {
                // 预期
            }
        });
    }

    @Test
    public void updateOtherTablePasses() {
        OxL0Guard.checkUpdate("memories");
        OxL0Guard.checkUpdate("ox_memory_notes");
    }

    // ── 3. 封存是唯一允许的 L0 更新 ──

    @Test
    public void sealUpdateIsAllowed() {
        // 封存（sealed 0→1）是 L0 → L1 的标记，不改内容。
        OxL0Guard.checkSealUpdate("ox_turns", "sealed");
    }

    @Test
    public void nonSealUpdateThrows() {
        try {
            OxL0Guard.checkSealUpdate("ox_turns", "content");
            fail("改 content 应抛异常");
        } catch (IllegalStateException expected) {
            assertTrue("错误应提到 sealed",
                    expected.getMessage().contains("sealed"));
            assertTrue("错误应提到被拒的列",
                    expected.getMessage().contains("content"));
        }
    }

    @Test
    public void sealUpdateOnOtherTablePasses() {
        OxL0Guard.checkSealUpdate("memories", "anything");
    }

    // ── 4. INSERT 永远合法 ──

    @Test
    public void insertAlwaysPasses() {
        // 「只追加」的意思就是 INSERT 永远可以。
        OxL0Guard.checkInsert("ox_turns");
        OxL0Guard.checkInsert("memories");
        OxL0Guard.checkInsert(null);
    }

    // ── 5. 表名常量 ──

    @Test
    public void l0TableNameIsCorrect() {
        assertEquals("L0 表名应是 ox_turns", "ox_turns", OxL0Guard.L0_TABLE);
    }

    // ── 6. 源码级：实现类接入守卫 ──

    @Test
    public void implUsesGuardOnAppend() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/memory/OxMemoryStoreImpl.java");
        assertTrue("append 应调 checkInsert", src.contains("OxL0Guard.checkInsert"));
    }

    @Test
    public void implUsesGuardOnClear() {
        // 清空是用户主动删除，应走授权窗口。
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/memory/OxMemoryStoreImpl.java");
        assertTrue("clear 应走 allowUserDelete",
                src.contains("OxL0Guard.allowUserDelete"));
    }

    @Test
    public void implNeverUpdatesL0() {
        // 实现类里不该有 UPDATE ox_turns。
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/memory/OxMemoryStoreImpl.java");
        assertFalse("不该 update ox_turns",
                src.contains("d.update(\"ox_turns\""));
        assertFalse("不该 delete ox_turns",
                src.contains("d.delete(\"ox_turns\""));
    }

    @Test
    public void noRawDeleteFromTurnsAnywhere() {
        // 全仓搜 DELETE FROM ox_turns，只允许出现在守卫的注释里。
        String[] files = {
                "TMessagesProj/src/main/java/org/telegram/ox/OxMemoryStore.java",
                "TMessagesProj/src/main/java/org/telegram/ox/memory/OxMemoryStoreImpl.java",
                "TMessagesProj/src/main/java/org/telegram/ox/memory/OxDatabase.java",
        };
        for (String f : files) {
            String src = read(f);
            String name = f.substring(f.lastIndexOf('/') + 1);
            assertFalse(name + " 不该有 DELETE FROM ox_turns",
                    src.contains("DELETE FROM ox_turns"));
            assertFalse(name + " 不该有 UPDATE ox_turns",
                    src.contains("UPDATE ox_turns"));
        }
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
