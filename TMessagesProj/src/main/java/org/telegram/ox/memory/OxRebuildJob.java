package org.telegram.ox.memory;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.json.JSONObject;

import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.List;

/**
 * P2-4：全量重算任务——换模型时的向量重建，可中断可恢复。
 *
 * <p><b>换模型的四步流程</b>（P2-4 明确）：
 * <ol>
 *   <li><b>新建索引</b>：写到 staging 模型 id（如 {@code bge-small#staging}）</li>
 *   <li><b>全量重算</b>：逐条算向量，每 N 条写一次 checkpoint</li>
 *   <li><b>原子切换</b>：staging 全部写完 → 改名成正式模型 id</li>
 *   <li><b>删除旧索引</b>：删掉旧模型的向量</li>
 * </ol>
 *
 * <p><b>为什么不能原地改</b>：重算到一半中断，索引里一半旧模型一半新模型，
 * 检索结果全是垃圾。staging 保证「要么全旧，要么全新」。
 *
 * <p><b>checkpoint</b>：每处理 N 条写一次文件（JSON），记
 * {@code lastOwnerTable} + {@code lastOwnerId} + {@code processed}。
 * 重启后从断点继续，不重头算。
 */
public final class OxRebuildJob {

    /** checkpoint 文件名。 */
    public static final String CHECKPOINT_FILE = "rebuild_checkpoint.json";

    /** 每处理多少条写一次 checkpoint。 */
    public static final int CHECKPOINT_EVERY = 50;

    /** staging 后缀。 */
    public static final String STAGING_SUFFIX = "#staging";

    /** 任务状态。 */
    public enum State {
        /** 没有任务。 */
        IDLE,
        /** 正在跑。 */
        RUNNING,
        /** 中断了（进程被杀 / 崩溃）。 */
        INTERRUPTED,
        /** 已完成（staging 已切换）。 */
        DONE,
        /** 失败。 */
        FAILED
    }

    /** checkpoint 数据。 */
    public static final class Checkpoint {
        @NonNull public String jobId = "";
        @NonNull public String agentId = "";
        @NonNull public String oldModelId = "";
        @NonNull public String newModelId = "";
        /** 已处理条数。 */
        public int processed;
        /** 总条数（开始时的估算，可能不准）。 */
        public int total;
        /** 断点：最后处理到的归属表。 */
        @NonNull public String lastOwnerTable = "";
        /** 断点：最后处理到的归属行 id。 */
        public long lastOwnerId;
        public long startedAt;
        public long updatedAt;
        @NonNull public State state = State.IDLE;
        /** 失败原因。 */
        @NonNull public String error = "";

        /** staging 模型 id。 */
        @NonNull
        public String stagingModelId() {
            return newModelId + STAGING_SUFFIX;
        }

        /** 进度百分比。 */
        public int percent() {
            if (total <= 0) return 0;
            int p = (int) (100L * processed / total);
            return Math.max(0, Math.min(100, p));
        }

        /** 已耗时毫秒。 */
        public long elapsedMs() {
            return updatedAt > startedAt ? updatedAt - startedAt : 0L;
        }

        /**
         * 估算剩余毫秒。
         *
         * <p>按已处理条数的平均耗时线性外推。
         */
        public long etaMs() {
            if (processed <= 0 || total <= processed) return 0L;
            long perItem = elapsedMs() / processed;
            return perItem * (total - processed);
        }

        @NonNull
        public JSONObject toJson() {
            JSONObject o = new JSONObject();
            try {
                o.put("job_id", jobId);
                o.put("agent_id", agentId);
                o.put("old_model", oldModelId);
                o.put("new_model", newModelId);
                o.put("processed", processed);
                o.put("total", total);
                o.put("last_owner_table", lastOwnerTable);
                o.put("last_owner_id", lastOwnerId);
                o.put("started_at", startedAt);
                o.put("updated_at", updatedAt);
                o.put("state", state.name());
                o.put("error", error);
            } catch (Exception ignored) {
                // key 都是常量
            }
            return o;
        }

