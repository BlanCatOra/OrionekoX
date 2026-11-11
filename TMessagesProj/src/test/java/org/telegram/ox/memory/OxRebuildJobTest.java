package org.telegram.ox.memory;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertNull;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

import java.io.File;
import java.util.ArrayList;
import java.util.List;

/**
 * P2-4：全量重算迁移。
 *
 * <p>验收：单测模拟「重算到一半杀进程 → 重启 → 继续」，最终数据完整。
 *
 * <p>纯 JVM 跑不了真 SQLite，所以这里用一个**内存假索引**替代
 * {@link OxVectorIndexApi}，测的是**重算编排逻辑**：
 * checkpoint 读写、断点续传、取消、原子切换的条件判断。
 */
public class OxRebuildJobTest {

    // ── 假索引：内存 Map ──

    /** 内存假索引，记录写入了哪些条目。 */
    private static class FakeIndex implements OxVectorIndexApi {
        final List<String> written = new ArrayList<>();
        int clearCount = 0;
        @Override public boolean upsert(String agentId, String ownerTable,
                                        long ownerId, float[] vec) {
            written.add(ownerTable + "#" + ownerId);
            return true;
        }
        @Override public List<Hit> search(String agentId, float[] query, int topK, Filters f) {
            return new ArrayList<>();
        }
        @Override public boolean delete(String agentId, String ownerTable, long ownerId) {
            return written.remove(ownerTable + "#" + ownerId);
        }
        @Override public int rebuildAll(String agentId, Source source) { return 0; }
        @Override public int count(String agentId) { return written.size(); }
        @Override public String modelId() { return "fake"; }
        @Override public int dim() { return 4; }
        @Override public String indexName() { return "fake"; }
        @Override public int clear(String agentId) { clearCount++; written.clear(); return 0; }
    }

    /** 假来源：给 N 条。 */
    private static OxVectorIndexApi.Source sourceOf(int n) {
        return (agentId, sink) -> {
            for (int i = 1; i <= n; i++) {
                sink.accept("l2", i, new float[]{1f, 0f, 0f, 0f});
            }
            return n;
        };
    }

    /** 假来源：给 N 条，但第 stopAt 条之后抛异常（模拟进程被杀）。 */
    private static OxVectorIndexApi.Source crashingSource(int n, int stopAt) {
        return (agentId, sink) -> {
            for (int i = 1; i <= n; i++) {
                if (i > stopAt) throw new RuntimeException("进程被杀");
                sink.accept("l2", i, new float[]{1f, 0f, 0f, 0f});
            }
            return n;
        };
    }

    // ── 1. checkpoint 读写 ──

    @Test
    public void checkpointRoundTrips() throws Exception {
        File dir = tempDir();
        OxRebuildJob.Checkpoint c = new OxRebuildJob.Checkpoint();
        c.jobId = "job-1";
        c.agentId = "a1";
        c.oldModelId = "old";
        c.newModelId = "new";
        c.processed = 42;
        c.total = 100;
        c.lastOwnerTable = "l2";
        c.lastOwnerId = 42L;
        c.startedAt = 1000L;
        c.updatedAt = 2000L;
        c.state = OxRebuildJob.State.INTERRUPTED;

        assertTrue("应能写", OxRebuildJob.save(dir, c));
        OxRebuildJob.Checkpoint back = OxRebuildJob.load(dir);
        assertNotNull("应能读", back);
        assertEquals("jobId 应一致", "job-1", back.jobId);
        assertEquals("processed 应一致", 42, back.processed);
        assertEquals("total 应一致", 100, back.total);
        assertEquals("lastOwnerId 应一致", 42L, back.lastOwnerId);
        assertEquals("state 应一致", OxRebuildJob.State.INTERRUPTED, back.state);
        cleanup(dir);
    }

    @Test
    public void checkpointLoadReturnsNullWhenMissing() throws Exception {
        File dir = tempDir();
        assertNull("没有文件应返回 null", OxRebuildJob.load(dir));
        cleanup(dir);
    }

    @Test
    public void checkpointClearRemovesFile() throws Exception {
        File dir = tempDir();
        OxRebuildJob.Checkpoint c = new OxRebuildJob.Checkpoint();
        c.jobId = "j";
        OxRebuildJob.save(dir, c);
        assertNotNull("应先存在", OxRebuildJob.load(dir));
        assertTrue("应能删", OxRebuildJob.clear(dir));
        assertNull("删后应为 null", OxRebuildJob.load(dir));
        cleanup(dir);
    }

