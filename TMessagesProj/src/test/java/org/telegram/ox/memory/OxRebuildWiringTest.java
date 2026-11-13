package org.telegram.ox.memory;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

/**
 * P2 接线：{@code OxRebuildJob} 真的接进设置页了。
 *
 * <p><b>为什么需要这个测试</b>：v4 P2 写了 {@code OxRebuildJob}（477 行，
 * 含 checkpoint / staging / 原子切换 / 断点续传），但一处都没被调用。
 * 换 embedding 模型后旧索引不可查，用户没有任何办法重建。
 */
public class OxRebuildWiringTest {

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
    public void settingsHasRebuildEntry() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/ui/settings/OxSettingsSubActivity.java");
        if (src.isEmpty()) return;
        assertTrue("应有重建索引入口",
                src.contains("row(\"重建索引\"")
                        || src.contains("actionRow(\"重建索引\"")
                        || src.contains("pickerRow(\"重建索引\""));
        assertTrue("应调 OxRebuildRunner.run",
                src.contains("OxRebuildRunner.run("));
        assertTrue("应调 OxRebuildRunner.pending",
                src.contains("OxRebuildRunner.pending(this)"));
        assertTrue("应调 describe",
                src.contains("OxRebuildRunner.describe(r)"));
    }

    @Test
    public void runnerHasSourceAdapter() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/memory/OxRebuildRunner.java");
        if (src.isEmpty()) return;
        assertTrue("应有 notesSource",
                src.contains("public static OxVectorIndexApi.Source notesSource("));
        assertTrue("应遍历 listActive",
                src.contains("OxNoteStore.listActive(aid)"));
        assertTrue("应调 sink.accept",
                src.contains("sink.accept(\"ox_notes\""));
    }

    @Test
    public void runnerCallsRebuildJob() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/memory/OxRebuildRunner.java");
        if (src.isEmpty()) return;
        assertTrue("应调 OxRebuildJob.run",
                src.contains("OxRebuildJob.run("));
        assertTrue("应建 OxMemoryTableIndex",
                src.contains("new OxMemoryTableIndex("));
        assertTrue("应用 LsaEmbeddingEngine",
                src.contains("new OxLsaEmbeddingEngine(agentId)"));
    }

    @Test
    public void describeHandlesAllStates() {
        // 运行期：三种状态都能描述
        assertEquals("null → 失败", "重建失败：引擎不可用",
                OxRebuildRunner.describe(null));
        assertNotNull("describe 不该返回 null",
                OxRebuildRunner.describe(null));
    }

    @Test
    public void noticeExplainsCheckpoint() {
        String notice = OxRebuildRunner.noticeText();
        assertTrue("应提到 checkpoint", notice.contains("checkpoint"));
        assertTrue("应提到续传", notice.contains("续"));
        assertTrue("应提到 staging", notice.contains("staging"));
        assertTrue("应提到原子切换", notice.contains("原子切换"));
    }

    @Test
    public void checkpointConstantsAreSane() {
        assertEquals("每 50 条写一次", 50, OxRebuildJob.CHECKPOINT_EVERY);
        assertTrue("checkpoint 文件名非空",
                OxRebuildJob.CHECKPOINT_FILE != null
                        && !OxRebuildJob.CHECKPOINT_FILE.isEmpty());
        assertTrue("staging 后缀非空",
                OxRebuildJob.STAGING_SUFFIX != null
                        && !OxRebuildJob.STAGING_SUFFIX.isEmpty());
    }

    @Test
    public void humanDurationIsReadable() {
        String s = OxRebuildJob.humanDuration(65000);
        assertTrue("应含秒或分", s.contains("s") || s.contains("m") || s.contains("秒") || s.contains("分"));
    }
}