        @Nullable
        public static Checkpoint fromJson(@Nullable String json) {
            if (json == null || json.trim().isEmpty()) return null;
            try {
                JSONObject o = new JSONObject(json);
                Checkpoint c = new Checkpoint();
                c.jobId = o.optString("job_id", "");
                c.agentId = o.optString("agent_id", "");
                c.oldModelId = o.optString("old_model", "");
                c.newModelId = o.optString("new_model", "");
                c.processed = o.optInt("processed", 0);
                c.total = o.optInt("total", 0);
                c.lastOwnerTable = o.optString("last_owner_table", "");
                c.lastOwnerId = o.optLong("last_owner_id", 0L);
                c.startedAt = o.optLong("started_at", 0L);
                c.updatedAt = o.optLong("updated_at", 0L);
                c.error = o.optString("error", "");
                try {
                    c.state = State.valueOf(o.optString("state", "IDLE"));
                } catch (Throwable t) {
                    c.state = State.IDLE;
                }
                return c;
            } catch (Throwable t) {
                return null;
            }
        }
    }

    /** 重算结果。 */
    public static final class Result {
        public final boolean ok;
        public final int processed;
        public final int total;
        public final long elapsedMs;
        /** 中断了吗（可恢复）。 */
        public final boolean interrupted;
        @NonNull public final String error;

        Result(boolean ok, int processed, int total, long elapsedMs,
               boolean interrupted, @NonNull String error) {
            this.ok = ok;
            this.processed = processed;
            this.total = total;
            this.elapsedMs = elapsedMs;
            this.interrupted = interrupted;
            this.error = error;
        }

        @NonNull
        public String toLogLine() {
            return (ok ? "OK" : (interrupted ? "INTERRUPTED" : "FAILED"))
                    + " " + processed + "/" + total + " ms=" + elapsedMs
                    + (error.isEmpty() ? "" : " err=" + error);
        }
    }

    /** 取消信号。 */
    public interface CancelSignal {
        boolean isCancelled();
    }

    // ---------- checkpoint 读写 ----------

    /** checkpoint 文件路径。 */
    @NonNull
    public static File checkpointFile(@NonNull File dir) {
        return new File(dir, CHECKPOINT_FILE);
    }

    /** 写 checkpoint。 */
    public static boolean save(@NonNull File dir, @NonNull Checkpoint c) {
        try {
            File f = checkpointFile(dir);
            File parent = f.getParentFile();
            if (parent != null && !parent.isDirectory() && !parent.mkdirs()) return false;
            // 先写 .tmp 再改名——防止写一半断电留下坏文件
            File tmp = new File(f.getAbsolutePath() + ".tmp");
            try (FileOutputStream out = new FileOutputStream(tmp)) {
                out.write(c.toJson().toString(2).getBytes(StandardCharsets.UTF_8));
                out.flush();
            }
            if (f.exists() && !f.delete()) return false;
            return tmp.renameTo(f);
        } catch (Throwable t) {
            return false;
        }
    }

    /** 读 checkpoint。 */
    @Nullable
    public static Checkpoint load(@NonNull File dir) {
        try {
            File f = checkpointFile(dir);
            if (!f.isFile()) return null;
            byte[] buf = new byte[(int) f.length()];
            try (FileInputStream in = new FileInputStream(f)) {
                int off = 0;
                while (off < buf.length) {
                    int n = in.read(buf, off, buf.length - off);
                    if (n <= 0) break;
                    off += n;
                }
            }
            return Checkpoint.fromJson(new String(buf, StandardCharsets.UTF_8));
        } catch (Throwable t) {
            return null;
        }
    }

    /** 删 checkpoint（任务完成或放弃时）。 */
    public static boolean clear(@NonNull File dir) {
        try {
            File f = checkpointFile(dir);
            return !f.exists() || f.delete();
        } catch (Throwable t) {
            return false;
        }
    }

    // ---------- 执行 ----------