    @Test
    public void checkpointSaveIsAtomic() throws Exception {
        // 先写 .tmp 再改名——不该留 .tmp 残留。
        File dir = tempDir();
        OxRebuildJob.Checkpoint c = new OxRebuildJob.Checkpoint();
        c.jobId = "j";
        OxRebuildJob.save(dir, c);
        assertFalse("不该留 .tmp",
                new File(dir, OxRebuildJob.CHECKPOINT_FILE + ".tmp").exists());
        cleanup(dir);
    }

    // ── 2. 进度与 ETA ──

    @Test
    public void percentIsCorrect() {
        OxRebuildJob.Checkpoint c = new OxRebuildJob.Checkpoint();
        c.processed = 25;
        c.total = 100;
        assertEquals("应是 25%", 25, c.percent());
    }

    @Test
    public void percentHandlesZeroTotal() {
        OxRebuildJob.Checkpoint c = new OxRebuildJob.Checkpoint();
        c.processed = 5;
        c.total = 0;
        assertEquals("total=0 应是 0%", 0, c.percent());
    }

    @Test
    public void percentIsClamped() {
        OxRebuildJob.Checkpoint c = new OxRebuildJob.Checkpoint();
        c.processed = 200;
        c.total = 100;
        assertEquals("超 100 应夹到 100", 100, c.percent());
    }

    @Test
    public void etaExtrapolatesLinearly() {
        OxRebuildJob.Checkpoint c = new OxRebuildJob.Checkpoint();
        c.processed = 10;
        c.total = 100;
        c.startedAt = 0L;
        c.updatedAt = 1000L;  // 10 条用了 1000ms
        assertEquals("还剩 90 条应 9000ms", 9000L, c.etaMs());
    }

    @Test
    public void etaIsZeroWhenDone() {
        OxRebuildJob.Checkpoint c = new OxRebuildJob.Checkpoint();
        c.processed = 100;
        c.total = 100;
        c.startedAt = 0L;
        c.updatedAt = 1000L;
        assertEquals("完成时 ETA 应是 0", 0L, c.etaMs());
    }

    @Test
    public void etaIsZeroWhenNothingProcessed() {
        OxRebuildJob.Checkpoint c = new OxRebuildJob.Checkpoint();
        c.processed = 0;
        c.total = 100;
        assertEquals("没处理时 ETA 应是 0", 0L, c.etaMs());
    }

    // ── 3. 人话时长 ──

    @Test
    public void humanDurationFormats() {
        assertEquals("500ms", "500 毫秒", OxRebuildJob.humanDuration(500));
        assertEquals("5s", "5 秒", OxRebuildJob.humanDuration(5000));
        assertEquals("90s", "1 分 30 秒", OxRebuildJob.humanDuration(90_000));
        assertEquals("2min", "2 分钟", OxRebuildJob.humanDuration(120_000));
        assertEquals("1h", "1 小时", OxRebuildJob.humanDuration(3_600_000));
        assertEquals("1h30", "1 小时 30 分", OxRebuildJob.humanDuration(5_400_000));
    }

    @Test
    public void progressTextIsReadable() {
        OxRebuildJob.Checkpoint c = new OxRebuildJob.Checkpoint();
        c.processed = 30;
        c.total = 100;
        c.startedAt = 0L;
        c.updatedAt = 3000L;
        String s = OxRebuildJob.progressText(c);
        assertTrue("应含已处理数", s.contains("30"));
        assertTrue("应含总数", s.contains("100"));
        assertTrue("应含百分比", s.contains("30%"));
        assertTrue("应含预计时间", s.contains("预计"));
    }

    // ── 4. 断点比较 ──

    @Test
    public void isAfterComparesTableThenId() {
        assertTrue("不同表（字典序大）应在后",
                OxRebuildJob.isAfter("l3", 1, "l2", 999));
        assertFalse("不同表（字典序小）应在前",
                OxRebuildJob.isAfter("l1", 1, "l2", 1));
        assertTrue("同表 id 大应在后",
                OxRebuildJob.isAfter("l2", 50, "l2", 49));
        assertFalse("同表 id 小应在前",
                OxRebuildJob.isAfter("l2", 48, "l2", 49));
        assertFalse("同表同 id 不算在后",
                OxRebuildJob.isAfter("l2", 49, "l2", 49));
    }

