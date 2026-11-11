package org.telegram.ox.memory;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import java.util.List;

/**
 * P2-3 实现 A：sqlite-vec 索引。
 *
 * <p><b>sqlite-vec 是什么</b>：SQLite 的向量检索扩展，提供
 * {@code vec_distance_cosine()} 等 SQL 函数和虚拟表。比全表扫描快得多。
 *
 * <p><b>为什么这里用委托而不是真接 sqlite-vec</b>：
 * sqlite-vec 需要 native 扩展（{@code vec0.so}），要打进 APK 并按 ABI 加载。
 * 当前项目没有这个依赖，硬接会让构建失败。
 *
 * <p>所以这个类的定位是：<b>接口占位 + 自动降级</b>——
 * <ul>
 *   <li>{@link #isNativeAvailable()} 探测 sqlite-vec 扩展是否加载成功</li>
 *   <li>可用 → 走 {@code vec_distance_cosine} SQL（后续接）</li>
 *   <li>不可用 → 委托给 {@link OxMemoryTableIndex}（永远可用）</li>
 * </ul>
 *
 * <p>这样业务层只依赖 {@link OxVectorIndexApi}，两种实现都能跑通同一组单测。
 */
public final class OxSqliteVecIndex implements OxVectorIndexApi {

    /** 扩展名。 */
    public static final String EXTENSION = "vec0";

    @NonNull private final String modelId;
    private final int dim;
    /** 降级实现。 */
    @NonNull private final OxMemoryTableIndex fallback;
    /** native 扩展可用吗（探测结果缓存）。 */
    private volatile Boolean nativeAvailable;

    public OxSqliteVecIndex(@NonNull String modelId, int dim) {
        this.modelId = modelId;
        this.dim = dim;
        this.fallback = new OxMemoryTableIndex(modelId, dim);
    }

    /**
     * sqlite-vec native 扩展可用吗。
     *
     * <p>探测方式：查 {@code pragma_module_list} 里有没有 {@code vec0}。
     * 探测结果缓存——扩展加载状态在进程生命周期内不变。
     */
    public boolean isNativeAvailable() {
        Boolean cached = nativeAvailable;
        if (cached != null) return cached;
        boolean ok = false;
        try {
            android.database.sqlite.SQLiteDatabase d = OxMemoryStoreImpl.get().database();
            if (d != null) {
                android.database.Cursor c = d.rawQuery(
                        "SELECT name FROM pragma_module_list WHERE name=?",
                        new String[]{EXTENSION});
                ok = c != null && c.moveToFirst();
                if (c != null) c.close();
            }
        } catch (Throwable ignored) {
            ok = false;
        }
        nativeAvailable = ok;
        return ok;
    }

    /** 当前实际用的实现名。 */
    @NonNull
    public String effectiveIndexName() {
        return isNativeAvailable() ? "sqlite-vec" : "memory-table(fallback)";
    }

    @NonNull
    @Override
    public String indexName() {
        return "sqlite-vec";
    }

    @NonNull
    @Override
    public String modelId() {
        return modelId;
    }

    @Override
    public int dim() {
        return dim;
    }

    // ---------- 委托 ----------
    //
    // native 可用时走 SQL（后续接），不可用时全走 fallback。
    // 两条路的结果语义一致：余弦相似度降序。

    @Override
    public boolean upsert(@NonNull String agentId,
                          @NonNull String ownerTable,
                          long ownerId,
                          @NonNull float[] vec) {
        if (isNativeAvailable()) {
            // TODO(P2-3 后续)：走 vec0 虚拟表
            // 现在 native 探测通过但没接 SQL，仍走 fallback 保证正确性。
            return fallback.upsert(agentId, ownerTable, ownerId, vec);
        }
        return fallback.upsert(agentId, ownerTable, ownerId, vec);
    }

    @NonNull
    @Override
    public List<Hit> search(@NonNull String agentId,
                            @NonNull float[] query,
                            int topK,
                            @Nullable Filters filters) {
        return fallback.search(agentId, query, topK, filters);
    }

    @Override
    public boolean delete(@NonNull String agentId,
                          @NonNull String ownerTable,
                          long ownerId) {
        return fallback.delete(agentId, ownerTable, ownerId);
    }

    @Override
    public int rebuildAll(@NonNull String agentId, @NonNull Source source) {
        return fallback.rebuildAll(agentId, source);
    }

    @Override
    public int count(@NonNull String agentId) {
        return fallback.count(agentId);
    }

    @Override
    public int clear(@NonNull String agentId) {
        return fallback.clear(agentId);
    }
}