    /**
     * 跑一次全量重算（可从中断处恢复）。
     *
     * @param dir        工作目录（存 checkpoint）
     * @param agentId    agent id
     * @param oldModelId 旧模型（可为空——首次建索引）
     * @param newModelId 新模型
     * @param source     向量来源
     * @param index      staging 索引（写到 staging model id）
     * @param cancel     取消信号
     * @return 结果
     */
    @NonNull
    public static Result run(@NonNull File dir,
                             @NonNull String agentId,
                             @NonNull String oldModelId,
                             @NonNull String newModelId,
                             @NonNull OxVectorIndexApi.Source source,
                             @NonNull OxVectorIndexApi index,
                             @NonNull CancelSignal cancel) {
        long started = System.currentTimeMillis();

        // 1. 读 checkpoint：有就续，没有就新建
        Checkpoint c = load(dir);
        // P2-4：崩溃（FAILED）和主动取消（INTERRUPTED）都能续传。
        //
        // 原来只认 INTERRUPTED——进程被杀留下的是 FAILED，重启后从头算，
        // 白费已经算好的那部分。两种状态都该续。
        boolean resuming = c != null
                && (c.state == State.INTERRUPTED || c.state == State.FAILED)
                && agentId.equals(c.agentId)
                && newModelId.equals(c.newModelId)
                && c.processed > 0;

        if (!resuming) {
            c = new Checkpoint();
            c.jobId = "job-" + started;
            c.agentId = agentId;
            c.oldModelId = oldModelId;
            c.newModelId = newModelId;
            c.startedAt = started;
            c.state = State.RUNNING;
            // 清掉上次的残留 staging
            index.clear(agentId);
        } else {
            c.state = State.RUNNING;
            c.startedAt = started - c.elapsedMs();  // 保留原开始时间
        }

        // 2. 数一遍总数（用于进度和 ETA）
        final int[] total = {0};
        try {
            source.forEach(agentId, (t, id, v) -> total[0]++);
        } catch (Throwable ignored) {
            // 数不出来就按 0 算
        }
        c.total = total[0];
        c.updatedAt = System.currentTimeMillis();
        save(dir, c);

        // 3. 全量重算
        final Checkpoint cp = c;
        final boolean[] cancelled = {false};
        final int[] processed = {cp.processed};
        final String[] lastTable = {cp.lastOwnerTable};
        final long[] lastId = {cp.lastOwnerId};

        try {
            source.forEach(agentId, (ownerTable, ownerId, vec) -> {
                if (cancelled[0] || cancel.isCancelled()) {
                    cancelled[0] = true;
                    return;
                }
                // 断点续传：跳过已处理的
                if (resuming && !isAfter(ownerTable, ownerId, cp.lastOwnerTable, cp.lastOwnerId)) {
                    return;
                }
                if (index.upsert(agentId, ownerTable, ownerId, vec)) {
                    processed[0]++;
                    lastTable[0] = ownerTable;
                    lastId[0] = ownerId;
                    // 每 N 条写一次 checkpoint
                    if (processed[0] % CHECKPOINT_EVERY == 0) {
                        cp.processed = processed[0];
                        cp.lastOwnerTable = lastTable[0];
                        cp.lastOwnerId = lastId[0];
                        cp.updatedAt = System.currentTimeMillis();
                        save(dir, cp);
                    }
                }
            });
        } catch (Throwable t) {
            cp.processed = processed[0];
            cp.lastOwnerTable = lastTable[0];
            cp.lastOwnerId = lastId[0];
            cp.updatedAt = System.currentTimeMillis();
            cp.state = State.FAILED;
            cp.error = t.getMessage() == null ? t.getClass().getSimpleName() : t.getMessage();
            save(dir, cp);
            return new Result(false, processed[0], cp.total,
                    System.currentTimeMillis() - started, false, cp.error);
        }

        // 4. 被取消 → 存 checkpoint，标记中断
        if (cancelled[0] || cancel.isCancelled()) {
            cp.processed = processed[0];
            cp.lastOwnerTable = lastTable[0];
            cp.lastOwnerId = lastId[0];
            cp.updatedAt = System.currentTimeMillis();
            cp.state = State.INTERRUPTED;
            save(dir, cp);
            return new Result(false, processed[0], cp.total,
                    System.currentTimeMillis() - started, true, "");
        }

        // 5. 全部写完 → 原子切换
        cp.processed = processed[0];
        cp.updatedAt = System.currentTimeMillis();
        boolean switched = atomicSwitch(dir, agentId, oldModelId, newModelId, index);
        if (!switched) {
            cp.state = State.FAILED;
            cp.error = "原子切换失败";
            save(dir, cp);
            return new Result(false, processed[0], cp.total,
                    System.currentTimeMillis() - started, false, cp.error);
        }

        cp.state = State.DONE;
        save(dir, cp);
        clear(dir);  // 完成后删 checkpoint

        return new Result(true, processed[0], cp.total,
                System.currentTimeMillis() - started, false, "");
    }