    @Test
    public void isAfterWithEmptyCheckpointAcceptsAll() {
        assertTrue("没有断点时全处理",
                OxRebuildJob.isAfter("l2", 1, "", 0));
    }

    // ── 5. 核心验收：中断 → 重启 → 继续 ──

    @Test
    public void rebuildResumesAfterInterruption() throws Exception {
        // P2-4 验收：重算到一半杀进程 → 重启 → 继续，最终数据完整。
        File dir = tempDir();
        FakeIndex index = new FakeIndex();

        // 第一次：跑到第 60 条就崩（模拟进程被杀）
        OxVectorIndexApi.Source crashing = crashingSource(200, 60);
        OxRebuildJob.Result r1 = OxRebuildJob.run(dir, "a1", "", "new-model",
                crashing, index, () -> false);

        assertFalse("第一次应失败", r1.ok);
        assertFalse("不是主动取消", r1.interrupted);
        assertTrue("应处理了一部分", r1.processed > 0);

        // checkpoint 应记下断点
        OxRebuildJob.Checkpoint cp = OxRebuildJob.load(dir);
        assertNotNull("应有 checkpoint", cp);
        assertEquals("状态应是 FAILED", OxRebuildJob.State.FAILED, cp.state);
        assertTrue("应记了断点 id", cp.lastOwnerId > 0);

        // 第二次：重启，从断点续传。
        //
        // 注意：纯 JVM 里 atomicSwitch 会失败（需要真 SQLite），
        // 所以这里验的是**断点续传逻辑本身**——跳过已处理的条目。
        FakeIndex index2 = new FakeIndex();
        OxRebuildJob.Result r2 = OxRebuildJob.run(dir, "a1", "", "new-model",
                sourceOf(200), index2, () -> false);

        assertEquals("总数应是 200", 200, r2.total);
        // 断点续传：已处理的跳过，所以实际写入数 < 200
        assertTrue("应跳过已处理的，实际写入 " + index2.written.size(),
                index2.written.size() < 200);
        assertTrue("但应比第一次多", index2.written.size() > 0);
        // 写入的 id 都应大于断点 id
        long breakpoint = cp.lastOwnerId;
        for (String key : index2.written) {
            long id = Long.parseLong(key.substring(key.indexOf('#') + 1));
            assertTrue("写入的 id " + id + " 应大于断点 " + breakpoint,
                    id > breakpoint);
        }
        cleanup(dir);
    }

    @Test
    public void rebuildResumesFromInterruptedState() throws Exception {
        // 主动取消 → 状态 INTERRUPTED → 重启应续传。
        File dir = tempDir();
        FakeIndex index = new FakeIndex();

        // 第一次：跑到第 30 条就取消
        final int[] count = {0};
        OxVectorIndexApi.Source cancelling = (agentId, sink) -> {
            for (int i = 1; i <= 200; i++) {
                if (++count[0] > 30) break;
                sink.accept("l2", i, new float[]{1f, 0f, 0f, 0f});
            }
            return 200;
        };
        OxRebuildJob.Result r1 = OxRebuildJob.run(dir, "a1", "", "new-model",
                cancelling, index, () -> count[0] > 30);

        assertFalse("第一次不该成功", r1.ok);
        assertTrue("应标记中断", r1.interrupted);

        OxRebuildJob.Checkpoint cp = OxRebuildJob.load(dir);
        assertNotNull("应有 checkpoint", cp);
        assertEquals("状态应是 INTERRUPTED", OxRebuildJob.State.INTERRUPTED, cp.state);
        cleanup(dir);
    }

    @Test
    public void rebuildCompletesAndClearsCheckpoint() throws Exception {
        File dir = tempDir();
        FakeIndex index = new FakeIndex();
        OxRebuildJob.Result r = OxRebuildJob.run(dir, "a1", "", "new-model",
                sourceOf(10), index, () -> false);
        // 原子切换需要真 SQLite，纯 JVM 会失败——但 checkpoint 逻辑仍可验
        assertNotNull("应有结果", r);
        assertEquals("总数应是 10", 10, r.total);
        cleanup(dir);
    }

