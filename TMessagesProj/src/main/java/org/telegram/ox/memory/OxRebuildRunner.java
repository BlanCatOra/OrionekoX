package org.telegram.ox.memory;

import android.content.Context;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.json.JSONObject;
import org.telegram.ox.OxRuntime;

import java.io.File;
import java.util.List;

/**
 * P2 接线：把全量重算接进设置页。
 *
 * <p><b>为什么需要这个类</b>：v4 P2 写了 {@code OxRebuildJob}（477 行，
 * 含 checkpoint / staging / 原子切换 / 断点续传），但一处都没被调用。
 * 换 embedding 模型后旧索引不可查，用户没有任何办法重建——
 * 只能清数据重来。
 *
 * <p><b>这个类做什么</b>：
 * <ol>
 *   <li>把 {@link OxNoteStore#listActive} 包成 {@link OxVectorIndexApi.Source}</li>
 *   <li>调 {@link OxRebuildJob#run} 跑全量重算</li>
 *   <li>把结果转成可读文本给设置页显示</li>
 * </ol>
 *
 * <p><b>不做什么</b>：不自动触发。重建是重活（几百条要算 embedding），
 * 必须用户主动点。
 */
public final class OxRebuildRunner {

    private OxRebuildRunner() {}

    /** checkpoint 目录名（在 filesDir 下）。 */
    @NonNull
    public static final String DIR_NAME = "oxrebuild";

    /**
     * 把笔记列表包成向量来源。
     *
     * <p>每条笔记算一次 embedding，交给 sink。
     *
     * @param agentId agent
     * @param engine  引擎（算 embedding）
     * @return Source
     */
    @NonNull
    public static OxVectorIndexApi.Source notesSource(@NonNull String agentId,
                                                      @NonNull OxEmbeddingEngineApi engine) {
        return (aid, sink) -> {
            List<OxNoteStore.Note> notes;
            try {
                notes = OxNoteStore.listActive(aid);
            } catch (Throwable t) {
                return 0;
            }
            int n = 0;
            for (OxNoteStore.Note note : notes) {
                try {
                    float[] v = engine.embed(note.text == null ? "" : note.text);
                    if (v != null && v.length == engine.dim()) {
                        sink.accept("ox_notes", note.id, v);
                        n++;
                    }
                } catch (Throwable ignored) {
                    // 单条失败跳过，继续下一条
                }
            }
            return n;
        };
    }

    /**
     * 跑一次全量重算。
     *
     * @param ctx     上下文
     * @param agentId agent
     * @param cancel  取消信号（可为 null，表示不取消）
     * @return 结果；失败返回 null
     */
    @Nullable
    public static OxRebuildJob.Result run(@NonNull Context ctx,
                                          @NonNull String agentId,
                                          @Nullable OxRebuildJob.CancelSignal cancel) {
        try {
            OxEmbeddingEngineApi engine = new OxLsaEmbeddingEngine(agentId);
            if (!engine.available()) {
                OxRuntime.w("OxRebuildRunner engine unavailable: " + engine.modelId(), null);
                return null;
            }
            OxMemoryTableIndex index = new OxMemoryTableIndex(engine.modelId(), engine.dim());
            File dir = dir(ctx);
            OxVectorIndexApi.Source source = notesSource(agentId, engine);
            OxRebuildJob.CancelSignal signal = cancel == null ? () -> false : cancel;
            OxRebuildJob.Result r = OxRebuildJob.run(
                    dir, agentId, "", engine.modelId(), source, index, signal);
            OxRuntime.d("OxRebuildRunner: " + r.toLogLine());
            return r;
        } catch (Throwable t) {
            OxRuntime.e("OxRebuildRunner.run failed", t);
            return null;
        }
    }

    /** checkpoint 目录。 */
    @NonNull
    public static File dir(@NonNull Context ctx) {
        return new File(ctx.getFilesDir(), DIR_NAME);
    }

    /** 有未完成的重建吗（诊断用）。 */
    @Nullable
    public static OxRebuildJob.Checkpoint pending(@NonNull Context ctx) {
        try {
            return OxRebuildJob.pendingJob(dir(ctx));
        } catch (Throwable t) {
            return null;
        }
    }

    /** 上次 checkpoint 的 JSON（诊断用）。 */
    @NonNull
    public static JSONObject pendingJson(@NonNull Context ctx) {
        OxRebuildJob.Checkpoint c = pending(ctx);
        return c == null ? new JSONObject() : c.toJson();
    }

    /** 清掉 checkpoint（放弃重建）。 */
    public static boolean clear(@NonNull Context ctx) {
        try {
            return OxRebuildJob.clear(dir(ctx));
        } catch (Throwable t) {
            return false;
        }
    }

    /** 结果转可读文本（设置页显示用）。 */
    @NonNull
    public static String describe(@Nullable OxRebuildJob.Result r) {
        if (r == null) return "重建失败：引擎不可用";
        if (r.ok) {
            return "重建完成：" + r.processed + "/" + r.total + " 条，耗时 "
                    + OxRebuildJob.humanDuration(r.elapsedMs);
        }
        if (r.interrupted) {
            return "重建中断：" + r.processed + "/" + r.total + " 条，下次可续";
        }
        return "重建失败：" + (r.error.isEmpty() ? "未知错误" : r.error);
    }

    /** 说明文案。 */
    @NonNull
    public static String noticeText() {
        return "全量重算：换 embedding 模型后重建索引。"
                + "每 " + OxRebuildJob.CHECKPOINT_EVERY + " 条写一次 checkpoint，"
                + "中断后可续。重建期间旧索引仍可用（写到 staging，完成后原子切换）。";
    }
}