    /**
     * 原子切换：staging → 正式。
     *
     * <p>P2-4 第 3、4 步：staging 全部写完 → 改名成正式模型 id → 删旧索引。
     *
     * @return 成功了吗
     */
    public static boolean atomicSwitch(@NonNull File dir,
                                       @NonNull String agentId,
                                       @NonNull String oldModelId,
                                       @NonNull String newModelId,
                                       @NonNull OxVectorIndexApi index) {
        try {
            // staging 的向量已经在索引里（index 用的是 staging model id）。
            // 这里把 staging 的 model 字段改成正式的，再删旧的。
            android.database.sqlite.SQLiteDatabase d = OxMemoryStoreImpl.get().database();
            if (d == null) return false;

            String staging = newModelId + STAGING_SUFFIX;
            // 1. 删掉可能存在的旧正式数据（同模型重算）
            d.delete(OxMemoryTableIndex.TABLE,
                    "agent_id=? AND model=?",
                    new String[]{agentId, newModelId});
            // 2. staging 改名成正式
            android.content.ContentValues v = new android.content.ContentValues();
            v.put("model", newModelId);
            int moved = d.update(OxMemoryTableIndex.TABLE, v,
                    "agent_id=? AND model=?",
                    new String[]{agentId, staging});
            // moved == 0 有两种情况：
            //   1. 空库（没有任何笔记要重建）—— 这是正常情况，不是失败
            //   2. staging 数据丢了 —— 这才是失败
            //
            // 用「正式模型下有没有数据」区分：如果正式模型也没有，
            // 说明本来就是空库，算成功。
            //
            // 踩过这个坑：真机点「重建索引」报「原子切换失败」，
            // 日志是 FAILED 0/0 ms=2 err=原子切换失败——0 条笔记的空库。
            if (moved <= 0) {
                int existing = 0;
                android.database.Cursor probe = null;
                try {
                    probe = d.rawQuery(
                            "SELECT COUNT(*) FROM " + OxMemoryTableIndex.TABLE
                                    + " WHERE agent_id=? AND model=?",
                            new String[]{agentId, newModelId});
                    if (probe != null && probe.moveToFirst()) existing = probe.getInt(0);
                } catch (Throwable ignored) {
                    // 查不到就当有数据，保守判失败
                    existing = 1;
                } finally {
                    if (probe != null) probe.close();
                }
                // 正式模型下有数据但 staging 没搬过来 → 真失败
                if (existing > 0) return false;
                // 空库 → 成功（没有东西要切）
            }
            // 3. 删旧模型的向量
            if (!oldModelId.isEmpty() && !oldModelId.equals(newModelId)) {
                d.delete(OxMemoryTableIndex.TABLE,
                        "agent_id=? AND model=?",
                        new String[]{agentId, oldModelId});
            }
            return true;
        } catch (Throwable t) {
            return false;
        }
    }

    /** 断点比较：{@code (table, id)} 在断点之后吗。 */
    static boolean isAfter(@NonNull String table, long id,
                           @NonNull String lastTable, long lastId) {
        if (lastTable.isEmpty()) return true;  // 没有断点，全处理
        int cmp = table.compareTo(lastTable);
        if (cmp > 0) return true;
        if (cmp < 0) return false;
        return id > lastId;
    }

    /** 有未完成的任务吗。 */
    @Nullable
    public static Checkpoint pendingJob(@NonNull File dir) {
        Checkpoint c = load(dir);
        if (c == null) return null;
        if (c.state == State.DONE || c.state == State.IDLE) return null;
        return c;
    }

    /** 耗时的人话描述。 */
    @NonNull
    public static String humanDuration(long ms) {
        if (ms < 1000) return ms + " 毫秒";
        long sec = ms / 1000;
        if (sec < 60) return sec + " 秒";
        long min = sec / 60;
        long rest = sec % 60;
        if (min < 60) return rest == 0 ? min + " 分钟" : min + " 分 " + rest + " 秒";
        long hour = min / 60;
        long m = min % 60;
        return m == 0 ? hour + " 小时" : hour + " 小时 " + m + " 分";
    }

    /** 进度提示文案（给 UI）。 */
    @NonNull
    public static String progressText(@NonNull Checkpoint c) {
        StringBuilder sb = new StringBuilder();
        sb.append("正在重算 ").append(c.processed).append("/").append(c.total)
                .append("（").append(c.percent()).append("%）");
        long eta = c.etaMs();
        if (eta > 0) sb.append("，预计还需 ").append(humanDuration(eta));
        return sb.toString();
    }

    /** 空列表（测试辅助）。 */
    @NonNull
    static List<String> emptyList() {
        return new ArrayList<>();
    }
}