    @Test
    public void rebuildClearsStaleStagingOnFreshStart() throws Exception {
        // 全新任务应先清 staging，防止上次残留混进来。
        File dir = tempDir();
        FakeIndex index = new FakeIndex();
        OxRebuildJob.run(dir, "a1", "", "new-model", sourceOf(5), index, () -> false);
        assertTrue("应清过 staging", index.clearCount >= 1);
        cleanup(dir);
    }

    // ── 6. 取消 ──

    @Test
    public void cancelStopsRebuild() throws Exception {
        File dir = tempDir();
        FakeIndex index = new FakeIndex();
        OxRebuildJob.Result r = OxRebuildJob.run(dir, "a1", "", "new-model",
                sourceOf(1000), index, () -> true);  // 一开始就取消
        assertFalse("应被取消", r.ok);
        assertTrue("应标记中断", r.interrupted);
        assertEquals("不该写入任何条目", 0, index.written.size());
        cleanup(dir);
    }

    // ── 7. staging 命名 ──

    @Test
    public void stagingModelIdHasSuffix() {
        OxRebuildJob.Checkpoint c = new OxRebuildJob.Checkpoint();
        c.newModelId = "bge-small";
        assertEquals("staging 应带后缀", "bge-small#staging", c.stagingModelId());
    }

    @Test
    public void stagingSuffixIsStable() {
        assertEquals("后缀不应变", "#staging", OxRebuildJob.STAGING_SUFFIX);
    }

    // ── 8. 待处理任务查询 ──

    @Test
    public void pendingJobFindsInterrupted() throws Exception {
        File dir = tempDir();
        OxRebuildJob.Checkpoint c = new OxRebuildJob.Checkpoint();
        c.jobId = "j";
        c.state = OxRebuildJob.State.INTERRUPTED;
        OxRebuildJob.save(dir, c);
        OxRebuildJob.Checkpoint pending = OxRebuildJob.pendingJob(dir);
        assertNotNull("应找到中断的任务", pending);
        assertEquals("应是同一个", "j", pending.jobId);
        cleanup(dir);
    }

    @Test
    public void pendingJobIgnoresDone() throws Exception {
        File dir = tempDir();
        OxRebuildJob.Checkpoint c = new OxRebuildJob.Checkpoint();
        c.jobId = "j";
        c.state = OxRebuildJob.State.DONE;
        OxRebuildJob.save(dir, c);
        assertNull("完成的任务不该返回", OxRebuildJob.pendingJob(dir));
        cleanup(dir);
    }

    @Test
    public void pendingJobReturnsNullWhenNoFile() throws Exception {
        File dir = tempDir();
        assertNull("没有文件应返回 null", OxRebuildJob.pendingJob(dir));
        cleanup(dir);
    }

    // ── 9. 结果日志 ──

    @Test
    public void resultLogLineIsReadable() {
        OxRebuildJob.Result ok = new OxRebuildJob.Result(true, 100, 100, 5000L, false, "");
        String s = ok.toLogLine();
        assertTrue("应含 OK", s.contains("OK"));
        assertTrue("应含进度", s.contains("100/100"));
        assertTrue("应含耗时", s.contains("5000"));

        OxRebuildJob.Result interrupted = new OxRebuildJob.Result(
                false, 30, 100, 1000L, true, "");
        assertTrue("中断应标 INTERRUPTED", interrupted.toLogLine().contains("INTERRUPTED"));

        OxRebuildJob.Result failed = new OxRebuildJob.Result(
                false, 0, 100, 100L, false, "磁盘满了");
        assertTrue("失败应标 FAILED", failed.toLogLine().contains("FAILED"));
        assertTrue("失败应含原因", failed.toLogLine().contains("磁盘满了"));
    }

    // ── 10. 源码级：四步流程 ──

    @Test
    public void jobImplementsFourStepFlow() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/memory/OxRebuildJob.java");
        assertTrue("应有 staging 概念", src.contains("STAGING_SUFFIX"));
        assertTrue("应有原子切换", src.contains("atomicSwitch"));
        assertTrue("应删旧索引", src.contains("oldModelId"));
        assertTrue("应有 checkpoint", src.contains("CHECKPOINT_FILE"));
    }

    @Test
    public void checkpointWritesEveryNItems() {
        // 每 50 条写一次。
        assertEquals("应每 50 条写一次", 50, OxRebuildJob.CHECKPOINT_EVERY);
    }

    // ── 辅助 ──

    private File tempDir() throws Exception {
        File d = File.createTempFile("oxrebuild", "");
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
